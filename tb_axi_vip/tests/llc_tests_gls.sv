// =============================================================================
// llc_tests_gls.sv
//
// 后仿时序风险专项（对照 Async / False Path / Multicycle Path 面试稿）。
// 本 IP 是单时钟：没有片内 CDC。风险映射到
//   clk_gen_frac 的频率 / 占空比 / 周期抖动 / 停钟、
//   SDC set_false_path -from rst_n、
//   CSR 工作期静态配置（PERSIST / BUFMODE）、
//   IMM 多拍提交 + ALU 单拍关键路径。
//
// 所有 case 经 clk_gen_if.apply / gate_off / gate_on 驱动时钟产生器，
// 不要只靠 Makefile plusarg。后仿建议 GATE=1 + 500 MHz（STA 2.00 ns）。
//
//   26  llc_test_26_gls_setup_hf        max-delay / 最高频 setup + ALU
//   27  llc_test_27_gls_hold_duty       min-delay / 占空比 + 占空比抖动
//   28  llc_test_28_gls_period_jitter   周期抖动 ≈ 相位扫描
//   29  llc_test_29_gls_clk_stop        停钟 / 启钟（ICG 类）
//   30  llc_test_30_gls_rst_false_path  rst_n false path：异步拉低
//   31  llc_test_31_gls_cfg_false_path  运行中改 PERSIST / BUFMODE
//   32  llc_test_32_gls_mcp_imm_alu     IMM N 拍提交 + 原子 N-1/N/N+1
//   33  llc_test_33_gls_phase_sweep     停钟后按 T/8 扫再启钟
// =============================================================================

