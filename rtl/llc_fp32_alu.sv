// -----------------------------------------------------------------------------
// llc_fp32_alu.sv
// IEEE-754 single-precision atomic ALU: FADD, FMIN, FMAX
// Round-to-nearest-even for FADD. minNum/maxNum for min/max.
// -----------------------------------------------------------------------------
module llc_fp32_alu (
    input  logic [31:0] a,          // memory operand (old)
    input  logic [31:0] b,          // AXI store operand (new)
    input  logic [1:0]  op,         // 00 add, 01 min, 10 max
    output logic [31:0] y
);

  import llc_pkg::*;

  localparam logic [31:0] CANON_NAN = 32'h7FC0_0000;

  logic        as, bs;
  logic [7:0]  ae, be;
  logic [22:0] am, bm;
  logic        a_nan, b_nan, a_inf, b_inf, a_zero, b_zero;

  assign as = a[31];
  assign bs = b[31];
  assign ae = a[30:23];
  assign be = b[30:23];
  assign am = a[22:0];
  assign bm = b[22:0];

  assign a_nan  = (ae == 8'hFF) && (am != 23'd0);
  assign b_nan  = (be == 8'hFF) && (bm != 23'd0);
  assign a_inf  = (ae == 8'hFF) && (am == 23'd0);
  assign b_inf  = (be == 8'hFF) && (bm == 23'd0);
  assign a_zero = (ae == 8'h00) && (am == 23'd0);
  assign b_zero = (be == 8'h00) && (bm == 23'd0);

  logic        mag_a_lt;
  logic        a_lt_b;
  logic [31:0] ymin, ymax;

  assign mag_a_lt = {ae, am} < {be, bm};

  always_comb begin
    if (as != bs)
      a_lt_b = as;
    else if (as == 1'b0)
      a_lt_b = mag_a_lt;
    else
      a_lt_b = !mag_a_lt && ({ae, am} != {be, bm});
  end

  always_comb begin
    if (a_nan && b_nan)
      ymin = CANON_NAN;
    else if (a_nan)
      ymin = b;
    else if (b_nan)
      ymin = a;
    else if (a_zero && b_zero)
      ymin = {as | bs, 31'b0};
    else
      ymin = a_lt_b ? a : b;
  end

  always_comb begin
    if (a_nan && b_nan)
      ymax = CANON_NAN;
    else if (a_nan)
      ymax = b;
    else if (b_nan)
      ymax = a;
    else if (a_zero && b_zero)
      ymax = {as & bs, 31'b0};
    else
      ymax = a_lt_b ? b : a;
  end

  // ---- FADD ----
  logic [24:0] ma, mb;
  logic        swap, sub, rs;
  logic [7:0]  re, ediff;
  logic [27:0] xa, xb, xsum, xsrc;
  logic [27:0] xb_shift;
  logic [27:0] lost_mask;
  logic [31:0] yadd;
  logic [8:0]  exp_n;
  logic [27:0] mant_n;
  logic [24:0] m24;
  logic        guard, roundb, sticky, inc;
  logic [27:0] nlz_in;
  logic [4:0]  nlz;

  assign ma   = (ae == 8'h00) ? {2'b00, am} : {2'b01, am};
  assign mb   = (be == 8'h00) ? {2'b00, bm} : {2'b01, bm};
  assign swap = {ae, am} < {be, bm};
  assign rs   = swap ? bs : as;
  assign re   = swap ? be : ae;
  assign ediff = swap ? (be - ae) : (ae - be);
  assign xa   = {(swap ? mb : ma), 3'b000};
  assign xsrc = {(swap ? ma : mb), 3'b000};
  assign sub  = as ^ bs;

  always_comb begin
    if (ediff >= 8'd27) begin
      xb_shift = {27'b0, |xsrc};
    end else begin
      lost_mask = (ediff == 8'd0) ? 28'd0 : ((28'(1) << ediff) - 28'(1));
      xb_shift    = xsrc >> ediff;
      xb_shift[0] = xb_shift[0] | |(xsrc & lost_mask);
    end
  end

  assign xsum = sub ? (xa - xb_shift) : (xa + xb_shift);

  // count leading zeros of xsum[26:0] (hidden at bit 26 after possible carry at 27)
  always_comb begin
    nlz_in = xsum;
    nlz    = 5'd0;
    if (nlz_in[27])
      nlz = 5'd0;          // will right-shift 1, handled separately
    else if (nlz_in[26]) nlz = 5'd0;
    else if (nlz_in[25]) nlz = 5'd1;
    else if (nlz_in[24]) nlz = 5'd2;
    else if (nlz_in[23]) nlz = 5'd3;
    else if (nlz_in[22]) nlz = 5'd4;
    else if (nlz_in[21]) nlz = 5'd5;
    else if (nlz_in[20]) nlz = 5'd6;
    else if (nlz_in[19]) nlz = 5'd7;
    else if (nlz_in[18]) nlz = 5'd8;
    else if (nlz_in[17]) nlz = 5'd9;
    else if (nlz_in[16]) nlz = 5'd10;
    else if (nlz_in[15]) nlz = 5'd11;
    else if (nlz_in[14]) nlz = 5'd12;
    else if (nlz_in[13]) nlz = 5'd13;
    else if (nlz_in[12]) nlz = 5'd14;
    else if (nlz_in[11]) nlz = 5'd15;
    else if (nlz_in[10]) nlz = 5'd16;
    else if (nlz_in[9])  nlz = 5'd17;
    else if (nlz_in[8])  nlz = 5'd18;
    else if (nlz_in[7])  nlz = 5'd19;
    else if (nlz_in[6])  nlz = 5'd20;
    else if (nlz_in[5])  nlz = 5'd21;
    else if (nlz_in[4])  nlz = 5'd22;
    else if (nlz_in[3])  nlz = 5'd23;
    else if (nlz_in[2])  nlz = 5'd24;
    else if (nlz_in[1])  nlz = 5'd25;
    else if (nlz_in[0])  nlz = 5'd26;
    else                 nlz = 5'd27;
  end

  always_comb begin
    yadd   = 32'b0;
    exp_n  = {1'b0, re};
    mant_n = xsum;
    m24    = 25'b0;
    guard  = 1'b0;
    roundb = 1'b0;
    sticky = 1'b0;
    inc    = 1'b0;

    if (a_nan || b_nan) begin
      yadd = CANON_NAN;
    end else if (a_inf && b_inf) begin
      yadd = (as != bs) ? CANON_NAN : a;
    end else if (a_inf) begin
      yadd = a;
    end else if (b_inf) begin
      yadd = b;
    end else if (a_zero && b_zero) begin
      yadd = {as & bs, 31'b0};
    end else if (a_zero) begin
      yadd = b;
    end else if (b_zero) begin
      yadd = a;
    end else if (xsum == 28'd0) begin
      yadd = 32'b0;
    end else begin
      if (xsum[27]) begin
        mant_n    = {1'b0, xsum[27:1]};
        mant_n[0] = mant_n[0] | xsum[0];
        exp_n     = exp_n + 9'd1;
      end else if (nlz != 5'd0) begin
        if (9'(nlz) >= exp_n) begin
          mant_n = xsum << exp_n[4:0];
          exp_n  = 9'd0;
        end else begin
          mant_n = xsum << nlz;
          exp_n  = exp_n - 9'(nlz);
        end
      end

      m24    = {1'b0, mant_n[26:3]};
      guard  = mant_n[2];
      roundb = mant_n[1];
      sticky = mant_n[0];
      inc    = guard & (roundb | sticky | m24[0]);
      if (inc)
        m24 = m24 + 25'd1;
      if (m24[24]) begin
        m24   = m24 >> 1;
        exp_n = exp_n + 9'd1;
      end
      if (exp_n >= 9'd255)
        yadd = {rs, 8'hFF, 23'b0};
      else if (exp_n == 9'd0)
        yadd = {rs, 8'h00, m24[22:0]};
      else
        yadd = {rs, exp_n[7:0], m24[22:0]};
    end
  end

  always_comb begin
    unique case (op)
      FP_ADD:  y = yadd;
      FP_MIN:  y = ymin;
      FP_MAX:  y = ymax;
      default: y = a;
    endcase
  end

endmodule
