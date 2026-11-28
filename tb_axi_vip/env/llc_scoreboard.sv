// -----------------------------------------------------------------------------
// llc_scoreboard.sv
//
// 作用
//   订阅 VIP monitor 的「完整事务」（不是 beat），做后端突发长度检查，
//   并给各 case 提供「某 line 最近一次写回多少拍」的查询。
//
// 检查点
//   DDR fill（slave 口上的读）= 1 或 4 beat
//   DDR WB  （slave 口上的写）= 1 / 4 / 8 beat
//   失败在 write_slv 里立刻 uvm_error，report_phase 再汇总一次。
// -----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_mst)
`uvm_analysis_imp_decl(_slv)

class llc_scoreboard extends uvm_component;
  `uvm_component_utils(llc_scoreboard)

  // ---- 声明：分析口 ---------------------------------------------------------
  uvm_analysis_imp_mst #(svt_axi_transaction, llc_scoreboard) mst_imp;
  uvm_analysis_imp_slv #(svt_axi_transaction, llc_scoreboard) slv_imp;

  // ---- 声明：前端按 ID 完成次数（host 侧） ----------------------------------
  int unsigned r_done[256];
  int unsigned wr_done[256];

  // ---- 声明：后端计数与最近一笔 --------------------------------------------
  int fill_len_err;
  int wb_len_err;
  int ddr_rd_cnt;
  int ddr_wr_cnt;
  int ddr_rd_beats;
  int ddr_wr_beats;
  int last_ddr_wr_beats;
  int last_ddr_rd_beats;
  logic [47:0] last_ddr_wr_addr;
  logic [47:0] last_ddr_rd_addr;

  // ---- 声明：按 256B line 记最近一次 WB 拍数 --------------------------------
  // key = 物理地址 >> 8（丢掉 line 内偏移）
  int wb_beats_line[logic [39:0]];

  function new(string name, uvm_component parent);
    super.new(name, parent);
    // ---- create：分析口必须在 new 里，connect_phase 之前就要存在 -----------
    mst_imp = new("mst_imp", this);
    slv_imp = new("slv_imp", this);
  endfunction

  // 前端 master monitor：只记账，不做对错判断（数据对错由 case 自己比）
  function void write_mst(svt_axi_transaction t);
    if (t.xact_type == svt_axi_transaction::READ)
      r_done[t.id]++;
    else
      wr_done[t.id]++;
    `uvm_info("SCB_MST", $sformatf("%s id=%0h addr=%h beats=%0d",
              t.xact_type.name(), t.id, t.addr, t.burst_length), UVM_HIGH)
  endfunction

  // 后端 slave monitor：fill / WB 突发长度
  function void write_slv(svt_axi_transaction t);
    int beats;
    beats = t.burst_length;
    if (t.xact_type == svt_axi_transaction::READ) begin
      ddr_rd_cnt++;
      ddr_rd_beats += beats;
      last_ddr_rd_beats = beats;
      last_ddr_rd_addr  = t.addr;
      if (beats != 1 && beats != 4) begin
        fill_len_err++;
        `uvm_error("SCB_FILL", $sformatf("DDR AR beats=%0d (expect 1 or 4) addr=%h", beats, t.addr))
      end
    end
    else begin
      ddr_wr_cnt++;
      ddr_wr_beats += beats;
      last_ddr_wr_beats = beats;
      last_ddr_wr_addr  = t.addr;
      wb_beats_line[t.addr[47:8]] = beats;
      if (beats != 1 && beats != 4 && beats != 8) begin
        wb_len_err++;
        `uvm_error("SCB_WB", $sformatf("DDR AW beats=%0d (expect 1/4/8) addr=%h", beats, t.addr))
      end
    end
  endfunction

  // 某物理地址所在 line 最近一次写回拍数；从未写回则 0
  function int wb_beats_of(logic [47:0] addr);
    logic [39:0] k;
    k = addr[47:8];
    if (wb_beats_line.exists(k))
      return wb_beats_line[k];
    return 0;
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("SCB", $sformatf("ddr_rd=%0d ddr_wr=%0d fill_err=%0d wb_err=%0d",
              ddr_rd_cnt, ddr_wr_cnt, fill_len_err, wb_len_err), UVM_LOW)
    if (fill_len_err + wb_len_err != 0)
      `uvm_error("SCB", "DDR burst-length checks failed")
  endfunction
endclass
