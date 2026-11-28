// =============================================================================
// llc_axi_slave — 主机侧 AXI5 slave 前端
// =============================================================================
//
// 模块做什么
// ----------
// 把主机 AXI5 五通道（AW / W / B / AR / R）拆成内部一拍一 beat 的 llc_req_t，
// 再把后端 llc_resp_t 装回 B / R。内部流水（cross_split → bank → ROB）只认
// 这一种请求/响应，不碰 AXI 握手。
//
// 为什么单独成模块
// ----------------
// 1. AXI 一次事务是多拍 burst，LLC 内部按 beat 走：跨 256B 行要切、跨 bank
//    要分、atomic 要走 ALU。拆 beat 必须发生在进入 cross_split 之前。
// 2. AW 与 W 是解耦通道：AW 先到、W 后到，或反过来。AW FIFO 把地址侧先
//    存起来，等 W 来了再组请求；AR 同理。
// 3. 写与读会同时有待发 beat。本模块用一轮询公平仲裁合成单条 req 流，避免
//    写饿死读或反过来。
// 4. AXI 同 ID 必须按发出顺序回；不同 ID 允许乱序。每拍给 (id, seq) 编号，
//    下游 llc_id_reorder 按 seq 排好再回到本模块的 B/R 口。
// 5. AXI5 ATOP 与本设计 USER 扩展（lightest / FP32 atomic）只在这里解码一次，
//    后面各模块只看 llc_req_t 里的标志位。
//
// 在 llc_top 里的位置
// -------------------
//   主机 AXI  ──►  llc_axi_slave  ──►  llc_cross_split  ──►  4 bank
//                      ▲                                         │
//                      │                                         │
//                      │         llc_id_reorder (ROB)  ◄─────────┘
//                      └──────── resp_i / resp_v / resp_r
//
// 内部协议（req_o / resp_i）
// -------------------------
// 都是 valid/ready 握手。req_o 一拍 = AXI 一拍 beat（含这条 beat 的 addr /
// wdata / wstrb / last / first）。resp_i 一拍对应后端对该 beat 的完成：
//   need_b=1  → 本拍要出 BRESP（写事务最后一拍，或无返回数据的 atomic）
//   need_r=1  → 本拍要出 R 拍（读，或带返回数据的 atomic）
//
// 不在这里做的事
// --------------
// 不查 tag、不发 DDR、不切跨行、不重排 ID。那些分别在 bank / AXI master /
// cross_split / id_reorder。本模块只做「AXI ↔ 内部 beat」的边界转换。
//
// =============================================================================

