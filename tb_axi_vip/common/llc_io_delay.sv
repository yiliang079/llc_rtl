// -----------------------------------------------------------------------------
// llc_io_delay.sv
// 按 bit 的单向延迟。DELAYS[i] 来自 SDF 抽取（见 llc_io_bit_delay.svh）。
// 默认 1ps：timescale 1ns/1ps 的一个精度，用来越过 VIP 沿。
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

module llc_io_delay #(
    parameter int      W = 1,
    parameter realtime DELAYS [0:W-1] = '{default: 0.001}
) (
    input  wire [W-1:0] d,
    output wire [W-1:0] z
);
  genvar i;
  generate
    for (i = 0; i < W; i++) begin : g
      assign #(DELAYS[i]) z[i] = d[i];
    end
  endgenerate
endmodule
