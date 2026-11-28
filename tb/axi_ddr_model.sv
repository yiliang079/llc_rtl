// -----------------------------------------------------------------------------
// axi_ddr_model.sv
// Simple AXI5 memory model (DDR stand-in). Sparse 8MB byte array.
// -----------------------------------------------------------------------------
module axi_ddr_model #(
    parameter int unsigned MEM_BYTES = 8 * 1024 * 1024
) (
    input  logic clk,
    input  logic rst_n,

    input  logic [llc_pkg::AXI_ID_W-1:0]    awid,
    input  logic [llc_pkg::AXI_ADDR_W-1:0]  awaddr,
    input  logic [7:0]                      awlen,
    input  logic [2:0]                      awsize,
    input  logic [1:0]                      awburst,
    input  logic                            awvalid,
    output logic                            awready,
    input  logic [llc_pkg::AXI_DATA_W-1:0]  wdata,
    input  logic [llc_pkg::AXI_STRB_W-1:0]  wstrb,
    input  logic                            wlast,
    input  logic                            wvalid,
    output logic                            wready,
    output logic [llc_pkg::AXI_ID_W-1:0]    bid,
    output logic [1:0]                      bresp,
    output logic                            bvalid,
    input  logic                            bready,
    input  logic [llc_pkg::AXI_ID_W-1:0]    arid,
    input  logic [llc_pkg::AXI_ADDR_W-1:0]  araddr,
    input  logic [7:0]                      arlen,
    input  logic [2:0]                      arsize,
    input  logic [1:0]                      arburst,
    input  logic                            arvalid,
    output logic                            arready,
    output logic [llc_pkg::AXI_ID_W-1:0]    rid,
    output logic [llc_pkg::AXI_DATA_W-1:0]  rdata,
    output logic [1:0]                      rresp,
    output logic                            rlast,
    output logic                            rvalid,
    input  logic                            rready
);

  import llc_pkg::*;

  byte mem [0:MEM_BYTES-1];

  typedef enum logic [1:0] { IDLE, WR, RD } st_e;
  st_e st;

  logic [AXI_ID_W-1:0]   id_q;
  logic [AXI_ADDR_W-1:0] addr_q;
  logic [7:0]            len_q, beat_q;
  logic [2:0]            size_q;
  logic [AXI_DATA_W-1:0] rdata_q;
  logic                  rvalid_q, rlast_q, bvalid_q;

  assign awready = (st == IDLE);
  assign arready = (st == IDLE) && !awvalid;
  assign wready  = (st == WR);
  assign bvalid  = bvalid_q;
  assign bid     = id_q;
  assign bresp   = AXI_OKAY;
  assign rvalid  = rvalid_q;
  assign rdata   = rdata_q;
  assign rresp   = AXI_OKAY;
  assign rlast   = rlast_q;
  assign rid     = id_q;

  integer i;

  function automatic logic [AXI_ADDR_W-1:0] idx(input logic [AXI_ADDR_W-1:0] a);
    idx = a % AXI_ADDR_W'(MEM_BYTES);
  endfunction

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      st       <= IDLE;
      id_q     <= '0;
      addr_q   <= '0;
      len_q    <= '0;
      beat_q   <= '0;
      size_q   <= 3'd5;
      rdata_q  <= '0;
      rvalid_q <= 1'b0;
      rlast_q  <= 1'b0;
      bvalid_q <= 1'b0;
    end else begin
      if (bvalid_q && bready)
        bvalid_q <= 1'b0;
      if (rvalid_q && rready)
        rvalid_q <= 1'b0;

      unique case (st)
        IDLE: begin
          if (awvalid && awready) begin
            id_q   <= awid;
            addr_q <= awaddr;
            len_q  <= awlen;
            size_q <= awsize;
            beat_q <= 8'd0;
            st     <= WR;
          end else if (arvalid && arready) begin
            id_q   <= arid;
            addr_q <= araddr;
            len_q  <= arlen;
            size_q <= arsize;
            beat_q <= 8'd0;
            st     <= RD;
          end
        end
        WR: if (wvalid && wready) begin
          for (i = 0; i < AXI_STRB_W; i++)
            if (wstrb[i])
              mem[idx(addr_q) + AXI_ADDR_W'(i)] <= wdata[8*i +: 8];
          addr_q <= addr_q + (AXI_ADDR_W'(1) << size_q);
          beat_q <= beat_q + 8'd1;
          if (wlast) begin
            bvalid_q <= 1'b1;
            st       <= IDLE;
          end
        end
        RD: if (!rvalid_q || rready) begin
          for (i = 0; i < AXI_STRB_W; i++)
            rdata_q[8*i +: 8] <= mem[idx(addr_q) + AXI_ADDR_W'(i)];
          rvalid_q <= 1'b1;
          rlast_q  <= (beat_q == len_q);
          addr_q   <= addr_q + (AXI_ADDR_W'(1) << size_q);
          beat_q   <= beat_q + 8'd1;
          if (beat_q == len_q)
            st <= IDLE;
        end
        default: st <= IDLE;
      endcase
    end
  end

endmodule
