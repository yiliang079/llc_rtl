// -----------------------------------------------------------------------------
// llc_fifo.sv
// Simple flop FIFO, FWFT (first-word fall-through).
// -----------------------------------------------------------------------------
module llc_fifo #(
    parameter int unsigned DW    = 32,
    parameter int unsigned DEPTH = 8
) (
    input  logic          clk,
    input  logic          rst_n,
    input  logic          we,
    input  logic [DW-1:0] din,
    output logic          full,
    input  logic          re,
    output logic [DW-1:0] dout,
    output logic          empty,
    output logic          almost_full
);

  localparam int unsigned AW = (DEPTH <= 1) ? 1 : $clog2(DEPTH);

  logic [DW-1:0] mem [0:DEPTH-1];
  logic [AW-1:0] wptr, rptr;
  logic [AW:0]   count;

  assign empty       = (count == 0);
  assign full        = (count == DEPTH[AW:0]);
  assign almost_full = (count >= DEPTH[AW:0] - 1);
  assign dout        = mem[rptr];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      wptr  <= '0;
      rptr  <= '0;
      count <= '0;
    end else begin
      case ({we && !full, re && !empty})
        2'b10: count <= count + 1'b1;
        2'b01: count <= count - 1'b1;
        default: ;
      endcase
      if (we && !full) begin
        mem[wptr] <= din;
        wptr      <= (wptr == AW'(DEPTH-1)) ? '0 : wptr + 1'b1;
      end
      if (re && !empty) begin
        rptr <= (rptr == AW'(DEPTH-1)) ? '0 : rptr + 1'b1;
      end
    end
  end

endmodule
