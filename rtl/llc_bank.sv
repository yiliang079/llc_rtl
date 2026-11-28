// -----------------------------------------------------------------------------
// llc_bank.sv
// One 512KB PIPT sectored LLC bank.
// -----------------------------------------------------------------------------
module llc_bank (
    input  logic                       clk,
    input  logic                       rst_n,
    input  logic [llc_pkg::BANK_W-1:0] bank_id,

    input  llc_pkg::llc_req_t          req_i,
    input  logic                       req_v,
    output logic                       req_r,

    output llc_pkg::llc_resp_t         resp_o,
    output logic                       resp_v,
    input  logic                       resp_r,

    output llc_pkg::llc_mem_cmd_t      mem_cmd_o,
    output logic                       mem_cmd_v,
    input  logic                       mem_cmd_r,

    input  llc_pkg::llc_mem_rsp_t      mem_rsp_i,
    input  logic                       mem_rsp_v,
    output logic                       mem_rsp_r,

    input  logic [1:0]                 persist,
    input  logic [1:0]                 bufmode,
    input  logic                       llc_enable
);

  import llc_pkg::*;

  typedef struct packed {
    logic             valid;
    llc_req_t         req;
    logic [WAY_W-1:0] way;
    logic [SET_W-1:0] index;
    logic [TAG_W-1:0] tag;
    logic             sector;
    logic             bypass;
    logic             persist_imm;
    logic             wt_only;
    logic [1:0]       line_valid;
    logic [1:0]       line_dirty;
  } mshr_t;

  typedef enum logic [3:0] {
    S_IDLE,
    S_TAG,
    S_DECIDE,
    S_RD,
    S_RD_WAIT,
    S_WR,
    S_ALU,
    S_EVICT,
    S_EVICT_WAIT,
    S_WB_ISSUE,
    S_TAG_ALLOC,
    S_FILL_ISSUE,
    S_INSTALL,
    S_RESP,
    S_MEM_WAIT
  } state_e;

  state_e state;

  mshr_t mshr [0:NUM_MSHR-1];

  llc_req_t cur;
  logic [WAY_W-1:0] use_way, hit_way, inv_way, vic_way;
  logic             hit_line, hit_sec, have_inv, do_bypass, wr_validate;
  logic [SET_W-1:0] cur_index;
  logic [TAG_W-1:0] cur_tag, vic_tag;
  logic             cur_sec;
  logic [1:0]       vic_valid, vic_dirty, line_v, line_d;
  logic [2:0]       ev_beat, ev_last;
  logic [SECTOR_BITS-1:0] ev_s0, ev_s1;
  logic             ev_both;

  logic [MSHR_W-1:0] mshr_free_idx, inst_idx;
  logic              mshr_free_v, mshr_full, mshr_conflict;
  logic [1:0]        inst_cnt;
  logic [SECTOR_BITS-1:0] inst_sec;
  logic              inst_bypass, inst_wt;
  logic [WAY_W-1:0]  inst_way;
  logic [SET_W-1:0]  inst_index;
  logic              inst_sector;
  llc_req_t          inst_req;

  logic              pend_resp;
  logic              post_wt;
  llc_resp_t         resp_q;
  logic [AXI_DATA_W-1:0] beat_old, alu_new, alu_old, fill_beat, wr_beat;
  logic              alu_cmp;

  logic [NUM_WAYS-1:0][TAG_W-1:0] t_tag;
  logic [NUM_WAYS-1:0]            t_occ;
  logic [NUM_WAYS-1:0][1:0]       t_valid, t_dirty;

  logic tag_rd, tag_wr;
  logic [TAG_W-1:0] tag_wtag;
  logic             tag_wocc;
  logic [1:0]       tag_wvalid, tag_wdirty;
  logic [WAY_W-1:0] tag_wway;
  logic [SET_W-1:0] tag_windex;

  logic da_ce, da_we;
  logic [WAY_W-1:0] da_way;
  logic [SET_W-1:0] da_index;
  logic [2:0]       da_beat;
  logic [AXI_DATA_W-1:0] da_din, da_dout;
  logic [AXI_STRB_W-1:0] da_strb;

  logic plru_upd;
  logic [WAY_W-1:0] plru_way, plru_upd_way;

  assign cur_index = addr_index(cur.addr);
  assign cur_tag   = addr_tag(cur.addr);
  assign cur_sec   = addr_sector(cur.addr);
  assign do_bypass = (!llc_enable) || (bufmode == BUF_BYPASS);
  assign wr_validate = (bufmode == BUF_WRITEBUF) && cur.write && !cur.atomic;

  llc_tag_array u_tag (
      .clk      (clk),
      .rst_n    (rst_n),
      .rd_en    (tag_rd),
      .rd_index (cur_index),
      .rd_tag   (t_tag),
      .rd_occ   (t_occ),
      .rd_valid (t_valid),
      .rd_dirty (t_dirty),
      .wr_en    (tag_wr),
      .wr_index (tag_windex),
      .wr_way   (tag_wway),
      .wr_tag   (tag_wtag),
      .wr_occ   (tag_wocc),
      .wr_valid (tag_wvalid),
      .wr_dirty (tag_wdirty)
  );

  llc_data_array u_data (
      .clk   (clk),
      .rst_n (rst_n),
      .ce    (da_ce),
      .we    (da_we),
      .way   (da_way),
      .index (da_index),
      .beat  (da_beat),
      .din   (da_din),
      .wstrb (da_strb),
      .dout  (da_dout)
  );

  llc_plru #(.NUM_WAYS(NUM_WAYS), .NUM_SETS(NUM_SETS)) u_plru (
      .clk     (clk),
      .rst_n   (rst_n),
      .upd_v   (plru_upd),
      .upd_set (cur_index),
      .upd_way (plru_upd_way),
      .vic_v   (1'b1),
      .vic_set (cur_index),
      .vic_way (plru_way)
  );

  llc_atomic_alu u_alu (
      .mem_data (beat_old),
      .op_data  (cur.wdata),
      .addr     (cur.addr),
      .size     (cur.size),
      .atop     (cur.atop),
      .fp_en    (cur.fp_en),
      .fp_op    (cur.fp_op),
      .new_data (alu_new),
      .old_data (alu_old),
      .cmp_pass (alu_cmp)
  );

  always_comb begin
    mshr_full     = 1'b1;
    mshr_free_v   = 1'b0;
    mshr_free_idx = '0;
    mshr_conflict = 1'b0;
    for (int i = NUM_MSHR-1; i >= 0; i--) begin
      if (!mshr[i].valid) begin
        mshr_full     = 1'b0;
        mshr_free_v   = 1'b1;
        mshr_free_idx = MSHR_W'(i);
      end
      if (req_v && mshr[i].valid &&
          mshr[i].index == addr_index(req_i.addr) &&
          mshr[i].tag   == addr_tag(req_i.addr))
        mshr_conflict = 1'b1;
    end
  end

  always_comb begin
    hit_line = 1'b0;
    hit_sec  = 1'b0;
    hit_way  = '0;
    have_inv = 1'b0;
    inv_way  = '0;
    for (int i = 0; i < NUM_WAYS; i++) begin
      if (!t_occ[i]) begin
        have_inv = 1'b1;
        inv_way  = WAY_W'(i);
      end
      if (t_occ[i] && t_tag[i] == cur_tag) begin
        hit_line = 1'b1;
        hit_way  = WAY_W'(i);
        hit_sec  = t_valid[i][cur_sec];
      end
    end
    vic_way = have_inv ? inv_way : plru_way;
  end

  // Merge fill beat with store
  logic [1:0] req_sec_beat;
  assign req_sec_beat = addr_sec_beat(inst_req.addr);
  assign fill_beat    = inst_sec[256*inst_cnt +: 256];

  always_comb begin
    wr_beat = fill_beat;
    if (!inst_bypass && !inst_wt && inst_cnt == req_sec_beat) begin
      if (inst_req.atomic)
        wr_beat = alu_new;
      else if (inst_req.write) begin
        for (int b = 0; b < AXI_STRB_W; b++)
          if (inst_req.wstrb[b])
            wr_beat[8*b +: 8] = inst_req.wdata[8*b +: 8];
      end
    end
  end

  logic [AXI_ADDR_W-1:0] vic_line_addr;
  always_comb begin
    vic_line_addr = '0;
    vic_line_addr[7:0] = 8'b0;
    vic_line_addr[8 +: BANK_W] = bank_id;
    vic_line_addr[8+BANK_W +: SET_W] = cur_index;
    vic_line_addr[AXI_ADDR_W-1 : 8+BANK_W+SET_W] = vic_tag;
  end

  // ---------------- combinational control ----------------
  always_comb begin
    req_r        = 1'b0;
    mem_rsp_r    = 1'b0;
    mem_cmd_v    = 1'b0;
    mem_cmd_o    = '0;
    tag_rd       = 1'b0;
    tag_wr       = 1'b0;
    tag_windex   = cur_index;
    tag_wway     = use_way;
    tag_wtag     = cur_tag;
    tag_wocc     = 1'b1;
    tag_wvalid   = 2'b00;
    tag_wdirty   = 2'b00;
    da_ce        = 1'b0;
    da_we        = 1'b0;
    da_way       = use_way;
    da_index     = cur_index;
    da_beat      = addr_beat(cur.addr);
    da_din       = cur.wdata;
    da_strb      = cur.wstrb;
    plru_upd     = 1'b0;
    plru_upd_way = use_way;
    resp_v       = pend_resp;
    resp_o       = resp_q;

    // During install, ALU should see fill beat as mem operand
    // beat_old is registered; mux for ALU when installing
    if (state == S_INSTALL && inst_req.atomic && inst_cnt == req_sec_beat)
      ; // alu uses beat_old which we load with fill_beat in FF

    unique case (state)
      S_IDLE: begin
        if (mem_rsp_v)
          mem_rsp_r = 1'b1;
        else if (req_v && !pend_resp && !mshr_conflict && !mshr_full)
          req_r = 1'b1;
      end
      S_TAG: tag_rd = 1'b1;
      S_RD, S_EVICT: begin
        da_ce = 1'b1;
        da_we = 1'b0;
        if (state == S_EVICT)
          da_beat = ev_beat;
      end
      S_WR: begin
        da_ce        = 1'b1;
        da_we        = 1'b1;
        da_din       = cur.wdata;
        da_strb      = cur.wstrb;
        tag_wr       = 1'b1;
        tag_wvalid   = line_v | (2'b01 << cur_sec);
        tag_wdirty   = line_d | (2'b01 << cur_sec);
        tag_wocc     = 1'b1;
        tag_wtag     = cur_tag;
        plru_upd     = 1'b1;
      end
      S_ALU: begin
        da_ce        = 1'b1;
        da_we        = 1'b1;
        da_din       = alu_new;
        da_strb      = {AXI_STRB_W{1'b1}};
        tag_wr       = 1'b1;
        tag_wvalid   = line_v;
        tag_wdirty   = line_d | (2'b01 << cur_sec);
        tag_wocc     = 1'b1;
        tag_wtag     = cur_tag;
        plru_upd     = 1'b1;
      end
      S_WB_ISSUE: begin
        mem_cmd_v            = 1'b1;
        mem_cmd_o.valid      = 1'b1;
        mem_cmd_o.is_fill    = 1'b0;
        mem_cmd_o.need_rsp   = 1'b0;
        mem_cmd_o.lightest   = 1'b0;
        mem_cmd_o.single_beat= 1'b0;
        mem_cmd_o.bank       = bank_id;
        mem_cmd_o.mshr_idx   = mshr_free_idx;
        mem_cmd_o.addr       = vic_line_addr;
        mem_cmd_o.both_sec   = ev_both;
        mem_cmd_o.data0      = ev_s0;
        mem_cmd_o.data1      = ev_s1;
      end
      S_TAG_ALLOC: begin
        tag_wr     = 1'b1;
        tag_wocc   = 1'b1;
        tag_wtag   = cur_tag;
        tag_wvalid = 2'b00;
        tag_wdirty = 2'b00;
      end
      S_FILL_ISSUE: begin
        mem_cmd_v              = 1'b1;
        mem_cmd_o.valid        = 1'b1;
        mem_cmd_o.bank         = bank_id;
        mem_cmd_o.mshr_idx     = mshr_free_idx;
        mem_cmd_o.lightest     = cur.lightest;
        mem_cmd_o.id           = cur.id;
        mem_cmd_o.seq          = cur.seq;
        mem_cmd_o.persist_wait = (persist == PERSIST_IMM) && cur.write;
        if (post_wt) begin
          mem_cmd_o.is_fill     = 1'b0;
          mem_cmd_o.single_beat = 1'b1;
          mem_cmd_o.need_rsp    = (persist == PERSIST_IMM) && (cur.write || cur.atomic);
          mem_cmd_o.addr        = cur.addr;
          mem_cmd_o.beat_data   = cur.atomic ? alu_new : cur.wdata;
          mem_cmd_o.beat_strb   = cur.atomic ? {AXI_STRB_W{1'b1}} : cur.wstrb;
        end else if (do_bypass) begin
          mem_cmd_o.is_fill     = ~cur.write;
          mem_cmd_o.single_beat = 1'b1;
          mem_cmd_o.need_rsp    = 1'b1;
          mem_cmd_o.addr        = cur.addr;
          mem_cmd_o.beat_data   = cur.wdata;
          mem_cmd_o.beat_strb   = cur.wstrb;
        end else if (hit_sec && (persist != PERSIST_WB)) begin
          mem_cmd_o.is_fill     = 1'b0;
          mem_cmd_o.single_beat = 1'b1;
          mem_cmd_o.need_rsp    = (persist == PERSIST_IMM) && (cur.write || cur.atomic);
          mem_cmd_o.addr        = cur.addr;
          mem_cmd_o.beat_data   = cur.atomic ? alu_new : cur.wdata;
          mem_cmd_o.beat_strb   = cur.atomic ? {AXI_STRB_W{1'b1}} : cur.wstrb;
        end else if (wr_validate) begin
          mem_cmd_o.is_fill     = 1'b0;
          mem_cmd_o.single_beat = 1'b1;
          mem_cmd_o.need_rsp    = 1'b1;
          mem_cmd_o.addr        = cur.addr;
          mem_cmd_o.beat_data   = cur.wdata;
          mem_cmd_o.beat_strb   = cur.wstrb;
        end else begin
          mem_cmd_o.is_fill     = 1'b1;
          mem_cmd_o.single_beat = 1'b0;
          mem_cmd_o.need_rsp    = 1'b1;
          mem_cmd_o.addr        = sector_align(cur.addr);
        end
      end
      S_INSTALL: begin
        if (!inst_bypass && !inst_wt) begin
          da_ce    = 1'b1;
          da_we    = 1'b1;
          da_way   = inst_way;
          da_index = inst_index;
          da_beat  = {inst_sector, inst_cnt};
          da_din   = wr_beat;
          da_strb  = {AXI_STRB_W{1'b1}};
          if (inst_cnt == 2'd3) begin
            tag_wr      = 1'b1;
            tag_windex  = inst_index;
            tag_wway    = inst_way;
            tag_wtag    = addr_tag(inst_req.addr);
            tag_wocc    = 1'b1;
            tag_wvalid  = inst_req.write || inst_req.atomic
                          ? (mshr[inst_idx].line_valid | (2'b01 << inst_sector))
                          : (mshr[inst_idx].line_valid | (2'b01 << inst_sector));
            tag_wdirty  = inst_req.write || inst_req.atomic
                          ? (mshr[inst_idx].line_dirty | (2'b01 << inst_sector))
                          : (mshr[inst_idx].line_dirty & ~(2'b01 << inst_sector));
            plru_upd     = 1'b1;
            plru_upd_way = inst_way;
          end
        end
      end
      S_MEM_WAIT: begin
        if (mem_rsp_v)
          mem_rsp_r = 1'b1;
      end
      default: ;
    endcase
  end

  integer mi;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state       <= S_IDLE;
      cur         <= '0;
      use_way     <= '0;
      vic_tag     <= '0;
      vic_valid   <= '0;
      vic_dirty   <= '0;
      line_v      <= '0;
      line_d      <= '0;
      ev_beat     <= '0;
      ev_last     <= '0;
      ev_s0       <= '0;
      ev_s1       <= '0;
      ev_both     <= '0;
      inst_idx    <= '0;
      inst_cnt    <= '0;
      inst_sec    <= '0;
      inst_bypass <= '0;
      inst_wt     <= '0;
      inst_way    <= '0;
      inst_index  <= '0;
      inst_sector <= '0;
      inst_req    <= '0;
      pend_resp   <= 1'b0;
      post_wt     <= 1'b0;
      resp_q      <= '0;
      beat_old    <= '0;
      for (mi = 0; mi < NUM_MSHR; mi++)
        mshr[mi] <= '0;
    end else begin
      unique case (state)
        S_IDLE: begin
          if (mem_rsp_v) begin
            inst_idx    <= mem_rsp_i.mshr_idx;
            inst_req    <= mshr[mem_rsp_i.mshr_idx].req;
            inst_way    <= mshr[mem_rsp_i.mshr_idx].way;
            inst_index  <= mshr[mem_rsp_i.mshr_idx].index;
            inst_sector <= mshr[mem_rsp_i.mshr_idx].sector;
            inst_bypass <= mshr[mem_rsp_i.mshr_idx].bypass;
            inst_wt     <= mshr[mem_rsp_i.mshr_idx].wt_only;
            inst_sec    <= mem_rsp_i.data;
            inst_cnt    <= 2'd0;
            cur         <= mshr[mem_rsp_i.mshr_idx].req;
            use_way     <= mshr[mem_rsp_i.mshr_idx].way;
            if (mshr[mem_rsp_i.mshr_idx].req.atomic)
              beat_old <= mem_rsp_i.data[256*addr_sec_beat(mshr[mem_rsp_i.mshr_idx].req.addr) +: 256];
            else if (mshr[mem_rsp_i.mshr_idx].bypass)
              beat_old <= mem_rsp_i.data[AXI_DATA_W-1:0];
            else
              beat_old <= mem_rsp_i.data[256*addr_sec_beat(mshr[mem_rsp_i.mshr_idx].req.addr) +: 256];
            state <= S_INSTALL;
          end else if (req_v && !pend_resp && !mshr_conflict && !mshr_full) begin
            cur   <= req_i;
            state <= S_TAG;
          end
        end

        S_TAG: state <= S_DECIDE;

        S_DECIDE: begin
          if (do_bypass) begin
            use_way <= '0;
            line_v  <= 2'b00;
            line_d  <= 2'b00;
            state   <= S_FILL_ISSUE;
          end else if (hit_sec) begin
            use_way <= hit_way;
            line_v  <= t_valid[hit_way];
            line_d  <= t_dirty[hit_way];
            if (cur.atomic || !cur.write)
              state <= S_RD;
            else
              state <= S_WR;
          end else if (hit_line) begin
            use_way <= hit_way;
            line_v  <= t_valid[hit_way];
            line_d  <= t_dirty[hit_way];
            if (wr_validate)
              state <= S_WR;
            else
              state <= S_FILL_ISSUE;
          end else begin
            use_way   <= vic_way;
            vic_tag   <= t_tag[vic_way];
            vic_valid <= t_valid[vic_way];
            vic_dirty <= t_dirty[vic_way];
            line_v    <= 2'b00;
            line_d    <= 2'b00;
            ev_both   <= t_occ[vic_way] && (t_dirty[vic_way] == 2'b11);
            if (t_occ[vic_way] && t_dirty[vic_way] != 2'b00) begin
              ev_beat <= t_dirty[vic_way][0] ? 3'd0 : 3'd4;
              ev_last <= t_dirty[vic_way][1] ? 3'd7 : 3'd3;
              state   <= S_EVICT;
            end else if (wr_validate) begin
              state <= S_TAG_ALLOC;
            end else begin
              state <= S_TAG_ALLOC;
            end
          end
        end

        S_RD:      state <= S_RD_WAIT;
        S_RD_WAIT: begin
          beat_old <= da_dout;
          state    <= cur.atomic ? S_ALU : S_RESP;
        end

        S_WR: begin
          beat_old <= cur.wdata;
          if (persist == PERSIST_WT || persist == PERSIST_IMM)
            state <= S_FILL_ISSUE;
          else
            state <= S_RESP;
        end

        S_ALU: begin
          if (persist == PERSIST_WT || persist == PERSIST_IMM)
            state <= S_FILL_ISSUE;
          else
            state <= S_RESP;
        end

        S_EVICT: state <= S_EVICT_WAIT;

        S_EVICT_WAIT: begin
          if (!ev_beat[2])
            ev_s0[256*ev_beat[1:0] +: 256] <= da_dout;
          else
            ev_s1[256*ev_beat[1:0] +: 256] <= da_dout;
          if (ev_beat == ev_last)
            state <= S_WB_ISSUE;
          else begin
            ev_beat <= ev_beat + 3'd1;
            state   <= S_EVICT;
          end
        end

        S_WB_ISSUE: begin
          if (mem_cmd_r)
            state <= S_TAG_ALLOC;
        end

        S_TAG_ALLOC: begin
          if (wr_validate)
            state <= S_WR;
          else
            state <= S_FILL_ISSUE;
        end

        S_FILL_ISSUE: begin
          if (mem_cmd_r) begin
            if (post_wt) begin
              post_wt <= 1'b0;
              if ((persist == PERSIST_IMM) && cur.write) begin
                mshr[mshr_free_idx].valid       <= 1'b1;
                mshr[mshr_free_idx].req         <= cur;
                mshr[mshr_free_idx].way         <= use_way;
                mshr[mshr_free_idx].index       <= cur_index;
                mshr[mshr_free_idx].tag         <= cur_tag;
                mshr[mshr_free_idx].sector      <= cur_sec;
                mshr[mshr_free_idx].bypass      <= 1'b1;
                mshr[mshr_free_idx].persist_imm <= 1'b1;
                mshr[mshr_free_idx].wt_only     <= 1'b1;
                mshr[mshr_free_idx].line_valid  <= line_v;
                mshr[mshr_free_idx].line_dirty  <= line_d;
                state <= S_MEM_WAIT;
              end else
                state <= S_RESP;
            end else if (hit_sec && persist == PERSIST_WT && !do_bypass) begin
              state <= S_RESP;
            end else begin
              mshr[mshr_free_idx].valid       <= 1'b1;
              mshr[mshr_free_idx].req         <= cur;
              mshr[mshr_free_idx].way         <= use_way;
              mshr[mshr_free_idx].index       <= cur_index;
              mshr[mshr_free_idx].tag         <= cur_tag;
              mshr[mshr_free_idx].sector      <= cur_sec;
              mshr[mshr_free_idx].bypass      <= do_bypass || (hit_sec && persist == PERSIST_IMM);
              mshr[mshr_free_idx].persist_imm <= (persist == PERSIST_IMM) && cur.write;
              mshr[mshr_free_idx].wt_only     <= hit_sec && (persist != PERSIST_WB);
              mshr[mshr_free_idx].line_valid  <= line_v;
              mshr[mshr_free_idx].line_dirty  <= line_d;
              state <= S_MEM_WAIT;
            end
          end
        end

        S_INSTALL: begin
          if (inst_bypass || inst_wt) begin
            mshr[inst_idx].valid <= 1'b0;
            beat_old <= inst_bypass ? inst_sec[AXI_DATA_W-1:0]
                                    : beat_old;
            state <= S_RESP;
          end else if (inst_cnt == 2'd3) begin
            mshr[inst_idx].valid <= 1'b0;
            beat_old <= inst_req.atomic ? alu_old
                        : inst_sec[256*addr_sec_beat(inst_req.addr) +: 256];
            if ((inst_req.write || inst_req.atomic) &&
                (persist == PERSIST_WT || persist == PERSIST_IMM) && !do_bypass) begin
              post_wt <= 1'b1;
              cur     <= inst_req;
              use_way <= inst_way;
              line_v  <= mshr[inst_idx].line_valid | (2'b01 << inst_sector);
              line_d  <= mshr[inst_idx].line_dirty | (2'b01 << inst_sector);
              state   <= S_FILL_ISSUE;
            end else
              state <= S_RESP;
          end else begin
            inst_cnt <= inst_cnt + 2'd1;
            if (inst_req.atomic && (inst_cnt + 2'd1) == req_sec_beat)
              beat_old <= inst_sec[256*(inst_cnt+2'd1) +: 256];
          end
        end

        S_RESP: begin
          if (!pend_resp) begin
            pend_resp      <= 1'b1;
            resp_q.id      <= cur.id;
            resp_q.seq     <= cur.seq;
            resp_q.resp    <= AXI_OKAY;
            resp_q.write   <= cur.write && !(cur.atomic && atop_returns_data(cur.atop));
            resp_q.last    <= cur.last;
            resp_q.need_b  <= cur.need_b;
            resp_q.need_r  <= cur.need_r || (cur.atomic && atop_returns_data(cur.atop));
            resp_q.atomic  <= cur.atomic;
            resp_q.rdata   <= (cur.atomic ? alu_old : beat_old);
          end else if (resp_r) begin
            pend_resp <= 1'b0;
            state     <= S_IDLE;
          end
        end

        S_MEM_WAIT: begin
          if (mem_rsp_v) begin
            inst_idx    <= mem_rsp_i.mshr_idx;
            inst_req    <= mshr[mem_rsp_i.mshr_idx].req;
            inst_way    <= mshr[mem_rsp_i.mshr_idx].way;
            inst_index  <= mshr[mem_rsp_i.mshr_idx].index;
            inst_sector <= mshr[mem_rsp_i.mshr_idx].sector;
            inst_bypass <= mshr[mem_rsp_i.mshr_idx].bypass;
            inst_wt     <= mshr[mem_rsp_i.mshr_idx].wt_only;
            inst_sec    <= mem_rsp_i.data;
            inst_cnt    <= 2'd0;
            cur         <= mshr[mem_rsp_i.mshr_idx].req;
            use_way     <= mshr[mem_rsp_i.mshr_idx].way;
            if (mshr[mem_rsp_i.mshr_idx].req.atomic)
              beat_old <= mem_rsp_i.data[256*addr_sec_beat(mshr[mem_rsp_i.mshr_idx].req.addr) +: 256];
            else if (mshr[mem_rsp_i.mshr_idx].bypass)
              beat_old <= mem_rsp_i.data[AXI_DATA_W-1:0];
            else
              beat_old <= mem_rsp_i.data[256*addr_sec_beat(mshr[mem_rsp_i.mshr_idx].req.addr) +: 256];
            state <= S_INSTALL;
          end
        end

        default: state <= S_IDLE;
      endcase

      if (pend_resp && resp_r && state != S_RESP)
        pend_resp <= 1'b0;
    end
  end

endmodule
