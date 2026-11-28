// -----------------------------------------------------------------------------
// llc_csr.sv
// APB3 programming interface for persistence, buffer mode, QoS and info.
// -----------------------------------------------------------------------------
module llc_csr (
    input  logic        pclk,
    input  logic        presetn,
    input  logic        psel,
    input  logic        penable,
    input  logic        pwrite,
    input  logic [11:0] paddr,
    input  logic [31:0] pwdata,
    output logic [31:0] prdata,
    output logic        pready,
    output logic        pslverr,

    output logic        llc_enable,
    output logic [1:0]  persist,
    output logic [1:0]  bufmode,
    output logic        lightest_on_qos0,

    input  logic        hit_pulse,
    input  logic        miss_pulse
);

  logic [31:0] ctrl;
  logic [31:0] hits, misses;

  assign llc_enable       = ctrl[0];
  assign persist          = ctrl[2:1];
  assign bufmode          = ctrl[4:3];
  assign lightest_on_qos0 = ctrl[5];

  assign pready  = 1'b1;
  assign pslverr = 1'b0;

  logic wr, rd;
  assign wr = psel && penable && pwrite;
  assign rd = psel && penable && !pwrite;

  always_ff @(posedge pclk or negedge presetn) begin
    if (!presetn) begin
      ctrl    <= 32'h1; // enable, persist=WB, buf=normal
      hits    <= '0;
      misses  <= '0;
      prdata  <= '0;
    end else begin
      if (hit_pulse)
        hits <= hits + 32'd1;
      if (miss_pulse)
        misses <= misses + 32'd1;
      if (wr) begin
        unique case (paddr[11:2])
          10'h000: ctrl   <= pwdata;
          10'h004: begin hits <= 32'd0; misses <= 32'd0; end
          default: ;
        endcase
      end
      if (rd) begin
        unique case (paddr[11:2])
          10'h000: prdata <= ctrl;
          10'h001: prdata <= {misses[15:0], hits[15:0]}; // STATUS snapshot
          10'h002: prdata <= {8'(llc_pkg::SEC_OFF_W), 8'(llc_pkg::LINE_OFF_W),
                              8'(llc_pkg::NUM_WAYS), 8'(llc_pkg::NUM_BANKS)};
          10'h004: prdata <= hits;
          10'h005: prdata <= misses;
          10'h006: prdata <= 32'(llc_pkg::BANK_BYTES);
          10'h007: prdata <= 32'(llc_pkg::LINE_BYTES);
          default: prdata <= 32'hDEAD_BEEF;
        endcase
      end
    end
  end

endmodule
