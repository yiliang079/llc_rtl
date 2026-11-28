// -----------------------------------------------------------------------------
// llc_tag_array.sv
// Per-bank tag + occup + per-sector Valid/Dirty. 1-cycle read latency.
// -----------------------------------------------------------------------------
module llc_tag_array (
    input  logic                        clk,
    input  logic                        rst_n,
    input  logic                        rd_en,
    input  logic [llc_pkg::SET_W-1:0]   rd_index,
    output logic [llc_pkg::NUM_WAYS-1:0][llc_pkg::TAG_W-1:0] rd_tag,
    output logic [llc_pkg::NUM_WAYS-1:0]                     rd_occ,
    output logic [llc_pkg::NUM_WAYS-1:0][1:0]                rd_valid,
    output logic [llc_pkg::NUM_WAYS-1:0][1:0]                rd_dirty,
    input  logic                        wr_en,
    input  logic [llc_pkg::SET_W-1:0]   wr_index,
    input  logic [llc_pkg::WAY_W-1:0]   wr_way,
    input  logic [llc_pkg::TAG_W-1:0]   wr_tag,
    input  logic                        wr_occ,
    input  logic [1:0]                  wr_valid,
    input  logic [1:0]                  wr_dirty
);

  import llc_pkg::*;

  localparam int unsigned META_W = TAG_W + 1 + 2 + 2;

  logic [META_W-1:0] meta [0:NUM_WAYS-1][0:NUM_SETS-1];
  logic [SET_W-1:0]  rd_index_q;

  integer w, s;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (w = 0; w < NUM_WAYS; w = w + 1)
        for (s = 0; s < NUM_SETS; s = s + 1)
          meta[w][s] <= '0;
      rd_index_q <= '0;
    end else begin
      if (rd_en)
        rd_index_q <= rd_index;
      if (wr_en)
        meta[wr_way][wr_index] <= {wr_tag, wr_occ, wr_valid, wr_dirty};
    end
  end

  always_comb begin
    for (int wi = 0; wi < NUM_WAYS; wi++) begin
      rd_tag[wi]   = meta[wi][rd_index_q][META_W-1:5];
      rd_occ[wi]   = meta[wi][rd_index_q][4];
      rd_valid[wi] = meta[wi][rd_index_q][3:2];
      rd_dirty[wi] = meta[wi][rd_index_q][1:0];
    end
  end

endmodule
