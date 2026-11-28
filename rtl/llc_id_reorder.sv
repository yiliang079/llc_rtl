// -----------------------------------------------------------------------------
// llc_id_reorder.sv
// Restores AXI same-ID order using per-ID sequence numbers on llc_resp_t.
// -----------------------------------------------------------------------------
module llc_id_reorder (
    input  logic               clk,
    input  logic               rst_n,

    input  llc_pkg::llc_resp_t in_resp,
    input  logic               in_v,
    output logic               in_r,

    output llc_pkg::llc_resp_t out_resp,
    output logic               out_v,
    input  logic               out_r
);

  import llc_pkg::*;

  localparam int unsigned DEPTH = ROB_DEPTH;

  llc_resp_t        buf_q [0:DEPTH-1];
  logic [DEPTH-1:0] valid_q;
  logic [3:0]       expect_seq [0:255];

  logic             free_v;
  logic [5:0]       free_idx;
  logic             hit;
  logic [5:0]       hit_idx;

  always_comb begin
    free_v   = 1'b0;
    free_idx = '0;
    for (int i = DEPTH-1; i >= 0; i--) begin
      if (!valid_q[i]) begin
        free_v   = 1'b1;
        free_idx = 6'(i);
      end
    end
    hit     = 1'b0;
    hit_idx = '0;
    out_resp = '0;
    for (int i = 0; i < DEPTH; i++) begin
      if (valid_q[i] && buf_q[i].seq == expect_seq[buf_q[i].id]) begin
        hit      = 1'b1;
        hit_idx  = 6'(i);
        out_resp = buf_q[i];
      end
    end
  end

  assign in_r  = free_v;
  assign out_v = hit;

  integer i;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      valid_q <= '0;
      for (i = 0; i < 256; i++)
        expect_seq[i] <= 4'd0;
      for (i = 0; i < DEPTH; i++)
        buf_q[i] <= '0;
    end else begin
      if (in_v && in_r) begin
        buf_q[free_idx]   <= in_resp;
        valid_q[free_idx] <= 1'b1;
      end
      if (out_v && out_r) begin
        valid_q[hit_idx] <= 1'b0;
        expect_seq[out_resp.id] <= expect_seq[out_resp.id] + 4'd1;
      end
    end
  end

endmodule
