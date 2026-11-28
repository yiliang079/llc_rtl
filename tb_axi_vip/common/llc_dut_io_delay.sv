// -----------------------------------------------------------------------------
// llc_dut_io_delay.sv
// 插在 VIP/APB 与 llc_top 之间。每 bit 延迟来自 SDF 抽取（llc_io_bit_delay.svh）：
//   输入 T_tb = max(0, Tclk_max + Thold - Tpin2d) + 1ps
//   输出 T_tb = 1ps（Q→port 已在 DUT SDF 里，避免 0-delay 环）
// clk 直通（SDF 时钟树）。rst_n 走入向延迟。
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`include "llc_tb_defines.svh"

module llc_dut_io_delay (
    // ---- 声明：时钟 / 复位 --------------------------------------------------
    input  wire clk,
    input  wire rst_n,
    output wire dut_clk,
    output wire dut_rst_n,

    // ---- 声明：VIP 侧前端（s_*）---------------------------------------------
    input  wire [llc_pkg::AXI_ID_W-1:0]    s_awid,
    input  wire [llc_pkg::AXI_ADDR_W-1:0]  s_awaddr,
    input  wire [7:0]                      s_awlen,
    input  wire [2:0]                      s_awsize,
    input  wire [1:0]                      s_awburst,
    input  wire [3:0]                      s_awqos,
    input  wire [5:0]                      s_awatop,
    input  wire [llc_pkg::AXI_USER_W-1:0]  s_awuser,
    input  wire                            s_awvalid,
    output wire                            s_awready,
    input  wire [llc_pkg::AXI_DATA_W-1:0]  s_wdata,
    input  wire [llc_pkg::AXI_STRB_W-1:0]  s_wstrb,
    input  wire                            s_wlast,
    input  wire                            s_wvalid,
    output wire                            s_wready,
    output wire [llc_pkg::AXI_ID_W-1:0]    s_bid,
    output wire [1:0]                      s_bresp,
    output wire                            s_bvalid,
    input  wire                            s_bready,
    input  wire [llc_pkg::AXI_ID_W-1:0]    s_arid,
    input  wire [llc_pkg::AXI_ADDR_W-1:0]  s_araddr,
    input  wire [7:0]                      s_arlen,
    input  wire [2:0]                      s_arsize,
    input  wire [1:0]                      s_arburst,
    input  wire [3:0]                      s_arqos,
    input  wire [llc_pkg::AXI_USER_W-1:0]  s_aruser,
    input  wire                            s_arvalid,
    output wire                            s_arready,
    output wire [llc_pkg::AXI_ID_W-1:0]    s_rid,
    output wire [llc_pkg::AXI_DATA_W-1:0]  s_rdata,
    output wire [1:0]                      s_rresp,
    output wire                            s_rlast,
    output wire                            s_rvalid,
    input  wire                            s_rready,

    // ---- 声明：VIP 侧后端（m_*）---------------------------------------------
    output wire [llc_pkg::AXI_ID_W-1:0]    m_awid,
    output wire [llc_pkg::AXI_ADDR_W-1:0]  m_awaddr,
    output wire [7:0]                      m_awlen,
    output wire [2:0]                      m_awsize,
    output wire [1:0]                      m_awburst,
    output wire [3:0]                      m_awqos,
    output wire [5:0]                      m_awatop,
    output wire                            m_awvalid,
    input  wire                            m_awready,
    output wire [llc_pkg::AXI_DATA_W-1:0]  m_wdata,
    output wire [llc_pkg::AXI_STRB_W-1:0]  m_wstrb,
    output wire                            m_wlast,
    output wire                            m_wvalid,
    input  wire                            m_wready,
    input  wire [llc_pkg::AXI_ID_W-1:0]    m_bid,
    input  wire [1:0]                      m_bresp,
    input  wire                            m_bvalid,
    output wire                            m_bready,
    output wire [llc_pkg::AXI_ID_W-1:0]    m_arid,
    output wire [llc_pkg::AXI_ADDR_W-1:0]  m_araddr,
    output wire [7:0]                      m_arlen,
    output wire [2:0]                      m_arsize,
    output wire [1:0]                      m_arburst,
    output wire [3:0]                      m_arqos,
    output wire                            m_arvalid,
    input  wire                            m_arready,
    input  wire [llc_pkg::AXI_ID_W-1:0]    m_rid,
    input  wire [llc_pkg::AXI_DATA_W-1:0]  m_rdata,
    input  wire [1:0]                      m_rresp,
    input  wire                            m_rlast,
    input  wire                            m_rvalid,
    output wire                            m_rready,

    // ---- 声明：APB（VIP/agent 侧）-------------------------------------------
    input  wire        psel, penable, pwrite,
    input  wire [11:0] paddr,
    input  wire [31:0] pwdata,
    output wire [31:0] prdata,
    output wire        pready, pslverr,

    // ---- 声明：DUT 侧前端 ---------------------------------------------------
    output wire [llc_pkg::AXI_ID_W-1:0]    dut_s_awid,
    output wire [llc_pkg::AXI_ADDR_W-1:0]  dut_s_awaddr,
    output wire [7:0]                      dut_s_awlen,
    output wire [2:0]                      dut_s_awsize,
    output wire [1:0]                      dut_s_awburst,
    output wire [3:0]                      dut_s_awqos,
    output wire [5:0]                      dut_s_awatop,
    output wire [llc_pkg::AXI_USER_W-1:0]  dut_s_awuser,
    output wire                            dut_s_awvalid,
    input  wire                            dut_s_awready,
    output wire [llc_pkg::AXI_DATA_W-1:0]  dut_s_wdata,
    output wire [llc_pkg::AXI_STRB_W-1:0]  dut_s_wstrb,
    output wire                            dut_s_wlast,
    output wire                            dut_s_wvalid,
    input  wire                            dut_s_wready,
    input  wire [llc_pkg::AXI_ID_W-1:0]    dut_s_bid,
    input  wire [1:0]                      dut_s_bresp,
    input  wire                            dut_s_bvalid,
    output wire                            dut_s_bready,
    output wire [llc_pkg::AXI_ID_W-1:0]    dut_s_arid,
    output wire [llc_pkg::AXI_ADDR_W-1:0]  dut_s_araddr,
    output wire [7:0]                      dut_s_arlen,
    output wire [2:0]                      dut_s_arsize,
    output wire [1:0]                      dut_s_arburst,
    output wire [3:0]                      dut_s_arqos,
    output wire [llc_pkg::AXI_USER_W-1:0]  dut_s_aruser,
    output wire                            dut_s_arvalid,
    input  wire                            dut_s_arready,
    input  wire [llc_pkg::AXI_ID_W-1:0]    dut_s_rid,
    input  wire [llc_pkg::AXI_DATA_W-1:0]  dut_s_rdata,
    input  wire [1:0]                      dut_s_rresp,
    input  wire                            dut_s_rlast,
    input  wire                            dut_s_rvalid,
    output wire                            dut_s_rready,

    // ---- 声明：DUT 侧后端 ---------------------------------------------------
    input  wire [llc_pkg::AXI_ID_W-1:0]    dut_m_awid,
    input  wire [llc_pkg::AXI_ADDR_W-1:0]  dut_m_awaddr,
    input  wire [7:0]                      dut_m_awlen,
    input  wire [2:0]                      dut_m_awsize,
    input  wire [1:0]                      dut_m_awburst,
    input  wire [3:0]                      dut_m_awqos,
    input  wire [5:0]                      dut_m_awatop,
    input  wire                            dut_m_awvalid,
    output wire                            dut_m_awready,
    input  wire [llc_pkg::AXI_DATA_W-1:0]  dut_m_wdata,
    input  wire [llc_pkg::AXI_STRB_W-1:0]  dut_m_wstrb,
    input  wire                            dut_m_wlast,
    input  wire                            dut_m_wvalid,
    output wire                            dut_m_wready,
    output wire [llc_pkg::AXI_ID_W-1:0]    dut_m_bid,
    output wire [1:0]                      dut_m_bresp,
    output wire                            dut_m_bvalid,
    input  wire                            dut_m_bready,
    input  wire [llc_pkg::AXI_ID_W-1:0]    dut_m_arid,
    input  wire [llc_pkg::AXI_ADDR_W-1:0]  dut_m_araddr,
    input  wire [7:0]                      dut_m_arlen,
    input  wire [2:0]                      dut_m_arsize,
    input  wire [1:0]                      dut_m_arburst,
    input  wire [3:0]                      dut_m_arqos,
    input  wire                            dut_m_arvalid,
    output wire                            dut_m_arready,
    output wire [llc_pkg::AXI_ID_W-1:0]    dut_m_rid,
    output wire [llc_pkg::AXI_DATA_W-1:0]  dut_m_rdata,
    output wire [1:0]                      dut_m_rresp,
    output wire                            dut_m_rlast,
    output wire                            dut_m_rvalid,
    input  wire                            dut_m_rready,

    // ---- 声明：DUT 侧 APB ---------------------------------------------------
    output wire        dut_psel, dut_penable, dut_pwrite,
    output wire [11:0] dut_paddr,
    output wire [31:0] dut_pwdata,
    input  wire [31:0] dut_prdata,
    input  wire        dut_pready, dut_pslverr
);
  import llc_pkg::*;
  `include "llc_io_bit_delay.svh"

  // ---- 时钟直通；复位走入向 delay ------------------------------------------
  assign dut_clk = clk;
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_rst_n))     u_rst      (.d(rst_n),     .z(dut_rst_n));

  // ---- 前端：VIP → DUT（AW/W/AR）与 DUT → VIP（B/R ready 反向） ------------
  llc_io_delay #(.W(AXI_ID_W),   .DELAYS(LLC_DLY_s_awid))    u_s_awid   (.d(s_awid),    .z(dut_s_awid));
  llc_io_delay #(.W(AXI_ADDR_W), .DELAYS(LLC_DLY_s_awaddr))  u_s_awaddr (.d(s_awaddr),  .z(dut_s_awaddr));
  llc_io_delay #(.W(8),          .DELAYS(LLC_DLY_s_awlen))   u_s_awlen  (.d(s_awlen),   .z(dut_s_awlen));
  llc_io_delay #(.W(3),          .DELAYS(LLC_DLY_s_awsize))  u_s_awsize (.d(s_awsize),  .z(dut_s_awsize));
  llc_io_delay #(.W(2),          .DELAYS(LLC_DLY_s_awburst)) u_s_awburst(.d(s_awburst), .z(dut_s_awburst));
  llc_io_delay #(.W(4),          .DELAYS(LLC_DLY_s_awqos))   u_s_awqos  (.d(s_awqos),   .z(dut_s_awqos));
  llc_io_delay #(.W(6),          .DELAYS(LLC_DLY_s_awatop))  u_s_awatop (.d(s_awatop),  .z(dut_s_awatop));
  llc_io_delay #(.W(AXI_USER_W), .DELAYS(LLC_DLY_s_awuser))  u_s_awuser (.d(s_awuser),  .z(dut_s_awuser));
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_s_awvalid)) u_s_awvalid(.d(s_awvalid), .z(dut_s_awvalid));
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_s_awready)) u_s_awready(.d(dut_s_awready), .z(s_awready));
  llc_io_delay #(.W(AXI_DATA_W), .DELAYS(LLC_DLY_s_wdata))   u_s_wdata  (.d(s_wdata),   .z(dut_s_wdata));
  llc_io_delay #(.W(AXI_STRB_W), .DELAYS(LLC_DLY_s_wstrb))   u_s_wstrb  (.d(s_wstrb),   .z(dut_s_wstrb));
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_s_wlast))   u_s_wlast  (.d(s_wlast),   .z(dut_s_wlast));
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_s_wvalid))  u_s_wvalid (.d(s_wvalid),  .z(dut_s_wvalid));
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_s_wready))  u_s_wready (.d(dut_s_wready), .z(s_wready));
  llc_io_delay #(.W(AXI_ID_W),   .DELAYS(LLC_DLY_s_bid))     u_s_bid    (.d(dut_s_bid), .z(s_bid));
  llc_io_delay #(.W(2),          .DELAYS(LLC_DLY_s_bresp))   u_s_bresp  (.d(dut_s_bresp), .z(s_bresp));
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_s_bvalid))  u_s_bvalid (.d(dut_s_bvalid), .z(s_bvalid));
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_s_bready))  u_s_bready (.d(s_bready),  .z(dut_s_bready));
  llc_io_delay #(.W(AXI_ID_W),   .DELAYS(LLC_DLY_s_arid))    u_s_arid   (.d(s_arid),    .z(dut_s_arid));
  llc_io_delay #(.W(AXI_ADDR_W), .DELAYS(LLC_DLY_s_araddr))  u_s_araddr (.d(s_araddr),  .z(dut_s_araddr));
  llc_io_delay #(.W(8),          .DELAYS(LLC_DLY_s_arlen))   u_s_arlen  (.d(s_arlen),   .z(dut_s_arlen));
  llc_io_delay #(.W(3),          .DELAYS(LLC_DLY_s_arsize))  u_s_arsize (.d(s_arsize),  .z(dut_s_arsize));
  llc_io_delay #(.W(2),          .DELAYS(LLC_DLY_s_arburst)) u_s_arburst(.d(s_arburst), .z(dut_s_arburst));
  llc_io_delay #(.W(4),          .DELAYS(LLC_DLY_s_arqos))   u_s_arqos  (.d(s_arqos),   .z(dut_s_arqos));
  llc_io_delay #(.W(AXI_USER_W), .DELAYS(LLC_DLY_s_aruser))  u_s_aruser (.d(s_aruser),  .z(dut_s_aruser));
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_s_arvalid)) u_s_arvalid(.d(s_arvalid), .z(dut_s_arvalid));
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_s_arready)) u_s_arready(.d(dut_s_arready), .z(s_arready));
  llc_io_delay #(.W(AXI_ID_W),   .DELAYS(LLC_DLY_s_rid))     u_s_rid    (.d(dut_s_rid), .z(s_rid));
  llc_io_delay #(.W(AXI_DATA_W), .DELAYS(LLC_DLY_s_rdata))   u_s_rdata  (.d(dut_s_rdata), .z(s_rdata));
  llc_io_delay #(.W(2),          .DELAYS(LLC_DLY_s_rresp))   u_s_rresp  (.d(dut_s_rresp), .z(s_rresp));
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_s_rlast))   u_s_rlast  (.d(dut_s_rlast), .z(s_rlast));
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_s_rvalid))  u_s_rvalid (.d(dut_s_rvalid), .z(s_rvalid));
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_s_rready))  u_s_rready (.d(s_rready),  .z(dut_s_rready));

  // ---- 后端：DUT → VIP（AW/W/AR）与 VIP → DUT（B/R ready 反向） ------------
  llc_io_delay #(.W(AXI_ID_W),   .DELAYS(LLC_DLY_m_awid))    u_m_awid   (.d(dut_m_awid),   .z(m_awid));
  llc_io_delay #(.W(AXI_ADDR_W), .DELAYS(LLC_DLY_m_awaddr))  u_m_awaddr (.d(dut_m_awaddr), .z(m_awaddr));
  llc_io_delay #(.W(8),          .DELAYS(LLC_DLY_m_awlen))   u_m_awlen  (.d(dut_m_awlen),  .z(m_awlen));
  llc_io_delay #(.W(3),          .DELAYS(LLC_DLY_m_awsize))  u_m_awsize (.d(dut_m_awsize), .z(m_awsize));
  llc_io_delay #(.W(2),          .DELAYS(LLC_DLY_m_awburst)) u_m_awburst(.d(dut_m_awburst),.z(m_awburst));
  llc_io_delay #(.W(4),          .DELAYS(LLC_DLY_m_awqos))   u_m_awqos  (.d(dut_m_awqos),  .z(m_awqos));
  llc_io_delay #(.W(6),          .DELAYS(LLC_DLY_m_awatop))  u_m_awatop (.d(dut_m_awatop), .z(m_awatop));
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_m_awvalid)) u_m_awvalid(.d(dut_m_awvalid),.z(m_awvalid));
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_m_awready)) u_m_awready(.d(m_awready),    .z(dut_m_awready));
  llc_io_delay #(.W(AXI_DATA_W), .DELAYS(LLC_DLY_m_wdata))   u_m_wdata  (.d(dut_m_wdata),  .z(m_wdata));
  llc_io_delay #(.W(AXI_STRB_W), .DELAYS(LLC_DLY_m_wstrb))   u_m_wstrb  (.d(dut_m_wstrb),  .z(m_wstrb));
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_m_wlast))   u_m_wlast  (.d(dut_m_wlast),  .z(m_wlast));
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_m_wvalid))  u_m_wvalid (.d(dut_m_wvalid), .z(m_wvalid));
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_m_wready))  u_m_wready (.d(m_wready),     .z(dut_m_wready));
  llc_io_delay #(.W(AXI_ID_W),   .DELAYS(LLC_DLY_m_bid))     u_m_bid    (.d(m_bid),        .z(dut_m_bid));
  llc_io_delay #(.W(2),          .DELAYS(LLC_DLY_m_bresp))   u_m_bresp  (.d(m_bresp),      .z(dut_m_bresp));
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_m_bvalid))  u_m_bvalid (.d(m_bvalid),     .z(dut_m_bvalid));
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_m_bready))  u_m_bready (.d(dut_m_bready), .z(m_bready));
  llc_io_delay #(.W(AXI_ID_W),   .DELAYS(LLC_DLY_m_arid))    u_m_arid   (.d(dut_m_arid),   .z(m_arid));
  llc_io_delay #(.W(AXI_ADDR_W), .DELAYS(LLC_DLY_m_araddr))  u_m_araddr (.d(dut_m_araddr), .z(m_araddr));
  llc_io_delay #(.W(8),          .DELAYS(LLC_DLY_m_arlen))   u_m_arlen  (.d(dut_m_arlen),  .z(m_arlen));
  llc_io_delay #(.W(3),          .DELAYS(LLC_DLY_m_arsize))  u_m_arsize (.d(dut_m_arsize), .z(m_arsize));
  llc_io_delay #(.W(2),          .DELAYS(LLC_DLY_m_arburst)) u_m_arburst(.d(dut_m_arburst),.z(m_arburst));
  llc_io_delay #(.W(4),          .DELAYS(LLC_DLY_m_arqos))   u_m_arqos  (.d(dut_m_arqos),  .z(m_arqos));
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_m_arvalid)) u_m_arvalid(.d(dut_m_arvalid),.z(m_arvalid));
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_m_arready)) u_m_arready(.d(m_arready),    .z(dut_m_arready));
  llc_io_delay #(.W(AXI_ID_W),   .DELAYS(LLC_DLY_m_rid))     u_m_rid    (.d(m_rid),        .z(dut_m_rid));
  llc_io_delay #(.W(AXI_DATA_W), .DELAYS(LLC_DLY_m_rdata))   u_m_rdata  (.d(m_rdata),      .z(dut_m_rdata));
  llc_io_delay #(.W(2),          .DELAYS(LLC_DLY_m_rresp))   u_m_rresp  (.d(m_rresp),      .z(dut_m_rresp));
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_m_rlast))   u_m_rlast  (.d(m_rlast),      .z(dut_m_rlast));
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_m_rvalid))  u_m_rvalid (.d(m_rvalid),     .z(dut_m_rvalid));
  llc_io_delay #(.W(1),          .DELAYS(LLC_DLY_m_rready))  u_m_rready (.d(dut_m_rready), .z(m_rready));

  // ---- APB：agent → DUT；prdata/pready/pslverr 反向 -------------------------
  llc_io_delay #(.W(1),  .DELAYS(LLC_DLY_psel))    u_psel    (.d(psel),    .z(dut_psel));
  llc_io_delay #(.W(1),  .DELAYS(LLC_DLY_penable)) u_penable (.d(penable), .z(dut_penable));
  llc_io_delay #(.W(1),  .DELAYS(LLC_DLY_pwrite))  u_pwrite  (.d(pwrite),  .z(dut_pwrite));
  llc_io_delay #(.W(12), .DELAYS(LLC_DLY_paddr))   u_paddr   (.d(paddr),   .z(dut_paddr));
  llc_io_delay #(.W(32), .DELAYS(LLC_DLY_pwdata))  u_pwdata  (.d(pwdata),  .z(dut_pwdata));
  llc_io_delay #(.W(32), .DELAYS(LLC_DLY_prdata))  u_prdata  (.d(dut_prdata),  .z(prdata));
  llc_io_delay #(.W(1),  .DELAYS(LLC_DLY_pready))  u_pready  (.d(dut_pready),  .z(pready));
  llc_io_delay #(.W(1),  .DELAYS(LLC_DLY_pslverr)) u_pslverr (.d(dut_pslverr), .z(pslverr));
endmodule
