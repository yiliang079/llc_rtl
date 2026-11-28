// -----------------------------------------------------------------------------
// llc_sva.sv
// 形式化检查点 VP21–VP24。断言 bind 进 DUT，仿真全程并行采样，不依赖某个 test
// 是否显式检查。Case 21–24 只负责打出会触发这些 property 的流量。
//
// 对应关系：
//   VP21  llc_front_id_sva     bind llc_top   前端 RLAST 不得无对应请求
//   VP22  llc_back_fill_sva    bind llc_top   后端 fill ARLEN ∈ {0, 3}
//   VP23  llc_bank_sva         bind llc_bank  命中读/原子路径 sector 必须 valid
//   VP24  llc_bank_sva         bind llc_bank  bank FSM 编码必须合法
//
// 编译：Makefile 已加 -assert svaext。失败走 $error，VCS 会计入 UVM_ERROR。
// -----------------------------------------------------------------------------

// =============================================================================
// VP21  同 ID 完成次数不超过已接受的“会回 R 的请求”
//
// AXI 普通读：AR handshake 一次 → 之后恰好一次 RLAST（同 RID）。
// AXI5 AtomicLoad / Swap / Compare：通道是 AW+W+B+R，**没有 AR**。
//   AWATOP[5:4]==2'b10  Load；6'b110000 Swap；6'b110001 Compare。
//   这三类也在 R 上回旧值，RID==AWID，必须同样记 inflight。
// AtomicStore 只走 B，不计。
//
// inflight[id]：该 ID 上尚未看到 RLAST 的 outstanding 次数。
// 同一拍既有请求握手又有 RLAST 时，先用“当前拍是否有匹配请求”给 underrun
// 放行，再按是否同源决定 +1 / -1 / 抵消，避免同一 ID 先减后加变成 0。
// =============================================================================
module llc_front_id_sva (
    input logic clk,
    input logic rst_n,
    input logic s_arvalid,
    input logic s_arready,
    input logic [7:0] s_arid,
    input logic s_awvalid,
    input logic s_awready,
    input logic [7:0] s_awid,
    input logic [5:0] s_awatop,
    input logic s_rvalid,
    input logic s_rready,
    input logic s_rlast,
    input logic [7:0] s_rid
);
  // ARM IHI0022：Load / Swap / Compare 会在 R 通道回数据。
  function automatic logic atop_has_r(input logic [5:0] atop);
    atop_has_r = (atop[5:4] == 2'b10) || (atop == 6'b110000) || (atop == 6'b110001);
  endfunction

  int unsigned inflight[256];  // 按下标 = AXI ID[7:0]

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      foreach (inflight[i]) inflight[i] <= 0;
    end
    else begin
      // 采样沿上看到 RLAST：此时 inflight 仍是上一拍的值。
      // 合法来源三选一：
      //   1) 该 ID 已有 outstanding（普通情况）
      //   2) 本拍刚接受同 ID 的 AR（1-beat 读，请求与最后一拍 R 重叠）
      //   3) 本拍刚接受同 ID 且会回 R 的 AWATOP（AtomicLoad 无 AR）
      if (s_rvalid && s_rready && s_rlast)
        a_id_underrun: assert (inflight[s_rid] != 0 ||
                               (s_arvalid && s_arready && s_arid == s_rid) ||
                               (s_awvalid && s_awready && atop_has_r(s_awatop) && s_awid == s_rid))
          else $error("VP21 FAIL: RLAST id=%0h with no outstanding AR/ATOP", s_rid);

      // 接受 AR，且本拍 RLAST 不是同一 ID → outstanding +1
      if (s_arvalid && s_arready && !(s_rvalid && s_rready && s_rlast && s_arid == s_rid))
        inflight[s_arid] <= inflight[s_arid] + 1;

      // 接受会回 R 的原子写，且本拍 RLAST 不是同一 ID → outstanding +1
      if (s_awvalid && s_awready && atop_has_r(s_awatop) &&
          !(s_rvalid && s_rready && s_rlast && s_awid == s_rid))
        inflight[s_awid] <= inflight[s_awid] + 1;

      // RLAST 完成，且本拍没有同源的新请求来抵消 → outstanding -1
      if (s_rvalid && s_rready && s_rlast &&
          !(s_arvalid && s_arready && s_arid == s_rid) &&
          !(s_awvalid && s_awready && atop_has_r(s_awatop) && s_awid == s_rid))
        inflight[s_rid] <= inflight[s_rid] - 1;
    end
  end
endmodule

// =============================================================================
// VP22  后端读突发长度
//
// llc_axi_master 对 DDR 只发两类读：
//   ARLEN=3  sector fill（4 beat × 32B = 128B，地址 sector 对齐）
//   ARLEN=0  Bypass / 单拍读
// 不允许 LEN=7 的 256B fill（填充粒度是 sector，不是整 line）。
// 写通道（WB 4/8 beat、WT 单拍）不在本断言范围。
// =============================================================================
module llc_back_fill_sva (
    input logic clk,
    input logic rst_n,
    input logic m_arvalid,
    input logic m_arready,
    input logic [7:0] m_arlen,
    input logic [47:0] m_araddr
);
  property p_fill_len;
    @(posedge clk) disable iff (!rst_n)
      (m_arvalid && m_arready) |-> (m_arlen == 8'd0 || m_arlen == 8'd3);
  endproperty
  a_fill_len: assert property (p_fill_len)
    else $error("VP22 FAIL: ARLEN=%0d addr=%h", m_arlen, m_araddr);
endmodule

// =============================================================================
// VP23 / VP24  绑在每个 llc_bank 上（默认 4 个实例各一份）
//
// llc_bank.state 是 typedef enum logic [3:0]，从 0 递增，不是 onehot：
//   0  S_IDLE        7  S_EVICT         12 S_INSTALL
//   1  S_TAG         8  S_EVICT_WAIT    13 S_RESP
//   2  S_DECIDE      9  S_WB_ISSUE      14 S_MEM_WAIT
//   3  S_RD         10  S_TAG_ALLOC
//   4  S_RD_WAIT    11  S_FILL_ISSUE
//   5  S_WR
//   6  S_ALU
// S_MEM_WAIT：fill / IMM 已发往 DDR、等 mem_rsp。后端一次一个 outstanding，
// bank 必须停在这里收包，不能回 IDLE 再叠下一笔（否则与 master M_RSP 死锁）。
// =============================================================================
module llc_bank_sva (
    input logic clk,
    input logic rst_n,
    input logic [3:0] state,
    input logic hit_sec,     // 仅作端口兼容；断言不再用它（见 VP23 注释）
    input logic cur_sec,
    input logic [1:0] use_valid
);
  localparam logic [3:0] S_RD       = 4'd3;
  localparam logic [3:0] S_RD_WAIT  = 4'd4;
  localparam logic [3:0] S_ALU      = 4'd6;
  localparam logic [3:0] S_RESP     = 4'd13;
  localparam logic [3:0] S_MEM_WAIT = 4'd14;

  // ---- VP24：合法编码 0..14。超出即 RTL 走进 default/X。
  // 失败信息必须用 $sampled(state)：$error 执行时 NBA 可能已经把 state
  // 改回 IDLE，直接打印会得到 0，和触发时的 13/14 对不上。
  logic enc_ok;
  assign enc_ok = (state <= S_MEM_WAIT);

  property p_legal_state;
    @(posedge clk) disable iff (!rst_n) enc_ok;
  endproperty
  a_legal_state: assert property (p_legal_state)
    else $error("VP24 FAIL: illegal bank FSM state=%0d", $sampled(state));

  // ---- VP23：只有真正走数据阵列读 / 原子 ALU 时，当前 sector 必须 valid。
  // 不要写 hit_sec |-> valid：hit_sec 是组合量，离开 S_DECIDE 后仍可能为 1，
  // 在 S_FILL_ISSUE / S_RESP 等状态上会误报。
  // S_RD / S_RD_WAIT：命中读正在取 beat。
  // S_ALU：命中原子，旧值已在 ALU 输入上，对应 sector 必须已填过。
  property p_hit_needs_valid;
    @(posedge clk) disable iff (!rst_n)
      (state == S_RD || state == S_RD_WAIT || state == S_ALU) |-> use_valid[cur_sec];
  endproperty
  a_hit_needs_valid: assert property (p_hit_needs_valid)
    else $error("VP23 FAIL: hit_sec with valid[%0d]=0", cur_sec);
endmodule

// -----------------------------------------------------------------------------
// bind
// llc_top：扁平 AXI 端口名与顶层一致，.* 按名连接。
// llc_bank：use_valid 接到当前选中 way 的两 bit sector valid
//           （t_valid[use_way]，来自 tag 阵列读出）。
// -----------------------------------------------------------------------------
// ---- VP21 前端 ID -----------------------------------------------------------
bind llc_top llc_front_id_sva u_vp21 (
    .clk, .rst_n,
    .s_arvalid, .s_arready, .s_arid,
    .s_awvalid, .s_awready, .s_awid, .s_awatop,
    .s_rvalid, .s_rready, .s_rlast, .s_rid
);
// ---- VP22 后端 fill 长度 ----------------------------------------------------
bind llc_top llc_back_fill_sva u_vp22 (
    .clk, .rst_n,
    .m_arvalid, .m_arready, .m_arlen, .m_araddr
);
`ifndef GATE_SIM
// ---- VP23 / VP24 bank：网表模块名是 llc_bank_0，后仿不 bind 内部 FSM --------
bind llc_bank llc_bank_sva u_vp23_24 (
    .clk, .rst_n,
    .state, .hit_sec, .cur_sec,
    .use_valid(t_valid[use_way])
);
`endif