`include "llc_pkg.sv"

module llc_axi_slave
  import llc_pkg::*;
(
  input  logic clk,
  input  logic rst_n,

  // CSR 旁路：qos==0 的请求一律标 lightest（与 USER[0] 或的关系，见组包处）
  input  logic lightest_on_qos0,

  // ---- AXI5 slave：写地址 / 写数据 / 写响应 ----
  input  logic [AXI_ID_W-1:0]   s_awid,
  input  logic [AXI_ADDR_W-1:0] s_awaddr,
  input  logic [7:0]            s_awlen,
  input  logic [2:0]            s_awsize,
  input  logic [1:0]            s_awburst,
  input  logic [3:0]            s_awqos,
  input  logic [5:0]            s_awatop,
  input  logic [AXI_USER_W-1:0] s_awuser,
  input  logic                  s_awvalid,
  output logic                  s_awready,
  input  logic [AXI_DATA_W-1:0] s_wdata,
  input  logic [AXI_STRB_W-1:0] s_wstrb,
  input  logic                  s_wlast,
  input  logic                  s_wvalid,
  output logic                  s_wready,
  output logic [AXI_ID_W-1:0]   s_bid,
  output logic [1:0]            s_bresp,
  output logic                  s_bvalid,
  input  logic                  s_bready,

  // ---- AXI5 slave：读地址 / 读数据 ----
  input  logic [AXI_ID_W-1:0]   s_arid,
  input  logic [AXI_ADDR_W-1:0] s_araddr,
  input  logic [7:0]            s_arlen,
  input  logic [2:0]            s_arsize,
  input  logic [1:0]            s_arburst,
  input  logic [3:0]            s_arqos,
  input  logic [AXI_USER_W-1:0] s_aruser,
  input  logic                  s_arvalid,
  output logic                  s_arready,
  output logic [AXI_ID_W-1:0]   s_rid,
  output logic [AXI_DATA_W-1:0] s_rdata,
  output logic [1:0]            s_rresp,
  output logic                  s_rlast,
  output logic                  s_rvalid,
  input  logic                  s_rready,

  // 拆好的内部请求（一拍一 beat）→ cross_split
  output llc_req_t              req_o,
  output logic                  req_v,
  input  logic                  req_r,

  // ROB 排好序后的响应 → 装回 B / R
  input  llc_resp_t             resp_i,
  input  logic                  resp_v,
  output logic                  resp_r
);

  // ===========================================================================
  // AW / AR 描述符
  // ===========================================================================
  // AXI 地址通道一次握手给出整笔事务的元数据，数据通道再逐拍给 beat。
  // 这里把地址拍收成 txn_t，压进 FIFO；后面按 beat 展开时只读这份描述符。
  // AR 没有 ATOP，入队时强制 atop=0，读路径就不会误判成 atomic。
  typedef struct packed {
    logic [AXI_ID_W-1:0]   id;
    logic [AXI_ADDR_W-1:0] addr;
    logic [7:0]            len;
    logic [2:0]            size;
    logic [1:0]            burst;
    logic [3:0]            qos;
    logic [5:0]            atop;
    logic [AXI_USER_W-1:0] user;
  } txn_t;

  txn_t aw_din, ar_din, aw_dout, ar_dout;
  logic aw_push, aw_pop, aw_full, aw_empty;
  logic ar_push, ar_pop, ar_full, ar_empty;

  always_comb begin
    aw_din.id    = s_awid;
    aw_din.addr  = s_awaddr;
    aw_din.len   = s_awlen;
    aw_din.size  = s_awsize;
    aw_din.burst = s_awburst;
    aw_din.qos   = s_awqos;
    aw_din.atop  = s_awatop;
    aw_din.user  = s_awuser;
    ar_din.id    = s_arid;
    ar_din.addr  = s_araddr;
    ar_din.len   = s_arlen;
    ar_din.size  = s_arsize;
    ar_din.burst = s_arburst;
    ar_din.qos   = s_arqos;
    ar_din.atop  = 6'b0;
    ar_din.user  = s_aruser;
  end

  assign aw_push   = s_awvalid && s_awready;
  assign ar_push   = s_arvalid && s_arready;
  assign s_awready = !aw_full;
  assign s_arready = !ar_full;

  // 深度 8：吸收主机 outstanding，又不让 AW/AR 无限堆积把 ID/seq 窗口撑爆。
  // ROB 全局 32 项、每 ID seq 4 bit（最多 16 个未完成 beat/ID），8 足够覆盖
  // 典型 outstanding，再深只会多占面积、拉长最坏延迟。
  llc_fifo #(.DW($bits(txn_t)), .DEPTH(8)) u_aw_f (
      .clk, .rst_n,
      .we(aw_push), .din(aw_din), .full(aw_full),
      .re(aw_pop), .dout(aw_dout), .empty(aw_empty),
      .almost_full()
  );
  llc_fifo #(.DW($bits(txn_t)), .DEPTH(8)) u_ar_f (
      .clk, .rst_n,
      .we(ar_push), .din(ar_din), .full(ar_full),
      .re(ar_pop), .dout(ar_dout), .empty(ar_empty),
      .almost_full()
  );

  // ===========================================================================
  // 每 ID 的发出序号
  // ===========================================================================
  // AXI 同 ID 必须按发出顺序回响应；不同 ID 允许乱序。
  // 每接受一拍内部请求就给该 ID 的 seq +1（4 bit 环绕）。下游 llc_id_reorder
  // 按 (id, seq) 重排，保证回到本模块的 resp_i 已是同 ID 顺序。
  // 256 项对应 AXI_ID_W=8。seq 只在请求被下游收下时递增（w_req_g / r_req_g），
  // 避免 ready 为低时同一拍被编两次号。
  //
  // 下面这组握手/仲裁信号被 id_seq、写通道、读通道、仲裁交叉引用。
  // 必须整组提前声明：VCS 对 logic 不允许前向引用（Error-[IND]）。
  logic        w_req_v, w_req_g;
  logic        r_req_v, r_req_g;
  logic        sel_wr, pri_wr;
  llc_req_t    w_req, r_req;
  logic [3:0] id_seq [0:255];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (int i = 0; i < 256; i++) id_seq[i] <= 4'b0;
    end else begin
      if (w_req_g) id_seq[w_req.id] <= id_seq[w_req.id] + 4'd1;
      if (r_req_g) id_seq[r_req.id] <= id_seq[r_req.id] + 4'd1;
    end
  end

  // ===========================================================================
  // 写通道：一笔 AW 描述符 + 逐拍 W
  // ===========================================================================
  // w_active：当前正在拆的那笔写。空闲且 AW FIFO 非空时弹出描述符，锁进
  // w_txn，从 AW 地址起走 beat。
  //
  // 内部写请求只在「描述符已锁 && 主机 W 有效」时有效（w_req_v）。W 口
  // ready 跟内部 req 握手绑在一起：下游不收，就不从主机拿下一拍 W，避免
  // 丢 beat 或重复。
  //
  // need_b：AXI 写响应是整笔事务一个 BRESP，不是每 beat 一个，所以只在
  // WLAST 那拍置 1。
  // need_r：普通写没有 R；AXI5 atomic store/load/swap/CAS 若 ATOP 规定要
  // 返回旧值，则同一拍还要出 R（atop_returns_data）。
  logic        w_active;
  txn_t        w_txn;
  logic [7:0]  w_beat;
  logic [AXI_ADDR_W-1:0] w_addr;

  always_comb begin
    w_req = '0;
    w_req.id       = w_txn.id;
    w_req.seq      = id_seq[w_txn.id];
    w_req.addr     = w_addr;
    w_req.wdata    = s_wdata;
    w_req.wstrb    = s_wstrb;
    w_req.size     = w_txn.size;
    w_req.write    = 1'b1;
    w_req.last     = s_wlast;
    w_req.first    = (w_beat == 8'd0);
    // USER 扩展（本设计，非 AXI 标准）：
    //   [3]    fp_en     1 = 本拍走 FP32 ALU，不是整数 ATOP
    //   [2:1]  fp_op     00 FADD / 01 FMIN / 10 FMAX
    //   [0]    lightest  1 = 后台 fill，mem_arb 里低于 demand / WB
    // atomic：标准 ATOP 或 USER[3] 都算原子，后面 ALU/bank 只看这一位
    w_req.atomic   = atop_is_atomic(w_txn.atop) | w_txn.user[3];
    w_req.atop     = w_txn.atop;
    w_req.fp_en    = w_txn.user[3];
    w_req.fp_op    = w_txn.user[2:1];
    w_req.qos      = w_txn.qos;
    // lightest 两条来源或在一起：USER[0]，或 CSR 打开且 qos==0
    w_req.lightest = w_txn.user[0] | (lightest_on_qos0 && (w_txn.qos == 4'd0));
    w_req.need_b   = s_wlast;
    w_req.need_r   = w_req.atomic && atop_returns_data(w_txn.atop);
  end

  assign w_req_v = w_active && s_wvalid;
  assign w_req_g = w_req_v && req_r && sel_wr;
  assign s_wready = w_active && w_req_g;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      w_active <= 1'b0;
      w_txn    <= '0;
      w_beat   <= 8'd0;
      w_addr   <= '0;
    end else if (aw_pop) begin
      // 从 AW FIFO 取出下一笔，地址从 AWADDR 起；INCR/WRAP 在接受每拍后更新
      w_active <= 1'b1;
      w_txn    <= aw_dout;
      w_beat   <= 8'd0;
      w_addr   <= aw_dout.addr;
    end else if (w_req_g) begin
      if (s_wlast) w_active <= 1'b0;
      else begin
        w_beat <= w_beat + 8'd1;
        w_addr <= (w_txn.burst == 2'b10)
                    ? burst_wrap(w_txn.addr, w_addr, w_txn.size, w_txn.len)
                    : burst_incr(w_addr, w_txn.size);
      end
    end
  end

  // ===========================================================================
  // 读通道：一笔 AR 描述符，内部自己数 beat
  // ===========================================================================
  // 读没有独立的数据输入通道。描述符一锁，就按 ARSIZE/ARLEN 连续发内部
  // 读请求，直到 last。地址走法与写相同（INCR / WRAP）。
  //
  // 读每拍都要回 R，所以 need_r 恒 1；读没有 BRESP，need_b 恒 0。
  // AR 没有 ATOP，atomic/fp 只可能来自 USER[3]（本设计的 FP32 atomic 扩展）。
  logic        r_active;
  txn_t        r_txn;
  logic [7:0]  r_beat;
  logic [AXI_ADDR_W-1:0] r_addr;

  always_comb begin
    r_req = '0;
    r_req.id       = r_txn.id;
    r_req.seq      = id_seq[r_txn.id];
    r_req.addr     = r_addr;
    r_req.size     = r_txn.size;
    r_req.write    = 1'b0;
    r_req.last     = (r_beat == r_txn.len);
    r_req.first    = (r_beat == 8'd0);
    r_req.atomic   = r_txn.user[3];
    r_req.fp_en    = r_txn.user[3];
    r_req.fp_op    = r_txn.user[2:1];
    r_req.qos      = r_txn.qos;
    r_req.lightest = r_txn.user[0] | (lightest_on_qos0 && (r_txn.qos == 4'd0));
    r_req.need_b   = 1'b0;
    r_req.need_r   = 1'b1;
  end

  assign r_req_v = r_active;
  assign r_req_g = r_req_v && req_r && !sel_wr;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      r_active <= 1'b0;
      r_txn    <= '0;
      r_beat   <= 8'd0;
      r_addr   <= '0;
    end else if (ar_pop) begin
      r_active <= 1'b1;
      r_txn    <= ar_dout;
      r_beat   <= 8'd0;
      r_addr   <= ar_dout.addr;
    end else if (r_req_g) begin
      if (r_req.last) r_active <= 1'b0;
      else begin
        r_beat <= r_beat + 8'd1;
        r_addr <= (r_txn.burst == 2'b10)
                    ? burst_wrap(r_txn.addr, r_addr, r_txn.size, r_txn.len)
                    : burst_incr(r_addr, r_txn.size);
      end
    end
  end

  // ===========================================================================
  // 写/读公平仲裁 → 单条 req 流
  // ===========================================================================
  // 下游 cross_split 只有一个入口。写、读可能同时有待发 beat：
  //   两边都有 → 看 pri_wr（上一拍让谁走了，下一拍让另一个）
  //   只有一边 → 走那一边
  // 接受一拍读后 pri_wr=1（下次优先写），接受一拍写后 pri_wr=0（下次优先读）。
  // 这是最简单的轮询，避免长写 burst 把读堵死，或反过来。
  //
  // FIFO pop：当前通道空闲且 FIFO 非空就取下一笔描述符。不跟 req 握手绑在
  // 同一拍，这样 AW/AR 可以提前一拍就位，W/内部读马上能发。
  assign sel_wr = w_req_v && (!r_req_v || pri_wr);
  assign req_v  = sel_wr ? w_req_v : r_req_v;
  assign req_o  = sel_wr ? w_req   : r_req;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) pri_wr <= 1'b0;
    else if (r_req_g) pri_wr <= 1'b1;
    else if (w_req_g) pri_wr <= 1'b0;
  end

  assign aw_pop = !w_active && !aw_empty;
  assign ar_pop = !r_active && !ar_empty;

  // ===========================================================================
  // 响应：后端一拍 → AXI B 和/或 R
  // ===========================================================================
  // ROB 送来的 resp_i 已经是同 ID 顺序。一拍响应可能同时要出 B 和 R
  // （atomic 带返回数据：BRESP + 旧值 RDATA）。
  //
  // B、R 各有一个保持槽：主机还没握手走掉时，不能再收下一拍 resp，
  // 否则覆盖未发出的响应。resp_r 只在「本拍需要的那些槽当前为空」时拉高。
  // 槽占用时先反压 ROB；主机拿走后下一拍 b_v/r_v 清掉，再收下一拍。
  llc_resp_t b_q, r_q;
  logic      b_v, r_v;

  assign s_bid    = b_q.id;
  assign s_bresp  = b_q.resp;
  assign s_bvalid = b_v;
  assign s_rid    = r_q.id;
  assign s_rdata  = r_q.rdata;
  assign s_rresp  = r_q.resp;
  assign s_rlast  = r_q.last;
  assign s_rvalid = r_v;

  assign resp_r = resp_v
      && (!resp_i.need_b || !b_v)
      && (!resp_i.need_r || !r_v);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      b_v <= 1'b0;
      r_v <= 1'b0;
      b_q <= '0;
      r_q <= '0;
    end else begin
      if (s_bvalid && s_bready) b_v <= 1'b0;
      if (s_rvalid && s_rready) r_v <= 1'b0;
      if (resp_v && resp_r) begin
        if (resp_i.need_b) begin
          b_q <= resp_i;
          b_v <= 1'b1;
        end
        if (resp_i.need_r) begin
          r_q <= resp_i;
          r_v <= 1'b1;
        end
      end
    end
  end

endmodule
