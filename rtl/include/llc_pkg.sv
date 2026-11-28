// -----------------------------------------------------------------------------
// llc_pkg.sv
// Last Level Cache — shared types, AXI5 Atomic encodings, helpers
// -----------------------------------------------------------------------------
`ifndef LLC_PKG_SV
`define LLC_PKG_SV

package llc_pkg;

  // ---------------------------------------------------------------------------
  // Default geometry (must match llc_top parameters)
  // ---------------------------------------------------------------------------
  localparam int unsigned AXI_ADDR_W     = 48;
  localparam int unsigned AXI_DATA_W     = 256;
  localparam int unsigned AXI_ID_W       = 8;
  localparam int unsigned AXI_USER_W     = 8;
  localparam int unsigned AXI_STRB_W     = AXI_DATA_W / 8;

`ifdef LLC_SYN_SMOKE
  // Small geometry for first DC trial. Do not use for product netlist.
  localparam int unsigned NUM_BANKS      = 1;
  localparam int unsigned BANK_BYTES     = 8 * 1024;
  localparam int unsigned LINE_BYTES     = 256;
  localparam int unsigned SECTOR_BYTES   = 128;
  localparam int unsigned NUM_WAYS       = 2;
  localparam int unsigned NUM_MSHR       = 2;
  localparam int unsigned NUM_WBUF       = 2;
  localparam int unsigned REQ_FIFO_DEPTH = 4;
  localparam int unsigned ROB_DEPTH      = 8;
`else
  localparam int unsigned NUM_BANKS      = 4;
  localparam int unsigned BANK_BYTES     = 512 * 1024;
  localparam int unsigned LINE_BYTES     = 256;
  localparam int unsigned SECTOR_BYTES   = 128;
  localparam int unsigned NUM_WAYS       = 16;
  localparam int unsigned NUM_MSHR       = 8;
  localparam int unsigned NUM_WBUF       = 4;
  localparam int unsigned REQ_FIFO_DEPTH = 8;
  localparam int unsigned ROB_DEPTH      = 32;
