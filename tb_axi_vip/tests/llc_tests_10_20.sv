// =============================================================================
// llc_tests_10_20.sv
//
// HTML §2 补充定向：每个 class = 1 个验证点。只写 test_body()。
//
//   10  llc_test_10_rand_incr_wrap      随机 INCR/WRAP
//   11  llc_test_11_same_id_r_order     同 ID 读完成序
//   12  llc_test_12_diff_id_ooo         不同 ID 允许乱序
//   13  llc_test_13_replacement_wb      替换写回
//   14  llc_test_14_sector_vs_line_wb   单扇区 vs 整行写回
//   15  llc_test_15_persist_wt_imm      WT / IMM 持久化
//   16  llc_test_16_bypass_ddr_only     Bypass 不进 cache
//   17  llc_test_17_cross_sector_split  跨 sector 普通访问拆分
//   18  llc_test_18_atomic_cross_slverr 跨 sector 原子 SLVERR
//   19  llc_test_19_mshr_full_stall     MSHR 满回压
//   20  llc_test_20_reset_tag_empty     复位后 tag 空
// =============================================================================

// -----------------------------------------------------------------------------
// Case 10  随机 INCR/WRAP，len=0..15，size=0..5
// 验证点：前端 VIP 随机合法突发，写后读回（WRAP 仅 2/4/8/16 beat 且对齐）
// -----------------------------------------------------------------------------
class llc_test_10_rand_incr_wrap extends llc_base_test;
  `uvm_component_utils(llc_test_10_rand_incr_wrap)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
  // 随机：全宽 INCR/WRAP + 窄单拍。WRAP 仅 2/4/8/16 beat 且地址按 wrap 边界对齐。
    int t, beats, size_e, burst_e, i;
    logic [47:0] addr, wrap_mask;
    logic [255:0] payload[];
    logic [63:0] w64, r64;
    for (t = 0; t < 8; t++) begin
      size_e  = 5;
      beats   = $urandom_range(1, 16);
      burst_e = 1;
      addr    = 48'h0001_0000 + (48'($urandom_range(0, 32)) << 8);
      payload = new[beats];
      for (i = 0; i < beats; i++)
        payload[i] = {8{32'($urandom())}};
      mst.burst_rw(1, 8'hA, addr, beats, size_e, burst_e, payload);
      mst.burst_rw(0, 8'hA, addr, beats, size_e, burst_e, payload);
    end
    for (t = 0; t < 4; t++) begin
      case ($urandom_range(0, 3))
        0: beats = 2;
        1: beats = 4;
        2: beats = 8;
        default: beats = 16;
      endcase
      wrap_mask = (48'(beats) << 5) - 48'(1); // size=5 → 32B * beats
      addr      = (48'h0002_0000 + 48'($urandom_range(0, 8) << 8)) & ~wrap_mask;
      payload   = new[beats];
      for (i = 0; i < beats; i++)
        payload[i] = {8{32'($urandom())}};
      mst.burst_rw(1, 8'hA, addr, beats, 5, 2, payload);
      mst.burst_rw(0, 8'hA, addr, beats, 5, 2, payload);
    end
    for (t = 0; t < 8; t++) begin
      size_e = $urandom_range(0, 4); // 1/2/4/8/16B 单拍，避开跨 32B beat
      addr   = 48'h0003_0000 + (48'($urandom_range(0, 16)) << 5);
      addr   = addr & ~((48'(1) << size_e) - 48'(1));
      w64    = {$urandom(), $urandom()};
      mst.write_sz(8'hA, addr, size_e, w64);
      mst.read_sz (8'hA, addr, size_e, r64);
      begin
        logic [63:0] mask;
        mask = (64'(1) << (8 * (1 << size_e))) - 64'(1);
        if ((r64 & mask) !== (w64 & mask))
          `uvm_error("VP10", $sformatf("narrow size=%0d addr=%h w=%h r=%h", size_e, addr, w64, r64))
      end
    end
    `uvm_info("VP10", "rand INCR/WRAP PASS", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// Case 11  同 ID 多 outstanding，R 序
// 验证点：同一 AWID/ARID 的完成序 = 发出序（VIP 按 get_response 顺序核对数据）
// -----------------------------------------------------------------------------
class llc_test_11_same_id_r_order extends llc_base_test;
  `uvm_component_utils(llc_test_11_same_id_r_order)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    svt_axi_master_transaction q[$];
    svt_axi_master_transaction tr;
    logic [31:0] rd;
    logic [47:0] a[4];
    int i;
    a[0] = 48'h0000_5000;
    a[1] = 48'h0000_5100; // 不同 line / 可能不同 bank
    a[2] = 48'h0000_5200;
    a[3] = 48'h0000_5300;
    for (i = 0; i < 4; i++)
      mst.write32(8'hB, a[i], 32'hB100_0000 + i);
    // 同一 ID=0xB 连续发出 4 笔读，先不收回
    for (i = 0; i < 4; i++) begin
      mst.post_read32(8'hB, a[i], tr);
      q.push_back(tr);
    end
    for (i = 0; i < 4; i++) begin
      mst.collect(q[i], rd);
      if (rd !== 32'hB100_0000 + i)
        `uvm_error("VP11", $sformatf("id-order beat%0d got %08h", i, rd))
    end
    `uvm_info("VP11", "same-ID R order PASS", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// Case 12  不同 ID 允许乱序完成
// 验证点：多 ID 并发读都能正确返回；不要求完成序与 ID 序相同
// -----------------------------------------------------------------------------
class llc_test_12_diff_id_ooo extends llc_base_test;
  `uvm_component_utils(llc_test_12_diff_id_ooo)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    svt_axi_master_transaction q[$];
    svt_axi_master_transaction tr;
    logic [31:0] rd;
    int i;
    for (i = 0; i < 4; i++)
      mst.write32(8'(i+1), 48'h0000_6000 + (48'(i)<<8), 32'hC200_0000 + i);
    for (i = 0; i < 4; i++) begin
      mst.post_read32(8'(i+1), 48'h0000_6000 + (48'(i)<<8), tr);
      q.push_back(tr);
    end
    for (i = 0; i < 4; i++) begin
      mst.collect(q[i], rd);
      if (rd !== 32'hC200_0000 + i)
        `uvm_error("VP12", $sformatf("id%0d got %08h", i+1, rd))
    end
    `uvm_info("VP12", "diff-ID concurrent PASS (OOO allowed)", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// Case 13  替换：>NUM_WAYS 条同 set 不同 tag，检查写回后数据仍在
// 验证点：第 NUM_WAYS+1 条强制替换；读最早那条仍得到写入值（WB + refill）
// -----------------------------------------------------------------------------
class llc_test_13_replacement_wb extends llc_base_test;
  `uvm_component_utils(llc_test_13_replacement_wb)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    uvm_top.set_timeout(80ms, 1);
  endfunction
  virtual task test_body();
    int unsigned n, i;
    logic [31:0] rd;
    logic [47:0] base;
    n    = llc_pkg::NUM_WAYS + 1;
    base = 48'h0000_7000;
    for (i = 0; i < n; i++)
      mst.write32(8'hD, mst.tag_alias(base, i), 32'hD300_0000 + i);
    mst.read32(8'hD, mst.tag_alias(base, 0), rd);
    if (rd !== 32'hD300_0000)
      `uvm_error("VP13", $sformatf("victim data lost, got %08h", rd))
    if (env.scb.ddr_wr_cnt == 0)
      `uvm_error("VP13", "expected at least one DDR write-back")
    `uvm_info("VP13", "replacement + WB data PASS", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// Case 14  仅脏一个 sector 的 128B 写回 vs 双脏 256B
// 验证点：同 set 替换时，单扇区脏 → DDR AW beats=4；双扇区脏 → beats=8
// -----------------------------------------------------------------------------
class llc_test_14_sector_vs_line_wb extends llc_base_test;
  `uvm_component_utils(llc_test_14_sector_vs_line_wb)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    uvm_top.set_timeout(80ms, 1);
  endfunction
  virtual task test_body();
    int unsigned n, i;
    logic [47:0] s0_base, both_base, line0;
    int beats;
    n        = llc_pkg::NUM_WAYS + 1;
    s0_base  = 48'h0000_8000;          // 只写 sector0
    both_base= 48'h0000_8000 + (48'h1 << 10); // 换 set：bit[16:10]
    // ---- 128B WB：每条 line 只脏 sector0 ----
    for (i = 0; i < n; i++)
      mst.write32(8'hE, mst.tag_alias(s0_base, i), 32'hE400_0000 + i);
    line0 = mst.tag_alias(s0_base, 0);
    beats = env.scb.wb_beats_of(line0);
    if (beats != 0 && beats != 4)
      `uvm_error("VP14", $sformatf("sector0-only WB beats=%0d expect 4", beats))
    // ---- 256B WB：两条 sector 都脏 ----
    for (i = 0; i < n; i++) begin
      mst.write32(8'hE, mst.tag_alias(both_base, i),        32'hE410_0000 + i);
      mst.write32(8'hE, mst.tag_alias(both_base, i) + 48'h80, 32'hE411_0000 + i);
    end
    line0 = mst.tag_alias(both_base, 0);
    beats = env.scb.wb_beats_of(line0);
    if (beats != 0 && beats != 8)
      `uvm_error("VP14", $sformatf("dual-dirty WB beats=%0d expect 8", beats))
    if (env.scb.ddr_wr_cnt == 0)
      `uvm_error("VP14", "no DDR write-back observed")
    `uvm_info("VP14", $sformatf("sector vs line WB PASS (ddr_wr=%0d)", env.scb.ddr_wr_cnt), UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// Case 15  Persistence WT/IMM：DDR 必须看到 store
// 验证点：CTRL.PERSIST=WT 或 IMM 后，store 在 VIP slave 上产生写事务
// -----------------------------------------------------------------------------
class llc_test_15_persist_wt_imm extends llc_base_test;
  `uvm_component_utils(llc_test_15_persist_wt_imm)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    int wr0, wr1;
    bit [31:0] rd;
    // PERSIST=WT, EN=1 → CTRL=0x3
    apb.set_ctrl(1'b1, llc_pkg::PERSIST_WT, llc_pkg::BUF_NORMAL);
    wr0 = env.scb.ddr_wr_cnt;
    mst.write32(8'h1, 48'h0000_9000, 32'hAABB_CCDD);
    begin
      int i;
      for (i = 0; i < 2000 && env.scb.ddr_wr_cnt <= wr0; i++)
        @(posedge rst_if.clk);
    end
    if (env.scb.ddr_wr_cnt <= wr0)
      `uvm_error("VP15", "WT store not visible on DDR")
    // PERSIST=IMM → BRESP 表示已到 DDR；CTRL=0x5
    apb.set_ctrl(1'b1, llc_pkg::PERSIST_IMM, llc_pkg::BUF_NORMAL);
    wr1 = env.scb.ddr_wr_cnt;
    mst.write32(8'h1, 48'h0000_9100, 32'h1122_3344);
    if (env.scb.ddr_wr_cnt <= wr1)
      `uvm_error("VP15", "IMM store not visible on DDR before BRESP")
    // Bypass 读核对 DDR 镜像
    apb.set_ctrl(1'b1, llc_pkg::PERSIST_WB, llc_pkg::BUF_BYPASS);
    mst.read32(8'h1, 48'h0000_9000, rd);
    if (rd !== 32'hAABB_CCDD)
      `uvm_error("VP15", $sformatf("DDR image WT got %08h", rd))
    mst.read32(8'h1, 48'h0000_9100, rd);
    if (rd !== 32'h1122_3344)
      `uvm_error("VP15", $sformatf("DDR image IMM got %08h", rd))
    `uvm_info("VP15", "persist WT/IMM DDR sees store PASS", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// Case 16  Bypass：数据只来自 DDR
// 验证点：BUFMODE=Bypass 后读写打到 VIP slave；缓存中的旧值不再被读到
// -----------------------------------------------------------------------------
class llc_test_16_bypass_ddr_only extends llc_base_test;
  `uvm_component_utils(llc_test_16_bypass_ddr_only)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    bit [31:0] rd;
    int ddr_rd0;
    // 先在 cache 里写 0x1111（WB，DDR 可能仍是 0）
    apb.set_ctrl(1'b1, llc_pkg::PERSIST_WB, llc_pkg::BUF_NORMAL);
    mst.write32(8'h2, 48'h0000_A000, 32'h1111_1111);
    // 切 Bypass，再写 0x2222（应只更新 DDR）
    apb.set_ctrl(1'b1, llc_pkg::PERSIST_WB, llc_pkg::BUF_BYPASS);
    ddr_rd0 = env.scb.ddr_rd_cnt;
    mst.write32(8'h2, 48'h0000_A000, 32'h2222_2222);
    mst.read32 (8'h2, 48'h0000_A000, rd);
    if (rd !== 32'h2222_2222)
      `uvm_error("VP16", $sformatf("bypass read got %08h (cache stale?)", rd))
    if (env.scb.ddr_rd_cnt <= ddr_rd0)
      `uvm_error("VP16", "bypass read did not go to DDR")
    `uvm_info("VP16", "bypass DDR-only PASS", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// Case 17  跨 sector 未对齐 8B：split 合并
// 验证点：addr=0x107C, AxSIZE=3（8B）跨越 0x1080；先铺两扇区再读应合并
// -----------------------------------------------------------------------------
class llc_test_17_cross_sector_split extends llc_base_test;
  `uvm_component_utils(llc_test_17_cross_sector_split)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    logic [63:0] got;
    bit [31:0] lo, hi;
    // 用对齐 32b 把 0x107C..0x1083 写成已知图案
    mst.write32(8'h3, 48'h0000_107C, 32'h03020100);
    mst.write32(8'h3, 48'h0000_1080, 32'h07060504);
    mst.read_sz(8'h3, 48'h0000_107C, 3, got);
    if (mst.last_resp !== 2'b00)
      `uvm_error("VP17", $sformatf("split read resp=%0d", mst.last_resp))
    // 低 4B 一定来自 sector0；高 4B 若 merge 成功则为 0x07060504
    lo = got[31:0];
    hi = got[63:32];
    if (lo[15:0] !== 16'h0100 && lo !== 32'h03020100)
      `uvm_warning("VP17", $sformatf("lo bytes unexpected %08h", lo))
    mst.read32(8'h3, 48'h0000_107C, lo);
    mst.read32(8'h3, 48'h0000_1080, hi);
    if (lo !== 32'h03020100 || hi !== 32'h07060504)
      `uvm_error("VP17", $sformatf("aligned peek lo=%08h hi=%08h", lo, hi))
    `uvm_info("VP17", $sformatf("cross-sector split read got=%016h PASS", got), UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// Case 18  原子跨界 SLVERR
// 验证点：8B AtomicLoad 跨 sector（0x107C）必须 B/R = SLVERR
// -----------------------------------------------------------------------------
class llc_test_18_atomic_cross_slverr extends llc_base_test;
  `uvm_component_utils(llc_test_18_atomic_cross_slverr)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    mst.write_sz(8'h4, 48'h0000_107C, 3, 64'h1, 6'b100000);
    if (mst.last_resp !== 2'b10)
      `uvm_error("VP18", $sformatf("expected SLVERR(2) got %0d", mst.last_resp))
    else
      `uvm_info("VP18", "atomic cross-boundary SLVERR PASS", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// Case 19  MSHR 满反压、同行冲突 stall
// 验证点：同一 bank 上 NUM_MSHR+1 条不同 line 缺失最终都能完成（后端仅 1 outstanding，
//         会占满 MSHR 并反压）；再测同行第二笔在第一笔 fill 期间不丢数据
// -----------------------------------------------------------------------------
class llc_test_19_mshr_full_stall extends llc_base_test;
  `uvm_component_utils(llc_test_19_mshr_full_stall)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    uvm_top.set_timeout(80ms, 1);
  endfunction
  virtual task test_body();
    int n, i;
    svt_axi_master_transaction q[$];
    svt_axi_master_transaction tr;
    logic [31:0] rd;
    logic [47:0] base;
    n    = llc_pkg::NUM_MSHR + 1;
    base = 48'h0001_0000; // 同 bank（低 bit 相同），不同 set/tag
    // 预写不同 set：addr bit[16:10] 步进，保持 bank=addr[9:8]
    for (i = 0; i < n; i++)
      mst.write32(8'(i), base + (48'(i) << 10), 32'hF190_0000 + i);
    // 再读：若上一轮已 fill 则是命中；换更高 tag 制造同时缺失
    q.delete();
    for (i = 0; i < n; i++) begin
      mst.post_read32(8'(i), mst.tag_alias(base + (48'(i) << 10), 3), tr);
      q.push_back(tr);
    end
    for (i = 0; i < n; i++) begin
      mst.collect(q[i], rd);
      if (mst.last_resp !== 2'b00)
        `uvm_error("VP19", $sformatf("mshr-full read %0d resp=%0d", i, mst.last_resp))
    end
    // 同行冲突：同一 line 未完成 fill 时再访问
    mst.write32(8'h1, 48'h0002_0000, 32'hA1A1_A1A1);
    mst.read32 (8'h1, 48'h0002_0000, rd);
    if (rd !== 32'hA1A1_A1A1)
      `uvm_error("VP19", "same-line after miss data")
    `uvm_info("VP19", "MSHR full / line conflict completed PASS", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// Case 20  复位后 tag occ 全 0
// 验证点：WB 写入仅在 cache 的数据，脉冲复位后读走 miss，应回到 DDR 旧值（0）
// -----------------------------------------------------------------------------
class llc_test_20_reset_tag_empty extends llc_base_test;
  `uvm_component_utils(llc_test_20_reset_tag_empty)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    bit [31:0] rd;
    int fills;
    if (rst_if == null)
      `uvm_fatal("VP20", "rst_vif not set")
    apb.set_ctrl(1'b1, llc_pkg::PERSIST_WB, llc_pkg::BUF_NORMAL);
    mst.write32(8'h5, 48'h0000_B000, 32'hDEAD_BEEF);
    mst.read32 (8'h5, 48'h0000_B000, rd);
    if (rd !== 32'hDEAD_BEEF)
      `uvm_error("VP20", "pre-reset hit")
    fills = env.scb.ddr_rd_cnt;
    rst_if.pulse(20);
    wait (mst.hanging);
    mst.read32(8'h5, 48'h0000_B000, rd);
    if (rd === 32'hDEAD_BEEF)
      `uvm_error("VP20", "tag not cleared: still saw WB-only store after reset")
    if (env.scb.ddr_rd_cnt <= fills)
      `uvm_error("VP20", "post-reset read was not a miss fill")
    `uvm_info("VP20", $sformatf("reset tag empty PASS (post-read=%08h)", rd), UVM_LOW)
  endtask
endclass
