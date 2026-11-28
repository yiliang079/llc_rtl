// -----------------------------------------------------------------------------
// llc_rr_arb.sv
// Rotating-priority arbiter.
// -----------------------------------------------------------------------------
module llc_rr_arb #(
    parameter int unsigned N = 4
) (
    input  logic                 clk,
    input  logic                 rst_n,
    input  logic [N-1:0]         req,
    output logic [N-1:0]         gnt,
    output logic                 gnt_v,
    // N=1 时 $clog2(1)=0，写成 [$clog2(N)-1:0] 会变成 [-1:0]（2 bit），
    // 而 llc_pkg::BANK_W 在 NUM_BANKS=1 时是 1 bit，link 会报 LINK-3。
    output logic [((N <= 1) ? 1 : $clog2(N))-1:0] gnt_id
);

  localparam int unsigned W = (N <= 1) ? 1 : $clog2(N);

  logic [W-1:0] ptr;
  logic [N-1:0] req_rot, gnt_rot;

  always_comb begin
    req_rot = (req >> ptr) | (req << (N - ptr));
    gnt_rot = '0;
    gnt     = '0;
    gnt_v   = |req;
    gnt_id  = '0;
    for (int i = 0; i < N; i++) begin
      if (req_rot[i] && (gnt_rot == '0))
        gnt_rot[i] = 1'b1;
    end
    gnt = (gnt_rot << ptr) | (gnt_rot >> (N - ptr));
    for (int i = 0; i < N; i++)
      if (gnt[i])
        gnt_id = W'(i);
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)
      ptr <= '0;
    else if (gnt_v)
      ptr <= (gnt_id == W'(N-1)) ? '0 : (gnt_id + 1'b1);
  end

endmodule