`endif

  localparam int unsigned BEATS_PER_SEC  = SECTOR_BYTES / (AXI_DATA_W / 8); // 4
  localparam int unsigned BEATS_PER_LINE = LINE_BYTES   / (AXI_DATA_W / 8); // 8
  localparam int unsigned SECTOR_BITS    = SECTOR_BYTES * 8;                // 1024
  localparam int unsigned LINE_BITS      = LINE_BYTES   * 8;                // 2048

  localparam int unsigned NUM_SETS       = BANK_BYTES / (LINE_BYTES * NUM_WAYS); // 128
  localparam int unsigned BANK_W         = (NUM_BANKS <= 1) ? 1 : $clog2(NUM_BANKS);
  localparam int unsigned WAY_W          = (NUM_WAYS  <= 1) ? 1 : $clog2(NUM_WAYS);
  localparam int unsigned SET_W          = (NUM_SETS  <= 1) ? 1 : $clog2(NUM_SETS);
  localparam int unsigned MSHR_W         = (NUM_MSHR  <= 1) ? 1 : $clog2(NUM_MSHR);
  localparam int unsigned WBUF_W         = (NUM_WBUF  <= 1) ? 1 : $clog2(NUM_WBUF);
  localparam int unsigned LINE_OFF_W     = 8;  // 256B
  localparam int unsigned SEC_OFF_W      = 7;  // 128B
  localparam int unsigned SEC_SEL_W      = 1;
  localparam int unsigned TAG_W          = AXI_ADDR_W - SET_W - BANK_W - LINE_OFF_W;

  localparam int unsigned AXI_SIZE_MAX   = $clog2(AXI_DATA_W / 8); // 5 for 32B

  // ---------------------------------------------------------------------------
  // AXI response
  // ---------------------------------------------------------------------------
  typedef enum logic [1:0] {
    AXI_OKAY   = 2'b00,
    AXI_EXOKAY = 2'b01,
    AXI_SLVERR = 2'b10,
    AXI_DECERR = 2'b11
  } axi_resp_e;

  typedef enum logic [1:0] {
    BURST_FIXED = 2'b00,
    BURST_INCR  = 2'b01,
    BURST_WRAP  = 2'b10
  } axi_burst_e;

  // ---------------------------------------------------------------------------
  // AXI5 AWATOP[5:0]  (ARM IHI0022)
  //   [5:4] type : 00 none, 01 store, 10 load, 11 swap/cmp
  //   [3]   endian (0 little)
  //   [2:0] opcode
  // ---------------------------------------------------------------------------
  typedef enum logic [1:0] {
    ATOP_NONE  = 2'b00,
    ATOP_STORE = 2'b01,
    ATOP_LOAD  = 2'b10,
    ATOP_SWAPC = 2'b11
  } atop_type_e;

  typedef enum logic [2:0] {
    ATOP_ADD  = 3'b000,
    ATOP_CLR  = 3'b001,
    ATOP_EOR  = 3'b010,
    ATOP_SET  = 3'b011,
    ATOP_SMAX = 3'b100,
    ATOP_SMIN = 3'b101,
    ATOP_UMAX = 3'b110,
    ATOP_UMIN = 3'b111
  } atop_op_e;

  localparam logic [5:0] ATOP_SWAP = 6'b110000;
  localparam logic [5:0] ATOP_CMP  = 6'b110001;

  // Custom FP32 atomics (this IP): AWUSER[3]=1
  // AWUSER[2:0]: 000 FADD, 001 FMIN, 010 FMAX
  typedef enum logic [1:0] {
    FP_ADD = 2'b00,
    FP_MIN = 2'b01,
    FP_MAX = 2'b10
  } fp_op_e;

  // Persistence / buffer modes
  typedef enum logic [1:0] {
    PERSIST_WB  = 2'b00, // write-back
    PERSIST_WT  = 2'b01, // write-through
    PERSIST_IMM = 2'b10  // write-through, BRESP after DDR complete
  } persist_e;

  typedef enum logic [1:0] {
    BUF_NORMAL   = 2'b00,
    BUF_BYPASS   = 2'b01,
    BUF_WRITEBUF = 2'b10
  } bufmode_e;

  // ---------------------------------------------------------------------------
  // Internal request / response
  // ---------------------------------------------------------------------------
  typedef struct packed {
    logic [AXI_ID_W-1:0]    id;
    logic [3:0]             seq;
    logic [AXI_ADDR_W-1:0]  addr;
    logic [AXI_DATA_W-1:0]  wdata;
    logic [AXI_STRB_W-1:0]  wstrb;
    logic [2:0]             size;
    logic                   write;
    logic                   last;
    logic                   first;
    logic                   atomic;
    logic [5:0]             atop;
    logic                   fp_en;
    logic [1:0]             fp_op;
    logic [3:0]             qos;
    logic                   lightest;
    logic                   need_b;     // generate BRESP after this beat
    logic                   need_r;     // generate R beat
    logic                   cmp_fail;   // filled by ALU for compare
  } llc_req_t;

  typedef struct packed {
    logic [AXI_ID_W-1:0]    id;
    logic [3:0]             seq;
    logic [AXI_DATA_W-1:0]  rdata;
    logic [1:0]             resp;
    logic                   write;
    logic                   last;
    logic                   need_b;
    logic                   need_r;
    logic                   atomic;
  } llc_resp_t;

  // DDR / backend command (one sector or a full line writeback)
  typedef struct packed {
    logic                   valid;
    logic                   is_fill;      // 1 = linefill, 0 = writeback
    logic                   lightest;
    logic                   single_beat;  // bypass / WT beat (not a 128B sector)
    logic [BANK_W-1:0]      bank;
    logic [MSHR_W-1:0]      mshr_idx;
    logic [AXI_ADDR_W-1:0]  addr;
    logic                   both_sec;     // WB both sectors (256B)
    logic [SECTOR_BITS-1:0] data0;
    logic [SECTOR_BITS-1:0] data1;
    logic [AXI_DATA_W-1:0]  beat_data;
    logic [AXI_STRB_W-1:0]  beat_strb;
    logic                   persist_wait;
    logic                   need_rsp;     // 1 = bank waits M_RSP; 0 = line WB / WT fire-and-forget
    logic [AXI_ID_W-1:0]    id;
    logic [3:0]             seq;
  } llc_mem_cmd_t;

  typedef struct packed {
    logic                   valid;
    logic                   is_fill;
    logic [BANK_W-1:0]      bank;
    logic [MSHR_W-1:0]      mshr_idx;
    logic [SECTOR_BITS-1:0] data;
    logic [1:0]             resp;
    logic                   persist_wait;
    logic [AXI_ID_W-1:0]    id;
    logic [3:0]             seq;
  } llc_mem_rsp_t;

  // ---------------------------------------------------------------------------
  // Address helpers (PIPT, line-interleaved banks)
  //   [6:0]   byte in sector
  //   [7]     sector select
  //   [8 +: BANK_W]           bank
  //   [8+BANK_W +: SET_W]     index
  //   [MSB : 8+BANK_W+SET_W]  tag
  // ---------------------------------------------------------------------------
  function automatic logic [BANK_W-1:0] addr_bank(input logic [AXI_ADDR_W-1:0] a);
    addr_bank = a[8 +: BANK_W];
  endfunction

  function automatic logic addr_sector(input logic [AXI_ADDR_W-1:0] a);
    addr_sector = a[7];
  endfunction

  function automatic logic [SET_W-1:0] addr_index(input logic [AXI_ADDR_W-1:0] a);
    addr_index = a[8+BANK_W +: SET_W];
  endfunction

  function automatic logic [TAG_W-1:0] addr_tag(input logic [AXI_ADDR_W-1:0] a);
    addr_tag = a[AXI_ADDR_W-1 : 8+BANK_W+SET_W];
  endfunction

  function automatic logic [2:0] addr_beat(input logic [AXI_ADDR_W-1:0] a);
    // beat within 256B line, 32B granularity
    addr_beat = a[7:5];
  endfunction

  function automatic logic [1:0] addr_sec_beat(input logic [AXI_ADDR_W-1:0] a);
    addr_sec_beat = a[6:5];
  endfunction

  function automatic logic [AXI_ADDR_W-1:0] sector_align(input logic [AXI_ADDR_W-1:0] a);
    sector_align = {a[AXI_ADDR_W-1:7], 7'b0};
  endfunction

  function automatic logic [AXI_ADDR_W-1:0] line_align(input logic [AXI_ADDR_W-1:0] a);
    line_align = {a[AXI_ADDR_W-1:8], 8'b0};
  endfunction

  // True if [addr, addr+bytes) touches two 128B sectors
  function automatic logic crosses_sector(
      input logic [AXI_ADDR_W-1:0] a,
      input logic [2:0]            size
  );
    logic [7:0] off;
    logic [7:0] span;
    off  = {1'b0, a[6:0]};
    span = 8'(1 << size);
    crosses_sector = (off + span) > 8'd128;
  endfunction

  // True if [addr, addr+bytes) touches two 256B lines
  function automatic logic crosses_line(
      input logic [AXI_ADDR_W-1:0] a,
      input logic [2:0]            size
  );
    logic [8:0] off;
    logic [8:0] span;
    off  = {1'b0, a[7:0]};
    span = 9'(1 << size);
    crosses_line = (off + span) > 9'd256;
  endfunction

  function automatic logic [AXI_ADDR_W-1:0] burst_incr(
      input logic [AXI_ADDR_W-1:0] a,
      input logic [2:0]            size
  );
    burst_incr = a + (AXI_ADDR_W'(1) << size);
  endfunction

  function automatic logic [AXI_ADDR_W-1:0] burst_wrap(
      input logic [AXI_ADDR_W-1:0] base,
      input logic [AXI_ADDR_W-1:0] a,
      input logic [2:0]            size,
      input logic [7:0]            len
  );
    logic [AXI_ADDR_W-1:0] nxt;
    logic [AXI_ADDR_W-1:0] wrap_mask;
    logic [AXI_ADDR_W-1:0] wrap_size;
    wrap_size = (AXI_ADDR_W'(len) + AXI_ADDR_W'(1)) << size;
    wrap_mask = wrap_size - AXI_ADDR_W'(1);
    nxt = burst_incr(a, size);
    burst_wrap = (base & ~wrap_mask) | (nxt & wrap_mask);
  endfunction

  function automatic logic atop_is_atomic(input logic [5:0] atop);
    atop_is_atomic = (atop[5:4] != ATOP_NONE);
  endfunction

  function automatic logic atop_returns_data(input logic [5:0] atop);
    atop_returns_data = (atop[5:4] == ATOP_LOAD) || (atop == ATOP_SWAP) || (atop == ATOP_CMP);
  endfunction

  function automatic integer clog2_fn(input integer v);
    integer i;
    begin
      clog2_fn = 0;
      for (i = v - 1; i > 0; i = i >> 1)
        clog2_fn = clog2_fn + 1;
    end
  endfunction

endpackage

`endif
