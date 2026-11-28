// =============================================================================
// FPV02  llc_fifo  — 同步 FWFT FIFO
// =============================================================================
// 模块功能
//   同步 flop FIFO：we/re + count，empty/full/almost_full，dout = mem[rptr]
//   （FWFT）。LLC slave 的 AW/AR 请求队列就是它。count 越界或空满同时
//   为真，握手会卡死或覆盖未读数据。
//
// 为什么 formal
//   不变量（count∈[0,DEPTH]、empty↔count==0）对任意 we/re 交错都必须成立。
//   仿真按事务打，很难覆盖「满时仍 we、空时仍 re、指针回绕」的全部组合。
//   DEPTH 缩到 4：不变量与产品 DEPTH=8 相同，状态可证完。
//   FWFT「空时写入 |=> dout==din」依赖未初始化 mem + 指针回绕，BMC 32
//   证不完，不放进默认门闩。
// =============================================================================
module llc_fifo_fpv (
    input  logic       clk,
    input  logic       rst_n,
    input  logic       we,
    input  logic [7:0] din,
    input  logic       re
);
  localparam int unsigned DW    = 8;
  localparam int unsigned DEPTH = 4;

  logic          full, empty, almost_full;
  logic [DW-1:0] dout;

  llc_fifo #(.DW(DW), .DEPTH(DEPTH)) dut (
      .clk(clk), .rst_n(rst_n),
      .we(we), .din(din), .full(full),
      .re(re), .dout(dout), .empty(empty), .almost_full(almost_full)
  );

  // 空且满在 DEPTH>0 时无定义：上游会同时停写又以为能读，或相反。
  a_mutex: assert property (@(posedge clk) disable iff (!rst_n)
      !(empty && full));

  // count 是唯一计数器，越 DEPTH 后 full/empty 公式全部失效。
  a_count: assert property (@(posedge clk) disable iff (!rst_n)
      dut.count <= DEPTH);

  // empty 必须由 count 导出，不能另做一套指针比较然后和 count 打架。
  a_empty_def: assert property (@(posedge clk) disable iff (!rst_n)
      empty == (dut.count == 0));

  // 同上：full 只能是 count==DEPTH。指针回绕后若用 wptr==rptr 当满会和空混淆。
  a_full_def: assert property (@(posedge clk) disable iff (!rst_n)
      full == (dut.count == DEPTH));

  // almost_full 给上游反压提前一格。阈值写错会在 DEPTH-1 才停，下一拍溢出。
  a_af: assert property (@(posedge clk) disable iff (!rst_n)
      almost_full == (dut.count >= DEPTH - 1));

  // 复位后必须是空队列。指针或 count 残留会让第一笔被当成旧数据弹出。
  a_rst: assert property (@(posedge clk)
      !rst_n |-> empty && !full && dut.count == 0 && dut.wptr == 0 && dut.rptr == 0);

  // 能填满：否则 a_full_def 可能在永远不满的约束下真空成立。
  c_fill: cover property (@(posedge clk) disable iff (!rst_n) full);
  // 能弹出：确认 re 不被 empty 永远挡住。
  c_pop:  cover property (@(posedge clk) disable iff (!rst_n) re && !empty);
endmodule