class llc_gls_base extends llc_base_test;
  `uvm_component_utils(llc_gls_base)

  // ---- 声明 -----------------------------------------------------------------
  virtual clk_gen_if clk_vif;

  function new(string n, uvm_component p);
    super.new(n, p);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual clk_gen_if)::get(this, "", "clk_gen_vif", clk_vif))
      `uvm_fatal(get_type_name(), "clk_gen_vif not set")
    uvm_top.set_timeout(40ms, 1);
  endfunction

  // 等时钟沿。停钟期间不要调。
  task clk_idle(int unsigned n = 8);
    repeat (n) @(posedge rst_if.clk);
  endtask

  // 下一拍起用新频率 / 占空比 / 抖动
  task apply_clk(int unsigned hz, logic [6:0] duty = 7'd50,
                 logic [6:0] jit = 7'd0, logic [1:0] mode = 2'd0);
    clk_vif.apply(hz, duty, jit, mode);
    clk_idle(8);
    `uvm_info("GLS_CLK", $sformatf("clk %0d Hz duty=%0d%% jit=%0d%% mode=%0d",
              clk_vif.freq_hz, clk_vif.duty_pct, clk_vif.jitter_pct,
              clk_vif.jitter_mode), UVM_LOW)
  endtask

  // 停 t 后再开。必须在 AXI/APB 空闲时调。
  task clk_gate(time t);
    clk_vif.gate_off();
    #t;
    clk_vif.gate_on();
    clk_idle(8);
  endtask

  task smoke_line(input logic [47:0] addr, input logic [31:0] data,
                  input string tag);
    logic [31:0] rd;
    mst.write32(8'hA, addr, data);
    mst.read32 (8'hA, addr, rd);
    if (rd !== data)
      `uvm_error(tag, $sformatf("addr=%h got %08h exp %08h", addr, rd, data))
  endtask

  task smoke_alu(input logic [47:0] addr, input logic [31:0] init,
                 input string tag);
    logic [31:0] rd;
    mst.write32(8'hB, addr, init);
    mst.write32(8'hB, addr, 32'h1, 6'b100000); // AtomicLoad ADD
    mst.read32 (8'hB, addr, rd);
    if (rd !== (init + 32'h1))
      `uvm_error(tag, $sformatf("ALU addr=%h got %08h exp %08h", addr, rd, init + 32'h1))
  endtask
endclass

// -----------------------------------------------------------------------------
// 26  max-delay / 最高频 setup
// 风险：STA 主打同步单周期；GLS 把 SDF + ALU 76 级组合 + fill 叠在 500 MHz。
// 时钟：clk_gen 明确打到 STA 周期，不用 plusarg 默默带过。
// -----------------------------------------------------------------------------
class llc_test_26_gls_setup_hf extends llc_gls_base;
  `uvm_component_utils(llc_test_26_gls_setup_hf)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    logic [255:0] payload[];
    int i;
    apply_clk(32'd500_000_000, 7'd50, 7'd0, 2'd0);
    apb.set_ctrl(1'b1, llc_pkg::PERSIST_WB, llc_pkg::BUF_NORMAL);
    smoke_line(48'h0003_0000, 32'hD260_0001, "VP26");
    smoke_alu (48'h0003_0100, 32'hA5A5_1234, "VP26");
    payload = new[8];
    for (i = 0; i < 8; i++) payload[i] = {8{32'(32'hCAFE0000 + i)}};
    mst.burst_rw(1, 8'h6, 48'h0003_0200, 8, 5, 1, payload);
    mst.burst_rw(0, 8'h6, 48'h0003_0200, 8, 5, 1, payload);
    for (i = 0; i < 8; i++)
      if (payload[i][31:0] !== 32'hCAFE0000 + i)
        `uvm_error("VP26", $sformatf("burst beat%0d %h", i, payload[i][31:0]))
    `uvm_info("VP26", "GLS setup / 500 MHz ALU+burst PASS", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// 27  min-delay / hold：窄高电平 + 占空比抖动
// 风险：hold 看 min delay / 脉宽，不是最高频。duty=35% 再 65%+mode2。
// -----------------------------------------------------------------------------
class llc_test_27_gls_hold_duty extends llc_gls_base;
  `uvm_component_utils(llc_test_27_gls_hold_duty)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    bit [31:0] info;
    apply_clk(32'd500_000_000, 7'd35, 7'd0, 2'd0);
    apb.set_ctrl(1'b1, llc_pkg::PERSIST_WB, llc_pkg::BUF_NORMAL);
    apb.rd(12'h008, info);
    if (info[7:0] !== llc_pkg::NUM_BANKS)
      `uvm_error("VP27", $sformatf("INFO banks=%0d duty=35", info[7:0]))
    smoke_line(48'h0003_1000, 32'hD270_0035, "VP27");
    apply_clk(32'd500_000_000, 7'd65, 7'd5, 2'd2);
    smoke_line(48'h0003_1080, 32'hD270_0065, "VP27");
    smoke_alu (48'h0003_1100, 32'h1111_0001, "VP27");
    `uvm_info("VP27", "GLS hold duty/jitter PASS", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// 28  周期抖动：单时钟上的「相位/频率比」扫描
// 风险：async 要扫 phase；本 IP 用 mode=1 让每拍周期 ±8%，边沿相对 SDF 滑动。
// -----------------------------------------------------------------------------
class llc_test_28_gls_period_jitter extends llc_gls_base;
  `uvm_component_utils(llc_test_28_gls_period_jitter)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    svt_axi_master_transaction tr;
    logic [31:0] rd;
    apply_clk(32'd500_000_000, 7'd50, 7'd8, 2'd1);
    apb.set_ctrl(1'b1, llc_pkg::PERSIST_WB, llc_pkg::BUF_NORMAL);
    smoke_line(48'h0003_2000, 32'hD280_0001, "VP28");
    mst.write32(8'hC, 48'h0003_2100, 32'hAAAA_0001);
    mst.write32(8'hC, 48'h0003_2200, 32'hAAAA_0002);
    mst.post_read32(8'hC, 48'h0003_2100, tr);
    mst.collect(tr, rd);
    if (rd !== 32'hAAAA_0001)
      `uvm_error("VP28", $sformatf("ooo-ish collect %08h", rd))
    smoke_alu(48'h0003_2300, 32'h1000_0000, "VP28");
    `uvm_info("VP28", "GLS period jitter PASS", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// 29  停钟 / 启钟（对应稿里 ICG / clock gate）
// 风险：enable 相对沿、首末脉冲、停钟后能否恢复事务。
// -----------------------------------------------------------------------------
class llc_test_29_gls_clk_stop extends llc_gls_base;
  `uvm_component_utils(llc_test_29_gls_clk_stop)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    apply_clk(32'd500_000_000, 7'd50, 7'd0, 2'd0);
    apb.set_ctrl(1'b1, llc_pkg::PERSIST_WB, llc_pkg::BUF_NORMAL);
    smoke_line(48'h0003_3000, 32'hD290_00A1, "VP29");
    clk_idle(4);
    clk_gate(20ns);
    smoke_line(48'h0003_3000, 32'hD290_00A1, "VP29");
    smoke_line(48'h0003_3080, 32'hD290_00B2, "VP29");
    clk_gate(5ns);
    smoke_alu(48'h0003_3100, 32'h2222_0000, "VP29");
    `uvm_info("VP29", "GLS clock stop/resume PASS", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// 30  rst_n false path
// SDC：set_false_path -from rst_n。STA 不查复位到 FF 的 setup/hold。
// GLS：在时钟高/低中间异步拉低（不要只用 posedge 对齐的 pulse）。
// -----------------------------------------------------------------------------
class llc_test_30_gls_rst_false_path extends llc_gls_base;
  `uvm_component_utils(llc_test_30_gls_rst_false_path)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    logic [31:0] rd;
    int fills;
    if (rst_if == null)
      `uvm_fatal("VP30", "rst_vif")
    apply_clk(32'd500_000_000, 7'd50, 7'd0, 2'd0);
    apb.set_ctrl(1'b1, llc_pkg::PERSIST_WB, llc_pkg::BUF_NORMAL);
    mst.write32(8'h5, 48'h0003_4000, 32'hDEAD_BEEF);
    mst.read32 (8'h5, 48'h0003_4000, rd);
    if (rd !== 32'hDEAD_BEEF)
      `uvm_error("VP30", "pre-reset hit")
    fills = env.scb.ddr_rd_cnt;
    @(posedge rst_if.clk);
    #700ps;
    rst_if.rst_n = 1'b0;
    #40ns;
    rst_if.rst_n = 1'b1;
    clk_idle(10);
    wait (mst.hanging && apb.hanging);
    apb.set_ctrl(1'b1, llc_pkg::PERSIST_WB, llc_pkg::BUF_NORMAL);
    mst.read32(8'h5, 48'h0003_4000, rd);
    if (rd === 32'hDEAD_BEEF)
      `uvm_error("VP30", "tag not cleared after async rst")
    if (env.scb.ddr_rd_cnt <= fills)
      `uvm_error("VP30", "post-reset read was not a miss")
    smoke_line(48'h0003_4200, 32'hD300_00C3, "VP30");
    `uvm_info("VP30", "GLS async rst_n false-path PASS", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// 31  静态配置 false path：工作期改 PERSIST / BUFMODE
// 稿：约束假设配置不变；GLS 在 outstanding 附近切模式，确认不卡死、数据可解释。
// -----------------------------------------------------------------------------
class llc_test_31_gls_cfg_false_path extends llc_gls_base;
  `uvm_component_utils(llc_test_31_gls_cfg_false_path)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    logic [31:0] rd;
    svt_axi_master_transaction tr;
    apply_clk(32'd500_000_000, 7'd50, 7'd0, 2'd0);
    apb.set_ctrl(1'b1, llc_pkg::PERSIST_WB, llc_pkg::BUF_NORMAL);
    mst.write32(8'h2, 48'h0003_5000, 32'h1111_WB00);
    mst.post_read32(8'h2, 48'h0003_5080, tr);
    apb.set_ctrl(1'b1, llc_pkg::PERSIST_WT, llc_pkg::BUF_NORMAL);
    mst.collect(tr, rd);
    mst.write32(8'h2, 48'h0003_5100, 32'h2222_WT00);
    apb.set_ctrl(1'b1, llc_pkg::PERSIST_WB, llc_pkg::BUF_BYPASS);
    mst.write32(8'h2, 48'h0003_5100, 32'h3333_BP00);
    mst.read32 (8'h2, 48'h0003_5100, rd);
    if (rd !== 32'h3333_BP00)
      `uvm_error("VP31", $sformatf("bypass after mode switch got %08h", rd))
    apb.set_ctrl(1'b1, llc_pkg::PERSIST_WB, llc_pkg::BUF_NORMAL);
    smoke_line(48'h0003_5200, 32'hD310_00D4, "VP31");
    `uvm_info("VP31", "GLS persist/bufmode switch PASS", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// 32  Multicycle 类：IMM 合法窗口 + 原子背靠背
// IMM：BRESP 必须等 DDR（功能上 N 拍）。原子：N-1 旧值、N 提交、N+1 再加。
// 不是 SDC MCP（本 IP 无 set_multicycle_path），测的是协议窗口。
// -----------------------------------------------------------------------------
class llc_test_32_gls_mcp_imm_alu extends llc_gls_base;
  `uvm_component_utils(llc_test_32_gls_mcp_imm_alu)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    logic [31:0] rd;
    int wr0;
    apply_clk(32'd500_000_000, 7'd50, 7'd0, 2'd0);
    apb.set_ctrl(1'b1, llc_pkg::PERSIST_IMM, llc_pkg::BUF_NORMAL);
    wr0 = env.scb.ddr_wr_cnt;
    mst.write32(8'h3, 48'h0003_6000, 32'hAABB_0001);
    if (env.scb.ddr_wr_cnt <= wr0)
      `uvm_error("VP32", "IMM BRESP before DDR write")
    mst.read32(8'h3, 48'h0003_6000, rd);
    if (rd !== 32'hAABB_0001)
      `uvm_error("VP32", $sformatf("IMM image %08h", rd))
    apb.set_ctrl(1'b1, llc_pkg::PERSIST_WB, llc_pkg::BUF_NORMAL);
    mst.write32(8'h3, 48'h0003_6100, 32'h1000_0000);
    mst.write32(8'h3, 48'h0003_6100, 32'h1, 6'b100000);
    mst.write32(8'h3, 48'h0003_6100, 32'h1, 6'b100000);
    mst.read32 (8'h3, 48'h0003_6100, rd);
    if (rd !== 32'h1000_0002)
      `uvm_error("VP32", $sformatf("back-to-back ADD got %08h", rd))
    `uvm_info("VP32", "GLS IMM window + ALU N/N+1 PASS", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// 33  初相位：停钟后按 T/8 再启（稿里 0、T/8、T/4、T/2、7T/8）
// 500 MHz → T=2000 ps。每次启钟后做同一条 wr/rd，功能必须一致。
// -----------------------------------------------------------------------------
class llc_test_33_gls_phase_sweep extends llc_gls_base;
  `uvm_component_utils(llc_test_33_gls_phase_sweep)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    int i;
    int unsigned off_ps[5] = '{0, 250, 500, 1000, 1750};
    apply_clk(32'd500_000_000, 7'd50, 7'd0, 2'd0);
    apb.set_ctrl(1'b1, llc_pkg::PERSIST_WB, llc_pkg::BUF_NORMAL);
    for (i = 0; i < 5; i++) begin
      clk_idle(2);
      clk_vif.gate_off();
      #(off_ps[i] * 1ps);
      clk_vif.gate_on();
      clk_idle(6);
      smoke_line(48'h0003_7000 + (48'(i) << 8), 32'hD330_0000 + i, "VP33");
    end
    apply_clk(32'd500_000_000, 7'd50, 7'd5, 2'd1);
    smoke_alu(48'h0003_7800, 32'h3000_0000, "VP33");
    `uvm_info("VP33", "GLS T/8 phase sweep + jitter PASS", UVM_LOW)
  endtask
endclass
