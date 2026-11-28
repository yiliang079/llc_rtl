// =============================================================================
// FPV08  llc_top / llc_bank  — 顶层复位、后端 ARLEN、bank 编码
// =============================================================================
// 模块功能
//   llc_top：AXI slave/master + APB + 多 bank。SMOKE 几何 1 bank / 2-way /
//   8KB，和 DC 冒烟同一套。llc_bank：单 bank 控制 FSM（state 0..14），
//   管 tag/data/MSHR/替换。
//
// 为什么 formal
//   不证 hit/数据（SRAM 被 stopat，输出是自由符号）。只证「复位后 valid
//   必须为 0」「后端 fill 只能是 1 beat 或 1 sector」「bank state 编码
//   ≤14」。这三句和仿真 VP22/VP24 相同，但 formal 对任意前端激励成立。
//   不要编 llc_sva.sv：VP21 的 256 深 inflight[] 是监视器，不是有限不变量。
// =============================================================================

module llc_top_rst_sva (
    input logic clk,
    input logic rst_n,
    input logic s_bvalid,
    input logic s_rvalid,
    input logic m_awvalid,
    input logic m_wvalid,
    input logic m_arvalid,
    input logic m_arready,
    input logic [7:0] m_arlen,
    input logic [47:0] m_araddr,
    input logic pready,
    input logic pslverr
);
  // 复位时前端不得吐 B/R。VIP 若看到 valid，会当成上一笔事务的残留响应。
  a_rst_front: assert property (@(posedge clk)
      !rst_n |-> !s_bvalid && !s_rvalid);

  // 复位时后端不得发 AW/W/AR。否则 DRAM/VIP 会收下半笔 fill 或写回。
  a_rst_back: assert property (@(posedge clk)
      !rst_n |-> !m_awvalid && !m_wvalid && !m_arvalid);

  // CSR 在顶层仍必须随时可访问：pready=1 且无 SLVERR。和 FPV05 同一约定。
  a_apb_ready: assert property (@(posedge clk) disable iff (!rst_n)
      pready && !pslverr);

  // 与仿真 VP22 同一句：后端 fill 只允许 1 beat（len=0）或 1 sector（len=3）。
  // 其它 len 会和 data_array 的 4-beat 扇区步长对不齐。
  a_fill_len: assert property (@(posedge clk) disable iff (!rst_n)
      (m_arvalid && m_arready) |-> (m_arlen == 8'd0 || m_arlen == 8'd3));

  // 4-beat fill 可达，避免 a_fill_len 只在「永远 len=0」的死约束下成立。
  c_fill4: cover property (@(posedge clk) disable iff (!rst_n)
      m_arvalid && m_arlen == 8'd3);
endmodule

module llc_bank_legal_sva (
    input logic       clk,
    input logic       rst_n,
    input logic [3:0] state
);
  // bank FSM 合法编码 0..14。越界会跳进未定义 always_ff 分支，tag/data 失控。
  a_legal: assert property (@(posedge clk) disable iff (!rst_n)
      state <= 4'd14);

  // 复位必须回 IDLE(0)。残留 FILL/WB 态会在复位后立刻打后端。
  a_rst: assert property (@(posedge clk)
      !rst_n |-> state == 4'd0);
endmodule

bind llc_top llc_top_rst_sva u_fpv_top (
    .clk, .rst_n,
    .s_bvalid, .s_rvalid,
    .m_awvalid, .m_wvalid, .m_arvalid, .m_arready, .m_arlen, .m_araddr,
    .pready, .pslverr
);

bind llc_bank llc_bank_legal_sva u_fpv_bank (
    .clk, .rst_n, .state
);
