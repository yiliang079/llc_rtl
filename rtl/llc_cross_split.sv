// -----------------------------------------------------------------------------
// llc_cross_split.sv
// Splits a beat that crosses a 128B sector or 256B line into two cache ops,
// then merges read data. Crossing atomics return SLVERR.
// -----------------------------------------------------------------------------
module llc_cross_split (
    input  logic               clk,
    input  logic               rst_n,

    input  llc_pkg::llc_req_t  in_req,
    input  logic               in_v,
    output logic               in_r,

    output llc_pkg::llc_req_t  out_req,
    output logic               out_v,
    input  logic               out_r,

    input  llc_pkg::llc_resp_t in_resp,
    input  logic               in_resp_v,
    output logic               in_resp_r,

    output llc_pkg::llc_resp_t out_resp,
    output logic               out_resp_v,
    input  logic               out_resp_r
);

  import llc_pkg::*;

  typedef enum logic [2:0] {
    ST_PASS   = 3'd0,
    ST_ISSUE0 = 3'd1,
    ST_WAIT0  = 3'd2,
    ST_ISSUE1 = 3'd3,
    ST_WAIT1  = 3'd4,
    ST_MERGE  = 3'd5
  } st_e;

  st_e st;

  llc_req_t  req0, req1, hold;
  llc_resp_t r0, merged;
  logic [AXI_STRB_W-1:0] strb0, strb1;
  logic is_cross, slverr_at;

  logic [AXI_STRB_W-1:0] c_s0, c_s1;

  always_comb begin
    logic [AXI_ADDR_W-1:0] a;
    logic [8:0] span;
    int unsigned i;
    c_s0 = '0;
    c_s1 = '0;
    span = 9'(1 << in_req.size);
    // 按访问字节切扇区；跨 0x80 时后半段落在下一个 32B beat（lane = a[4:0]）
    for (i = 0; i < span; i++) begin
      a = in_req.addr + AXI_ADDR_W'(i);
      if (a[7] == in_req.addr[7])
        c_s0[a[4:0]] = 1'b1;
      else
        c_s1[a[4:0]] = 1'b1;
    end
  end

  assign is_cross  = in_v && (crosses_sector(in_req.addr, in_req.size) ||
                              crosses_line(in_req.addr, in_req.size));
  assign slverr_at = is_cross && in_req.atomic;

  logic match0, match1, fwd;

  always_comb begin
    match0 = (st == ST_WAIT0) && in_resp_v &&
             (in_resp.id == req0.id) && (in_resp.seq == req0.seq);
    match1 = (st == ST_WAIT1) && in_resp_v &&
             (in_resp.id == req1.id) && (in_resp.seq == req1.seq);
    fwd    = in_resp_v && !match0 && !match1 && (st != ST_MERGE);

    in_r       = 1'b0;
    out_v      = 1'b0;
    out_req    = '0;
    in_resp_r  = match0 || match1 || (fwd && out_resp_r);
    out_resp_v = (st == ST_MERGE) ? 1'b1 : fwd;
    out_resp   = (st == ST_MERGE) ? merged : in_resp;

    unique case (st)
      ST_PASS: begin
        if (in_v && !is_cross) begin
          out_req = in_req;
          out_v   = 1'b1;
          in_r    = out_r;
        end else if (in_v && (is_cross || slverr_at)) begin
          in_r = 1'b1;
        end
      end
      ST_ISSUE0: begin
        out_req = req0;
        out_v   = 1'b1;
      end
      ST_ISSUE1: begin
        out_req = req1;
        out_v   = 1'b1;
      end
      default: ;
    endcase
  end

  integer i;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      st     <= ST_PASS;
      req0   <= '0;
      req1   <= '0;
      hold   <= '0;
      r0     <= '0;
      merged <= '0;
      strb0  <= '0;
      strb1  <= '0;
    end else begin
      unique case (st)
        ST_PASS: begin
          if (in_v && slverr_at) begin
            merged        <= '0;
            merged.id     <= in_req.id;
            merged.seq    <= in_req.seq;
            merged.resp   <= AXI_SLVERR;
            merged.write  <= in_req.write;
            merged.last   <= in_req.last;
            merged.need_b <= in_req.need_b;
            merged.need_r <= in_req.need_r;
            st <= ST_MERGE;
          end else if (in_v && is_cross && !in_req.atomic) begin
            hold        <= in_req;
            strb0       <= c_s0;
            strb1       <= c_s1;
            req0        <= in_req;
            req0.wstrb  <= c_s0;
            req0.last   <= 1'b0;
            req0.need_b <= 1'b0;
            req1        <= in_req;
            req1.addr   <= in_req.addr + AXI_ADDR_W'(SECTOR_BYTES) -
                           AXI_ADDR_W'(in_req.addr[6:0]);
            req1.wstrb  <= c_s1;
            req1.first  <= 1'b0;
            st <= ST_ISSUE0;
          end
        end
        ST_ISSUE0: if (out_v && out_r) st <= ST_WAIT0;
        ST_WAIT0: if (match0) begin
          r0 <= in_resp;
          st <= ST_ISSUE1;
        end
        ST_ISSUE1: if (out_v && out_r) st <= ST_WAIT1;
        ST_WAIT1: if (match1) begin
          merged          <= in_resp;
          merged.id       <= hold.id;
          merged.seq      <= hold.seq;
          merged.last     <= hold.last;
          merged.need_b   <= hold.need_b;
          merged.need_r   <= hold.need_r;
          merged.write    <= hold.write;
          merged.resp     <= (r0.resp == AXI_OKAY && in_resp.resp == AXI_OKAY)
                             ? AXI_OKAY : AXI_SLVERR;
          for (i = 0; i < AXI_STRB_W; i++) begin
            if (strb0[i])
              merged.rdata[8*i +: 8] <= r0.rdata[8*i +: 8];
            if (strb1[i])
              merged.rdata[8*i +: 8] <= in_resp.rdata[8*i +: 8];
          end
          st <= ST_MERGE;
        end
        ST_MERGE: if (out_resp_r) st <= ST_PASS;
        default: st <= ST_PASS;
      endcase
    end
  end

endmodule
