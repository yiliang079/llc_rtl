// =============================================================================
// llc_tests_21_24.sv
//
// HTML §3 形式化刺激：每个 class = 1 个验证点。
// 断言本体在 env/llc_sva.sv（bind 进 DUT），本文件只打出会触发 property 的流量。
//
//   21  llc_test_21_sva_same_id_seq     VP21 同 ID RLAST 不超发
//   22  llc_test_22_sva_fill_arlen      VP22 后端 fill ARLEN ∈ {0,3}
//   23  llc_test_23_sva_hit_needs_valid VP23 命中读/原子 sector valid
//   24  llc_test_24_sva_fsm_legal       VP24 bank FSM 编码合法
// =============================================================================

// -----------------------------------------------------------------------------
// Case 21  s_rvalid && same_id → 完成序单调
// 验证点：同一 RID 多笔读（含 miss）按发出序完成；SVA 检查 RLAST 次数不超过 AR
// -----------------------------------------------------------------------------
class llc_test_21_sva_same_id_seq extends llc_base_test;
  `uvm_component_utils(llc_test_21_sva_same_id_seq)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    svt_axi_master_transaction q[$];
    svt_axi_master_transaction tr;
    logic [31:0] rd;
    int i;
    for (i = 0; i < 6; i++)
      mst.write32(8'h11, 48'h0000_C000 + (48'(i) << 8), 32'hE210_0000 + i);
    for (i = 0; i < 6; i++) begin
      mst.post_read32(8'h11, 48'h0000_C000 + (48'(i) << 8), tr);
      q.push_back(tr);
    end
    for (i = 0; i < 6; i++) begin
      mst.collect(q[i], rd);
      if (rd !== 32'hE210_0000 + i)
        `uvm_error("VP21", $sformatf("seq %0d got %08h", i, rd))
    end
    `uvm_info("VP21", "same-ID seq monotonic stimulus PASS (see SVA)", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// Case 22  fill ARLEN==3 除非 single-beat
// 验证点：正常 miss fill → DDR ARLEN=3（4 beat=128B）；Bypass 允许 ARLEN=0
//         断言 llc_back_fill_sva.a_fill_len
// -----------------------------------------------------------------------------
class llc_test_22_sva_fill_arlen extends llc_base_test;
  `uvm_component_utils(llc_test_22_sva_fill_arlen)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    bit [31:0] rd;
    int rd0;
    apb.set_ctrl(1'b1, llc_pkg::PERSIST_WB, llc_pkg::BUF_NORMAL);
    rd0 = env.scb.ddr_rd_cnt;
    mst.write32(8'h12, 48'h0000_D000, 32'h22);
    if (env.scb.last_ddr_rd_beats != 4 && env.scb.ddr_rd_cnt > rd0)
      `uvm_error("VP22", $sformatf("normal fill beats=%0d expect 4", env.scb.last_ddr_rd_beats))
    apb.set_ctrl(1'b1, llc_pkg::PERSIST_WB, llc_pkg::BUF_BYPASS);
    mst.read32(8'h12, 48'h0000_D100, rd);
    if (env.scb.last_ddr_rd_beats != 1 && env.scb.last_ddr_rd_beats != 4)
      `uvm_error("VP22", "bypass/fill beats not 1 or 4")
    `uvm_info("VP22", "fill ARLEN 0/3 stimulus PASS (see SVA)", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// Case 23  valid[s]==0 不可走命中路径
// 验证点：冷 miss 后再命中；SVA a_hit_needs_valid：hit_sec → t_valid[way][sec]
// -----------------------------------------------------------------------------
class llc_test_23_sva_hit_needs_valid extends llc_base_test;
  `uvm_component_utils(llc_test_23_sva_hit_needs_valid)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    bit [31:0] rd;
    mst.write32(8'h13, 48'h0000_E000, 32'h5A5A_5A5A);
    mst.read32 (8'h13, 48'h0000_E000, rd); // 命中，sector valid
    if (rd !== 32'h5A5A_5A5A)
      `uvm_error("VP23", "hit data")
    mst.write32(8'h13, 48'h0000_E080, 32'hA5A5_A5A5); // 另一 sector 从 invalid 填起
    mst.read32 (8'h13, 48'h0000_E080, rd);
    if (rd !== 32'hA5A5_A5A5)
      `uvm_error("VP23", "sector1 after fill")
    `uvm_info("VP23", "hit-needs-valid stimulus PASS (see SVA)", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// Case 24  bank FSM 合法编码（RTL 为二进制 0..14，含 S_MEM_WAIT）
// 验证点：命中 / miss fill / 替换路径都走一遍；SVA a_legal_state
// -----------------------------------------------------------------------------
class llc_test_24_sva_fsm_legal extends llc_base_test;
  `uvm_component_utils(llc_test_24_sva_fsm_legal)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    uvm_top.set_timeout(80ms, 1);
  endfunction
  virtual task test_body();
    int unsigned i, n;
    bit [31:0] rd;
    n = llc_pkg::NUM_WAYS + 1;
    mst.write32(8'h14, 48'h0000_F000, 32'h1);          // miss + fill
    mst.read32 (8'h14, 48'h0000_F000, rd);             // hit
    mst.write32(8'h14, 48'h0000_F080, 32'h2);          // 第二 sector
    for (i = 0; i < n; i++)                            // 替换，走过 WB 状态
      mst.write32(8'h14, mst.tag_alias(48'h0000_F000, i), 32'hF240_0000 + i);
    mst.read32(8'h14, 48'h0000_F000, rd);
    `uvm_info("VP24", "bank FSM legal-state stimulus PASS (see SVA)", UVM_LOW)
  endtask
endclass
