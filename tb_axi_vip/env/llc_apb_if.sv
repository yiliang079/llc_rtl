// -----------------------------------------------------------------------------
// llc_apb_if.sv
//
// 作用
//   简单 APB3 接口。CSR 不用 AXI VIP，由 llc_apb_driver 直接驱动这些信号。
//   tb_top 把它 set 进 config_db，键 "*apb*" / "vif"。
// -----------------------------------------------------------------------------
interface llc_apb_if (input logic clk, input logic rst_n);
  // ---- 声明：APB3 线 --------------------------------------------------------
  logic        psel;
  logic        penable;
  logic        pwrite;
  logic [11:0] paddr;
  logic [31:0] pwdata;
  logic [31:0] prdata;
  logic        pready;
  logic        pslverr;

  // ---- clocking / modport（driver 当前按 vif.xxx 直接采，未强制走 mcb） ----
  clocking mcb @(posedge clk);
    default input #1step output #0;
    output psel, penable, pwrite, paddr, pwdata;
    input  prdata, pready, pslverr;
  endclocking

  modport mst (clocking mcb, input clk, rst_n);
endinterface
