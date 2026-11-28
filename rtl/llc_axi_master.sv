// -----------------------------------------------------------------------------
// llc_axi_master.sv
// Back-end AXI5 master to DDR. One outstanding mem command.
// Sector fill = 4 beats x 32B; line WB = 4 or 8 beats; bypass = 1 beat.
// -----------------------------------------------------------------------------
module llc_axi_master (
    input  logic                  clk,
    input  logic                  rst_n,

    input  llc_pkg::llc_mem_cmd_t cmd_i,
    input  logic                  cmd_v,
    output logic                  cmd_r,

    output llc_pkg::llc_mem_rsp_t rsp_o,
    output logic                  rsp_v,
    input  logic                  rsp_r,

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
    output logic                            m_rready
);

  import llc_pkg::*;

  typedef enum logic [2:0] {
    M_IDLE  = 3'd0,
    M_AR    = 3'd1,
    M_R     = 3'd2,
    M_AW    = 3'd3,
    M_W     = 3'd4,
    M_B     = 3'd5,
    M_RSP   = 3'd6
  } mst_e;

  mst_e st;
  llc_mem_cmd_t cmd;
  logic [2:0]   beat;
  logic [2:0]   nbeats_m1;
  logic [SECTOR_BITS-1:0] cap;
  logic [1:0]   resp_acc;
  llc_mem_rsp_t rsp_q;

  logic is_rd;
  assign is_rd = cmd.is_fill;

  always_comb begin
    if (cmd.single_beat)
      nbeats_m1 = 3'd0;
    else if (cmd.is_fill)
      nbeats_m1 = 3'd3;           // 128B
    else
      nbeats_m1 = cmd.both_sec ? 3'd7 : 3'd3;
  end

  logic [AXI_DATA_W-1:0] wbeat;
  always_comb begin
    if (cmd.single_beat)
      wbeat = cmd.beat_data;
    else if (!beat[2])
      wbeat = cmd.data0[256*beat[1:0] +: 256];
    else
      wbeat = cmd.data1[256*beat[1:0] +: 256];
  end

  assign cmd_r = (st == M_IDLE) && cmd_v;

  assign m_awid    = {cmd.bank, cmd.mshr_idx};
  assign m_awaddr  = cmd.single_beat ? cmd.addr : (cmd.both_sec ? line_align(cmd.addr)
                                                                : sector_align(cmd.addr));
  assign m_awlen   = {5'b0, nbeats_m1};
  assign m_awsize  = 3'(AXI_SIZE_MAX);
  assign m_awburst = BURST_INCR;
  assign m_awqos   = cmd.lightest ? 4'd0 : 4'd8;
  assign m_awatop  = 6'b0;
  assign m_awvalid = (st == M_AW);

  assign m_wdata   = wbeat;
  assign m_wstrb   = cmd.single_beat ? cmd.beat_strb : {AXI_STRB_W{1'b1}};
  assign m_wlast   = (beat == nbeats_m1);
  assign m_wvalid  = (st == M_W);
  assign m_bready  = (st == M_B);

  assign m_arid    = {cmd.bank, cmd.mshr_idx};
  assign m_araddr  = cmd.single_beat ? cmd.addr : sector_align(cmd.addr);
  assign m_arlen   = {5'b0, nbeats_m1};
  assign m_arsize  = 3'(AXI_SIZE_MAX);
  assign m_arburst = BURST_INCR;
  assign m_arqos   = cmd.lightest ? 4'd0 : 4'd8;
  assign m_arvalid = (st == M_AR);
  assign m_rready  = (st == M_R);

  assign rsp_o = rsp_q;
  assign rsp_v = (st == M_RSP);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      st      <= M_IDLE;
      cmd     <= '0;
      beat    <= '0;
      cap     <= '0;
      resp_acc<= AXI_OKAY;
      rsp_q   <= '0;
    end else begin
      unique case (st)
        M_IDLE: if (cmd_v) begin
          cmd      <= cmd_i;
          beat     <= '0;
          cap      <= '0;
          resp_acc <= AXI_OKAY;
          st       <= cmd_i.is_fill ? M_AR : M_AW;
        end
        M_AR: if (m_arready) st <= M_R;
        M_R: if (m_rvalid) begin
          cap[256*beat +: 256] <= m_rdata;
          if (m_rresp != AXI_OKAY)
            resp_acc <= m_rresp;
          if (m_rlast) begin
            rsp_q.valid        <= 1'b1;
            rsp_q.is_fill      <= 1'b1;
            rsp_q.bank         <= cmd.bank;
            rsp_q.mshr_idx     <= cmd.mshr_idx;
            rsp_q.data         <= cap;
            rsp_q.data[256*beat +: 256] <= m_rdata;
            rsp_q.resp         <= (m_rresp != AXI_OKAY) ? m_rresp : resp_acc;
            rsp_q.persist_wait <= cmd.persist_wait;
            rsp_q.id           <= cmd.id;
            rsp_q.seq          <= cmd.seq;
            st <= M_RSP;
          end else
            beat <= beat + 3'd1;
        end
        M_AW: if (m_awready) st <= M_W;
        M_W: if (m_wready) begin
          if (m_wlast)
            st <= M_B;
          else
            beat <= beat + 3'd1;
        end
        M_B: if (m_bvalid) begin
          if (cmd.need_rsp) begin
            rsp_q.valid        <= 1'b1;
            rsp_q.is_fill      <= 1'b0;
            rsp_q.bank         <= cmd.bank;
            rsp_q.mshr_idx     <= cmd.mshr_idx;
            rsp_q.data         <= '0;
            rsp_q.resp         <= m_bresp;
            rsp_q.persist_wait <= cmd.persist_wait;
            rsp_q.id           <= cmd.id;
            rsp_q.seq          <= cmd.seq;
            st <= M_RSP;
          end else begin
            // line WB / WT hit：bank 不等待 DDR 完成，立刻释放 master
            st <= M_IDLE;
          end
        end
        M_RSP: begin
          if (rsp_r)
            st <= M_IDLE;
        end
        default: st <= M_IDLE;
      endcase
    end
  end

endmodule
