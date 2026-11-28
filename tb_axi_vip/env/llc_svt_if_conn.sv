// -----------------------------------------------------------------------------
// llc_svt_if_conn.sv
// 把 Synopsys svt_axi_if 的 master/slave 子接口接到 llc_top 的扁平端口。
//
// 层次约定：一个 svt_axi_if 同时带 master_if[0] 和 slave_if[0]。
//   axi_if.master_if[0].* = VIP Master → DUT AXI Slave（核侧）
//   axi_if.slave_if[0].*  = DUT AXI Master → VIP Slave（DDR 侧）
// svt_axi_system_env 只认这一套 vif；拆成 front/back 两份会导致
// slave[0] 监视未驱动的 front_if.slave_if[0]，ARESETn 一直为 X。
// -----------------------------------------------------------------------------
`include "llc_tb_defines.svh"

module llc_svt_if_conn (
    input  logic clk,
    input  logic rst_n,
    svt_axi_if   axi_if,
    // DUT front (slave)
    output logic [llc_pkg::AXI_ID_W-1:0]    s_awid,
    output logic [llc_pkg::AXI_ADDR_W-1:0]  s_awaddr,
    output logic [7:0]                      s_awlen,
    output logic [2:0]                      s_awsize,
    output logic [1:0]                      s_awburst,
    output logic [3:0]                      s_awqos,
    output logic [5:0]                      s_awatop,
    output logic [llc_pkg::AXI_USER_W-1:0]  s_awuser,
    output logic                            s_awvalid,
    input  logic                            s_awready,
    output logic [llc_pkg::AXI_DATA_W-1:0]  s_wdata,
    output logic [llc_pkg::AXI_STRB_W-1:0]  s_wstrb,
    output logic                            s_wlast,
    output logic                            s_wvalid,
    input  logic                            s_wready,
    input  logic [llc_pkg::AXI_ID_W-1:0]    s_bid,
    input  logic [1:0]                      s_bresp,
    input  logic                            s_bvalid,
    output logic                            s_bready,
    output logic [llc_pkg::AXI_ID_W-1:0]    s_arid,
    output logic [llc_pkg::AXI_ADDR_W-1:0]  s_araddr,
    output logic [7:0]                      s_arlen,
    output logic [2:0]                      s_arsize,
    output logic [1:0]                      s_arburst,
    output logic [3:0]                      s_arqos,
    output logic [llc_pkg::AXI_USER_W-1:0]  s_aruser,
    output logic                            s_arvalid,
    input  logic                            s_arready,
    input  logic [llc_pkg::AXI_ID_W-1:0]    s_rid,
    input  logic [llc_pkg::AXI_DATA_W-1:0]  s_rdata,
    input  logic [1:0]                      s_rresp,
    input  logic                            s_rlast,
    input  logic                            s_rvalid,
    output logic                            s_rready,
    // DUT back (master)
    input  logic [llc_pkg::AXI_ID_W-1:0]    m_awid,
    input  logic [llc_pkg::AXI_ADDR_W-1:0]  m_awaddr,
    input  logic [7:0]                      m_awlen,
    input  logic [2:0]                      m_awsize,
    input  logic [1:0]                      m_awburst,
    input  logic [3:0]                      m_awqos,
    input  logic [5:0]                      m_awatop,
    input  logic                            m_awvalid,
    output logic                            m_awready,
    input  logic [llc_pkg::AXI_DATA_W-1:0]  m_wdata,
    input  logic [llc_pkg::AXI_STRB_W-1:0]  m_wstrb,
    input  logic                            m_wlast,
    input  logic                            m_wvalid,
    output logic                            m_wready,
    output logic [llc_pkg::AXI_ID_W-1:0]    m_bid,
    output logic [1:0]                      m_bresp,
    output logic                            m_bvalid,
    input  logic                            m_bready,
    input  logic [llc_pkg::AXI_ID_W-1:0]    m_arid,
    input  logic [llc_pkg::AXI_ADDR_W-1:0]  m_araddr,
    input  logic [7:0]                      m_arlen,
    input  logic [2:0]                      m_arsize,
    input  logic [1:0]                      m_arburst,
    input  logic [3:0]                      m_arqos,
    input  logic                            m_arvalid,
    output logic                            m_arready,
    output logic [llc_pkg::AXI_ID_W-1:0]    m_rid,
    output logic [llc_pkg::AXI_DATA_W-1:0]  m_rdata,
    output logic [1:0]                      m_rresp,
    output logic                            m_rlast,
    output logic                            m_rvalid,
    input  logic                            m_rready
);

  import llc_pkg::*;

  // ---- 时钟 / 复位 ----------------------------------------------------------
  // interconnect_resetn 由 VIP 内部 assign 自 master_if[0].aresetn，TB 不要再驱
  assign axi_if.common_aclk            = clk;
  assign axi_if.master_if[0].aresetn   = rst_n;
  assign axi_if.slave_if[0].aresetn    = rst_n;

  // ---- Front：VIP Master → DUT Slave ---------------------------------------
  assign s_awid    = AXI_ID_W'(axi_if.master_if[0].awid);
  assign s_awaddr  = AXI_ADDR_W'(axi_if.master_if[0].awaddr);
  assign s_awlen   = axi_if.master_if[0].awlen;
  assign s_awsize  = axi_if.master_if[0].awsize;
  assign s_awburst = axi_if.master_if[0].awburst;
  assign s_awqos   = axi_if.master_if[0].awqos;
  assign s_awatop  = axi_if.master_if[0].awatop;
  assign s_awuser  = AXI_USER_W'(axi_if.master_if[0].awuser);
  assign s_awvalid = axi_if.master_if[0].awvalid;
  assign axi_if.master_if[0].awready = s_awready;

  assign s_wdata  = AXI_DATA_W'(axi_if.master_if[0].wdata);
  assign s_wstrb  = AXI_STRB_W'(axi_if.master_if[0].wstrb);
  assign s_wlast  = axi_if.master_if[0].wlast;
  assign s_wvalid = axi_if.master_if[0].wvalid;
  assign axi_if.master_if[0].wready = s_wready;

  assign axi_if.master_if[0].bid    = s_bid;
  assign axi_if.master_if[0].bresp  = s_bresp;
  assign axi_if.master_if[0].bvalid = s_bvalid;
  assign s_bready = axi_if.master_if[0].bready;

  assign s_arid    = AXI_ID_W'(axi_if.master_if[0].arid);
  assign s_araddr  = AXI_ADDR_W'(axi_if.master_if[0].araddr);
  assign s_arlen   = axi_if.master_if[0].arlen;
  assign s_arsize  = axi_if.master_if[0].arsize;
  assign s_arburst = axi_if.master_if[0].arburst;
  assign s_arqos   = axi_if.master_if[0].arqos;
  assign s_aruser  = AXI_USER_W'(axi_if.master_if[0].aruser);
  assign s_arvalid = axi_if.master_if[0].arvalid;
  assign axi_if.master_if[0].arready = s_arready;

  assign axi_if.master_if[0].rid    = s_rid;
  assign axi_if.master_if[0].rdata  = s_rdata;
  assign axi_if.master_if[0].rresp  = s_rresp;
  assign axi_if.master_if[0].rlast  = s_rlast;
  assign axi_if.master_if[0].rvalid = s_rvalid;
  assign s_rready = axi_if.master_if[0].rready;

  // ---- Back：DUT Master → VIP Slave ----------------------------------------
  assign axi_if.slave_if[0].awid    = m_awid;
  assign axi_if.slave_if[0].awaddr  = m_awaddr;
  assign axi_if.slave_if[0].awlen   = m_awlen;
  assign axi_if.slave_if[0].awsize  = m_awsize;
  assign axi_if.slave_if[0].awburst = m_awburst;
  assign axi_if.slave_if[0].awlock  = '0;
  assign axi_if.slave_if[0].awcache = '0;
  assign axi_if.slave_if[0].awprot  = '0;
  assign axi_if.slave_if[0].awuser  = '0;
  assign axi_if.slave_if[0].awqos   = m_awqos;
  assign axi_if.slave_if[0].awatop  = m_awatop;
  assign axi_if.slave_if[0].awvalid = m_awvalid;
  assign m_awready = axi_if.slave_if[0].awready;

  assign axi_if.slave_if[0].wdata  = m_wdata;
  assign axi_if.slave_if[0].wstrb  = m_wstrb;
  assign axi_if.slave_if[0].wlast  = m_wlast;
  assign axi_if.slave_if[0].wvalid = m_wvalid;
  assign m_wready = axi_if.slave_if[0].wready;

  assign m_bid    = AXI_ID_W'(axi_if.slave_if[0].bid);
  assign m_bresp  = axi_if.slave_if[0].bresp;
  assign m_bvalid = axi_if.slave_if[0].bvalid;
  assign axi_if.slave_if[0].bready = m_bready;

  assign axi_if.slave_if[0].arid    = m_arid;
  assign axi_if.slave_if[0].araddr  = m_araddr;
  assign axi_if.slave_if[0].arlen   = m_arlen;
  assign axi_if.slave_if[0].arsize  = m_arsize;
  assign axi_if.slave_if[0].arburst = m_arburst;
  assign axi_if.slave_if[0].arlock  = '0;
  assign axi_if.slave_if[0].arcache = '0;
  assign axi_if.slave_if[0].arprot  = '0;
  assign axi_if.slave_if[0].aruser  = '0;
  assign axi_if.slave_if[0].arqos   = m_arqos;
  assign axi_if.slave_if[0].arvalid = m_arvalid;
  assign m_arready = axi_if.slave_if[0].arready;

  assign m_rid    = AXI_ID_W'(axi_if.slave_if[0].rid);
  assign m_rdata  = AXI_DATA_W'(axi_if.slave_if[0].rdata);
  assign m_rresp  = axi_if.slave_if[0].rresp;
  assign m_rlast  = axi_if.slave_if[0].rlast;
  assign m_rvalid = axi_if.slave_if[0].rvalid;
  assign axi_if.slave_if[0].rready = m_rready;

endmodule
