// -----------------------------------------------------------------------------
// llc_sram_1rw.sv
// Generic 1RW SRAM model: 1-cycle latency, byte-strobe writes, read-old
// Maps to foundry SRAM / FPGA BRAM.
// -----------------------------------------------------------------------------
module llc_sram_1rw #(
    parameter int unsigned DW    = 256,
    parameter int unsigned AW    = 10,
    parameter int unsigned DEPTH = 1024
) (
    input  logic              clk,
    input  logic              rst_n,
    input  logic              ce,
    input  logic              we,
    input  logic [AW-1:0]     addr,
    input  logic [DW-1:0]     din,
    input  logic [DW/8-1:0]   wstrb,
    output logic [DW-1:0]     dout
);

  localparam int unsigned STRB = DW / 8;

  logic [DW-1:0] mem [0:DEPTH-1];

  integer i;

`ifdef LLC_SRAM_INIT0
  initial begin
    for (i = 0; i < DEPTH; i = i + 1)
      mem[i] = '0;
  end
`endif

  always_ff @(posedge clk) begin
    if (ce) begin
      dout <= mem[addr];
      if (we) begin
        for (i = 0; i < STRB; i = i + 1) begin
          if (wstrb[i])
            mem[addr][8*i +: 8] <= din[8*i +: 8];
        end
      end
    end
  end

endmodule
