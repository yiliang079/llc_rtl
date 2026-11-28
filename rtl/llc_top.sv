// -----------------------------------------------------------------------------
// llc_top.sv
// Last Level Cache top: AXI5 slave (cores) + AXI5 master (DDR) + APB CSR
// -----------------------------------------------------------------------------
module llc_top (
    input  logic clk,
    input  logic rst_n,

    // ---- Front AXI5 slave ----
    input  logic [llc_pkg::AXI_ID_W-1:0]    s_awid,
    input  logic [llc_pkg::AXI_ADDR_W-1:0]  s_awaddr,
    input  logic [7:0]                      s_awlen,
    input  logic [2:0]                      s_awsize,
    input  logic [1:0]                      s_awburst,
    input  logic [3:0]                      s_awqos,
    input  logic [5:0]                      s_awatop,
    input  logic [llc_pkg::AXI_USER_W-1:0]  s_awuser,
    input  logic                            s_awvalid,
    output logic                            s_awready,
    input  logic [llc_pkg::AXI_DATA_W-1:0]  s_wdata,
    input  logic [llc_pkg::AXI_STRB_W-1:0]  s_wstrb,
    input  logic                            s_wlast,
    input  logic                            s_wvalid,
    output logic                            s_wready,
    output logic [llc_pkg::AXI_ID_W-1:0]    s_bid,
    output logic [1:0]                      s_bresp,
    output logic                            s_bvalid,
    input  logic                            s_bready,
    input  logic [llc_pkg::AXI_ID_W-1:0]    s_arid,
    input  logic [llc_pkg::AXI_ADDR_W-1:0]  s_araddr,
    input  logic [7:0]                      s_arlen,
    input  logic [2:0]                      s_arsize,
    input  logic [1:0]                      s_arburst,
    input  logic [3:0]                      s_arqos,
    input  logic [llc_pkg::AXI_USER_W-1:0]  s_aruser,
    input  logic                            s_arvalid,
    output logic                            s_arready,
    output logic [llc_pkg::AXI_ID_W-1:0]    s_rid,
    output logic [llc_pkg::AXI_DATA_W-1:0]  s_rdata,
    output logic [1:0]                      s_rresp,
    output logic                            s_rlast,
    output logic                            s_rvalid,
    input  logic                            s_rready,

    // ---- Back AXI5 master (DDR) ----
    output logic [llc_pkg::AXI_ID_W-1:0]    m_awid,
    output logic [llc_pkg::AXI_ADDR_W-1:0]  m_awaddr,
    output logic [7:0]                      m_awlen,
    output logic [2:0]                      m_awsize,
    output logic [1:0]                      m_awburst,
    output logic [3:0]                      m_awqos,
    output logic [5:0]                      m_awatop,
    output logic                            m_awvalid,
    input  logic                            m_awready,
    output logic [llc_pkg::AXI_DATA_W-1:0]  m_wdata,
    output logic [llc_pkg::AXI_STRB_W-1:0]  m_wstrb,
    output logic                            m_wlast,
    output logic                            m_wvalid,
    input  logic                            m_wready,
    input  logic [llc_pkg::AXI_ID_W-1:0]    m_bid,
    input  logic [1:0]                      m_bresp,
    input  logic                            m_bvalid,
    output logic                            m_bready,
    output logic [llc_pkg::AXI_ID_W-1:0]    m_arid,
    output logic [llc_pkg::AXI_ADDR_W-1:0]  m_araddr,
    output logic [7:0]                      m_arlen,
    output logic [2:0]                      m_arsize,
    output logic [1:0]                      m_arburst,
    output logic [3:0]                      m_arqos,
    output logic                            m_arvalid,
    input  logic                            m_arready,
    input  logic [llc_pkg::AXI_ID_W-1:0]    m_rid,
    input  logic [llc_pkg::AXI_DATA_W-1:0]  m_rdata,
    input  logic [1:0]                      m_rresp,
    input  logic                            m_rlast,
    input  logic                            m_rvalid,
    output logic                            m_rready,

    // ---- APB CSR ----
    input  logic        psel,
    input  logic        penable,
    input  logic        pwrite,
    input  logic [11:0] paddr,
    input  logic [31:0] pwdata,
    output logic [31:0] prdata,
    output logic        pready,
    output logic        pslverr
);

  import llc_pkg::*;

  logic        llc_enable, lightest_on_qos0;
  logic [1:0]  persist, bufmode;

  llc_req_t  slv_req, spl_req;
  logic      slv_req_v, slv_req_r, spl_req_v, spl_req_r;
  llc_resp_t slv_resp, spl_oresp, rob_resp, mux_resp;
  logic      slv_resp_v, slv_resp_r, spl_oresp_v, spl_oresp_r;
  logic      rob_v, rob_r, mux_v, mux_r;
  llc_resp_t spl_iresp;
  logic      spl_iresp_v, spl_iresp_r;

  llc_csr u_csr (
      .pclk(clk), .presetn(rst_n),
      .psel(psel), .penable(penable), .pwrite(pwrite),
      .paddr(paddr), .pwdata(pwdata), .prdata(prdata),
      .pready(pready), .pslverr(pslverr),
      .llc_enable(llc_enable), .persist(persist), .bufmode(bufmode),
      .lightest_on_qos0(lightest_on_qos0),
      .hit_pulse(1'b0), .miss_pulse(1'b0)
  );

  llc_axi_slave u_slv (
      .clk(clk), .rst_n(rst_n),
      .lightest_on_qos0(lightest_on_qos0),
      .s_awid(s_awid), .s_awaddr(s_awaddr), .s_awlen(s_awlen), .s_awsize(s_awsize),
      .s_awburst(s_awburst), .s_awqos(s_awqos), .s_awatop(s_awatop), .s_awuser(s_awuser),
      .s_awvalid(s_awvalid), .s_awready(s_awready),
      .s_wdata(s_wdata), .s_wstrb(s_wstrb), .s_wlast(s_wlast),
      .s_wvalid(s_wvalid), .s_wready(s_wready),
      .s_bid(s_bid), .s_bresp(s_bresp), .s_bvalid(s_bvalid), .s_bready(s_bready),
      .s_arid(s_arid), .s_araddr(s_araddr), .s_arlen(s_arlen), .s_arsize(s_arsize),
      .s_arburst(s_arburst), .s_arqos(s_arqos), .s_aruser(s_aruser),
      .s_arvalid(s_arvalid), .s_arready(s_arready),
      .s_rid(s_rid), .s_rdata(s_rdata), .s_rresp(s_rresp), .s_rlast(s_rlast),
      .s_rvalid(s_rvalid), .s_rready(s_rready),
      .req_o(slv_req), .req_v(slv_req_v), .req_r(slv_req_r),
      .resp_i(slv_resp), .resp_v(slv_resp_v), .resp_r(slv_resp_r)
  );

  llc_cross_split u_split (
      .clk(clk), .rst_n(rst_n),
      .in_req(slv_req), .in_v(slv_req_v), .in_r(slv_req_r),
      .out_req(spl_req), .out_v(spl_req_v), .out_r(spl_req_r),
      .in_resp(spl_iresp), .in_resp_v(spl_iresp_v), .in_resp_r(spl_iresp_r),
      .out_resp(spl_oresp), .out_resp_v(spl_oresp_v), .out_resp_r(spl_oresp_r)
  );

  llc_id_reorder u_rob (
      .clk(clk), .rst_n(rst_n),
      .in_resp(spl_oresp), .in_v(spl_oresp_v), .in_r(spl_oresp_r),
      .out_resp(slv_resp), .out_v(slv_resp_v), .out_r(slv_resp_r)
  );

  // ---- banks ----
  logic [BANK_W-1:0] tgt_bank;
  assign tgt_bank = addr_bank(spl_req.addr);

  llc_req_t  b_req  [NUM_BANKS];
  logic      b_req_v[NUM_BANKS], b_req_r[NUM_BANKS];
  llc_resp_t b_resp [NUM_BANKS];
  logic      b_resp_v[NUM_BANKS], b_resp_r[NUM_BANKS];
  llc_mem_cmd_t b_cmd [NUM_BANKS];
  logic [NUM_BANKS-1:0] b_cmd_v, b_cmd_r;
  llc_mem_rsp_t mem_rsp;
  logic mem_rsp_v, mem_rsp_r_or;
  logic [NUM_BANKS-1:0] b_mr_r;

  logic [NUM_BANKS-1:0] fifo_full, fifo_empty;
  llc_req_t fifo_dout [NUM_BANKS];

  assign spl_req_r = !fifo_full[tgt_bank];

  genvar gi;
  generate
    for (gi = 0; gi < NUM_BANKS; gi++) begin : g_bank
      logic fifo_af;
      llc_fifo #(.DW($bits(llc_req_t)), .DEPTH(4)) u_rfifo (
          .clk(clk), .rst_n(rst_n),
          .we(spl_req_v && spl_req_r && (tgt_bank == BANK_W'(gi))),
          .din(spl_req),
          .full(fifo_full[gi]),
          .re(b_req_r[gi] && !fifo_empty[gi]),
          .dout(fifo_dout[gi]),
          .empty(fifo_empty[gi]),
          .almost_full(fifo_af)
      );
      assign b_req[gi]   = fifo_dout[gi];
      assign b_req_v[gi] = !fifo_empty[gi];

      llc_bank u_bank (
          .clk(clk), .rst_n(rst_n), .bank_id(BANK_W'(gi)),
          .req_i(b_req[gi]), .req_v(b_req_v[gi]), .req_r(b_req_r[gi]),
          .resp_o(b_resp[gi]), .resp_v(b_resp_v[gi]), .resp_r(b_resp_r[gi]),
          .mem_cmd_o(b_cmd[gi]), .mem_cmd_v(b_cmd_v[gi]), .mem_cmd_r(b_cmd_r[gi]),
          .mem_rsp_i(mem_rsp), .mem_rsp_v(mem_rsp_v && (mem_rsp.bank == BANK_W'(gi))),
          .mem_rsp_r(b_mr_r[gi]),
          .persist(persist), .bufmode(bufmode), .llc_enable(llc_enable)
      );
    end
  endgenerate

  assign mem_rsp_r_or = |b_mr_r;

  // resp RR from banks to split
  logic [NUM_BANKS-1:0] rgnt;
  logic                 rgnt_v;
  logic [BANK_W-1:0]    rgnt_id;
  logic [NUM_BANKS-1:0] rreq;

  always_comb begin
    for (int i = 0; i < NUM_BANKS; i++)
      rreq[i] = b_resp_v[i];
  end

  llc_rr_arb #(.N(NUM_BANKS)) u_rarb (
      .clk(clk), .rst_n(rst_n), .req(rreq), .gnt(rgnt), .gnt_v(rgnt_v), .gnt_id(rgnt_id)
  );

  assign spl_iresp   = b_resp[rgnt_id];
  assign spl_iresp_v = rgnt_v;
  always_comb begin
    for (int i = 0; i < NUM_BANKS; i++)
      b_resp_r[i] = rgnt[i] && spl_iresp_r;
  end

  llc_mem_cmd_t arb_cmd;
  logic         arb_cmd_v, arb_cmd_r;

  llc_mem_arb u_marb (
      .clk(clk), .rst_n(rst_n),
      .cmd_i(b_cmd), .cmd_v(b_cmd_v), .cmd_r(b_cmd_r),
      .cmd_o(arb_cmd), .cmd_v_o(arb_cmd_v), .cmd_r_i(arb_cmd_r)
  );

  llc_axi_master u_mst (
      .clk(clk), .rst_n(rst_n),
      .cmd_i(arb_cmd), .cmd_v(arb_cmd_v), .cmd_r(arb_cmd_r),
      .rsp_o(mem_rsp), .rsp_v(mem_rsp_v), .rsp_r(mem_rsp_r_or),
      .m_awid(m_awid), .m_awaddr(m_awaddr), .m_awlen(m_awlen), .m_awsize(m_awsize),
      .m_awburst(m_awburst), .m_awqos(m_awqos), .m_awatop(m_awatop),
      .m_awvalid(m_awvalid), .m_awready(m_awready),
      .m_wdata(m_wdata), .m_wstrb(m_wstrb), .m_wlast(m_wlast),
      .m_wvalid(m_wvalid), .m_wready(m_wready),
      .m_bid(m_bid), .m_bresp(m_bresp), .m_bvalid(m_bvalid), .m_bready(m_bready),
      .m_arid(m_arid), .m_araddr(m_araddr), .m_arlen(m_arlen), .m_arsize(m_arsize),
      .m_arburst(m_arburst), .m_arqos(m_arqos),
      .m_arvalid(m_arvalid), .m_arready(m_arready),
      .m_rid(m_rid), .m_rdata(m_rdata), .m_rresp(m_rresp), .m_rlast(m_rlast),
      .m_rvalid(m_rvalid), .m_rready(m_rready)
  );

endmodule
