// -----------------------------------------------------------------------------
// llc_atomic_alu.sv
// AXI5 integer atomics + FP32 atomics on an AXI beat.
// Operates on the aligned 32/64-bit field selected by addr/size.
// AtomicCompare: WDATA = {cmp, swap} packed in the operand field:
//   SIZE=2 (32b): unused (use 64b compare); SIZE=3 (64b): [31:0]=cmp,[63:32]=swap
//   For 32-bit compare we pack in 64-bit container at the 8-byte aligned slot:
//     [31:0] compare value, [63:32] swap value  (AXI5 AtomicCompare)
// -----------------------------------------------------------------------------
module llc_atomic_alu (
    input  logic [llc_pkg::AXI_DATA_W-1:0] mem_data,
    input  logic [llc_pkg::AXI_DATA_W-1:0] op_data,
    input  logic [llc_pkg::AXI_ADDR_W-1:0] addr,
    input  logic [2:0]                     size,
    input  logic [5:0]                     atop,
    input  logic                           fp_en,
    input  logic [1:0]                     fp_op,
    output logic [llc_pkg::AXI_DATA_W-1:0] new_data,
    output logic [llc_pkg::AXI_DATA_W-1:0] old_data,
    output logic                           cmp_pass
);

  import llc_pkg::*;

  localparam int unsigned DW = AXI_DATA_W;

  logic [5:0]  byte_off;
  logic [2:0]  word_off;     // 32-bit lane
  logic [1:0]  dword_off;    // 64-bit lane
  logic [31:0] m32, o32, r32, fp_y;
  logic [63:0] m64, o64, r64;
  logic signed [31:0] sm32, so32;
  logic signed [63:0] sm64, so64;

  assign byte_off  = addr[5:0];          // within 64B max beat; we use 32B
  assign word_off  = addr[4:2];          // 8 x 32b in 256b
  assign dword_off = addr[4:3];          // 4 x 64b in 256b

  assign m32 = mem_data[32*word_off +: 32];
  assign o32 = op_data [32*word_off +: 32];
  assign m64 = mem_data[64*dword_off +: 64];
  assign o64 = op_data [64*dword_off +: 64];
  assign sm32 = signed'(m32);
  assign so32 = signed'(o32);
  assign sm64 = signed'(m64);
  assign so64 = signed'(o64);

  llc_fp32_alu u_fp (
      .a  (m32),
      .b  (o32),
      .op (fp_op),
      .y  (fp_y)
  );

  logic [1:0] t;
  logic [2:0] opc;
  logic       is_swap, is_cmp;

  assign t       = atop[5:4];
  assign opc     = atop[2:0];
  assign is_swap = (atop == ATOP_SWAP);
  assign is_cmp  = (atop == ATOP_CMP);

  always_comb begin
    r32 = m32;
    r64 = m64;
    unique case (opc)
      ATOP_ADD:  begin r32 = m32 + o32; r64 = m64 + o64; end
      ATOP_CLR:  begin r32 = m32 & ~o32; r64 = m64 & ~o64; end
      ATOP_EOR:  begin r32 = m32 ^ o32; r64 = m64 ^ o64; end
      ATOP_SET:  begin r32 = m32 | o32; r64 = m64 | o64; end
      ATOP_SMAX: begin r32 = (sm32 > so32) ? m32 : o32;
                       r64 = (sm64 > so64) ? m64 : o64; end
      ATOP_SMIN: begin r32 = (sm32 < so32) ? m32 : o32;
                       r64 = (sm64 < so64) ? m64 : o64; end
      ATOP_UMAX: begin r32 = (m32 > o32) ? m32 : o32;
                       r64 = (m64 > o64) ? m64 : o64; end
      ATOP_UMIN: begin r32 = (m32 < o32) ? m32 : o32;
                       r64 = (m64 < o64) ? m64 : o64; end
      default:   begin r32 = m32; r64 = m64; end
    endcase
  end

  // AtomicCompare: op_data 64-bit slot = {swap[63:32], cmp[31:0]} for 32-bit
  //                for 64-bit AXI5 uses two data beats; we support 32-bit CMP
  logic [31:0] cmp32, swp32;
  assign cmp32 = o64[31:0];
  assign swp32 = o64[63:32];

  always_comb begin
    cmp_pass = 1'b0;
    if (is_cmp) begin
      if (size <= 3'd2)
        cmp_pass = (m32 == cmp32);
      else
        cmp_pass = (m64 == o64); // 64b: first beat compare only (see docs)
    end
  end

  always_comb begin
    new_data = mem_data;
    old_data = mem_data;
    if (fp_en) begin
      new_data[32*word_off +: 32] = fp_y;
    end else if (is_swap) begin
      if (size <= 3'd2)
        new_data[32*word_off +: 32] = o32;
      else
        new_data[64*dword_off +: 64] = o64;
    end else if (is_cmp) begin
      if (size <= 3'd2) begin
        if (m32 == cmp32)
          new_data[32*word_off +: 32] = swp32;
      end else begin
        if (m64 == o64)
          new_data[64*dword_off +: 64] = o64; // incomplete 64b CAS; 32b is the supported path
      end
    end else if (t == ATOP_STORE || t == ATOP_LOAD) begin
      if (size <= 3'd2)
        new_data[32*word_off +: 32] = r32;
      else
        new_data[64*dword_off +: 64] = r64;
    end
  end

endmodule
