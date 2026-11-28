// -----------------------------------------------------------------------------
// llc_rst_if.sv
//
// 作用
//   复位句柄。tb_top 拉 rst_n；Case 20（复位后 tag 空）可调 pulse() 再冲一脚。
//   经 config_db 键 "rst_vif" 交给 llc_base_test / ddr_tm.run_clk。
// -----------------------------------------------------------------------------
interface llc_rst_if (input logic clk);
  // ---- 声明 -----------------------------------------------------------------
  logic rst_n;

  // ---- 任务：低 cycles 拍再抬高，再等 5 拍让 DUT 走出复位 -------------------
  task automatic pulse(int unsigned cycles = 20);
    rst_n = 1'b0;
    repeat (cycles) @(posedge clk);
    rst_n = 1'b1;
    repeat (5) @(posedge clk);
  endtask
  
endinterface
