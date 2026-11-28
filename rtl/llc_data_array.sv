// -----------------------------------------------------------------------------
// llc_data_array.sv
// Per-bank data: NUM_WAYS x (NUM_SETS * BEATS_PER_LINE) x AXI_DATA_W
// Beat address = {index, beat_in_line[2:0]}  (8 beats x 32B = 256B)
// -----------------------------------------------------------------------------
module llc_data_array (
    input  logic                       clk,
    input  logic                       rst_n,
    input  logic                       ce,
    input  logic                       we,
    input  logic [llc_pkg::WAY_W-1:0]  way,
    input  logic [llc_pkg::SET_W-1:0]  index,
    input  logic [2:0]                 beat,
    input  logic [llc_pkg::AXI_DATA_W-1:0] din,
    input  logic [llc_pkg::AXI_STRB_W-1:0] wstrb,
    output logic [llc_pkg::AXI_DATA_W-1:0] dout
);

  import llc_pkg::*;

  localparam int unsigned DEPTH = NUM_SETS * BEATS_PER_LINE; // 1024
  localparam int unsigned DAW   = $clog2(DEPTH);

  logic [DAW-1:0] sram_addr;
  assign sram_addr = {index, beat};

  logic [NUM_WAYS-1:0]                 way_ce;
  logic [NUM_WAYS-1:0][AXI_DATA_W-1:0] way_dout;
  logic [WAY_W-1:0]                    way_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)
      way_q <= '0;
    else if (ce)
      way_q <= way;
  end

  assign dout = way_dout[way_q];

  genvar gi;
  generate
    for (gi = 0; gi < NUM_WAYS; gi = gi + 1) begin : g_way
      assign way_ce[gi] = ce && (way == WAY_W'(gi));
      llc_sram_1rw #(
          .DW    (AXI_DATA_W),
          .AW    (DAW),
          .DEPTH (DEPTH)
      ) u_sram (
          .clk   (clk),
          .rst_n (rst_n),
          .ce    (way_ce[gi]),
          .we    (we),
          .addr  (sram_addr),
          .din   (din),
          .wstrb (wstrb),
          .dout  (way_dout[gi])
      );
    end
  endgenerate

endmodule
