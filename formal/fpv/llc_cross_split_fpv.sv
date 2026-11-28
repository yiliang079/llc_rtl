// =============================================================================
// FPV07  llc_cross_split  — 跨扇区 / 跨行拆分
// =============================================================================
// 模块功能
//   一拍 AXI beat 若跨 128B sector 或 256B line，拆成两次 cache op 再合并
//   读数据。跨线原子直接 SLVERR（不发后级）。6 态：PASS / ISSUE0 / WAIT0 /
//   ISSUE1 / WAIT1 / MERGE。仿真 test 09 只打得到的地址；formal 对任意
//   addr/size（≤5）证编码和 SLVERR。
//
// 为什么 formal
//   FSM 编码越界、原子跨线没进 MERGE、非跨线却改了 id/addr，都会让 ROB
//   对错事务。数据 merge 逐字节状态太大，默认套件不证（留给 scoreboard）。
//   size≤5 把字节环限制在 32，elaborate 仍需 -non_constant_loop_limit 512。
// =============================================================================
module llc_cross_split_fpv (
    input  logic               clk,
    input  logic               rst_n,
    input  llc_pkg::llc_req_t  in_req,
    input  logic               in_v,
    input  logic               out_r,
    input  llc_pkg::llc_resp_t in_resp,
    input  logic               in_resp_v,
    input  logic               out_resp_r
);
  import llc_pkg::*;

  llc_req_t  out_req;
  logic      in_r, out_v, in_resp_r, out_resp_v;
  llc_resp_t out_resp;

  llc_cross_split dut (
      .clk(clk), .rst_n(rst_n),
      .in_req(in_req), .in_v(in_v), .in_r(in_r),
      .out_req(out_req), .out_v(out_v), .out_r(out_r),
      .in_resp(in_resp), .in_resp_v(in_resp_v), .in_resp_r(in_resp_r),
      .out_resp(out_resp), .out_resp_v(out_resp_v), .out_resp_r(out_resp_r)
  );

  // AXI size≤5（32B）落在本 beat 内。更大的 size 会把字节环和 strb 切分撑爆。
  as_size: assume property (@(posedge clk) disable iff (!rst_n)
      in_req.size <= 3'd5);

  // st 只有 0..5。unique case 漏网会变成 X/非法态，后级握手无定义。
  a_legal_st: assert property (@(posedge clk) disable iff (!rst_n)
      dut.st <= 3'd5);

  // 复位必须回 PASS。残留 MERGE 会在复位后立刻对 VIP 吐一拍旧 resp。
  a_rst_st: assert property (@(posedge clk)
      !rst_n |-> dut.st == 3'd0);

  // 原子且跨线：下一拍进 MERGE，resp=SLVERR，id 保持。否则 ROB 会对错 ID，
  // 或把半次 split 当成功原子。
  a_atomic_slverr: assert property (@(posedge clk) disable iff (!rst_n)
      (dut.st == 3'd0 && in_v && dut.slverr_at)
      |=> (dut.st == 3'd5 && dut.merged.resp == AXI_SLVERR &&
           dut.merged.id == $past(in_req.id)));

  // 不跨线必须组合透传 id/addr/valid。改地址等于把请求送到错误 set。
  a_pass_id: assert property (@(posedge clk) disable iff (!rst_n)
      (dut.st == 3'd0 && in_v && !dut.is_cross)
      |-> (out_v && out_req.id == in_req.id && out_req.addr == in_req.addr));

  // MERGE 时 out_resp_v 必须为 1，否则 SLVERR/合并数据卡在内部，前端超时。
  a_merge_hold: assert property (@(posedge clk) disable iff (!rst_n)
      (dut.st == 3'd5) |-> out_resp_v);

  // 非原子跨线可达（走 ISSUE0 路径），确认 as_size 没有把 cross 证死。
  c_cross: cover property (@(posedge clk) disable iff (!rst_n)
      in_v && dut.is_cross && !in_req.atomic);
  // 原子跨线可达，否则 a_atomic_slverr 的 antecedent 永远假。
  c_aterr: cover property (@(posedge clk) disable iff (!rst_n)
      in_v && dut.slverr_at);
endmodule
