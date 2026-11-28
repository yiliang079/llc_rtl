// =============================================================================
// FPV01  llc_rr_arb  — 旋转优先级仲裁
// =============================================================================
// 模块功能
//   对 N 路 req 做一轮公平授出：相对 ptr 旋转，取最低置位，再旋回去得到
//   one-hot gnt / gnt_id。有授出时 ptr+1。LLC 里给 mem_arb、多 bank 抢
//   后端口用；漏授会饿死一路，双授会把同一拍数据交给两个下游。
//
// 为什么 formal
//   组合 + 1 个 ptr。仿真很难穷尽「某路长期为 0、ptr 刚好停在空槽」这类
//   绕回。N=4 状态极小，safety 可以无界证完。不证 liveness（某路最终
//   一定被授），那是公平性，留给仿真或单独 liveness 引擎。
// =============================================================================
module llc_rr_arb_fpv (
    input  logic       clk,
    input  logic       rst_n,
    input  logic [3:0] req
);
  logic [3:0] gnt;
  logic       gnt_v;
  logic [1:0] gnt_id;

  llc_rr_arb #(.N(4)) dut (
      .clk(clk), .rst_n(rst_n),
      .req(req), .gnt(gnt), .gnt_v(gnt_v), .gnt_id(gnt_id)
  );

  // 任何时刻最多一根 gnt。两根同时高 = 两个下游各拿一份同一拍请求。
  a_gnt_oh0: assert property (@(posedge clk) disable iff (!rst_n)
      $onehot0(gnt));

  // 有请求就必须授、没请求就不能授。漏掉「有 req 无 gnt_v」会饿死整组。
  a_gnt_v: assert property (@(posedge clk) disable iff (!rst_n)
      gnt_v == |req);

  // 只能授给当拍拉高的 req。ptr 绕回时空槽若被授出，下游会当成有效事务。
  a_gnt_implies_req: assert property (@(posedge clk) disable iff (!rst_n)
      (gnt & ~req) == 4'b0);

  // gnt_id 必须指向那根为 1 的 gnt。id 和 one-hot 对不齐，后级 MUX 选错路。
  a_gnt_id: assert property (@(posedge clk) disable iff (!rst_n)
      gnt_v |-> gnt[gnt_id]);

  // 与 a_gnt_oh0 互补：有授出时恰好 1 根，禁止全 0（那种已被 a_gnt_v 挡住）。
  a_single: assert property (@(posedge clk) disable iff (!rst_n)
      gnt_v |-> $countones(gnt) == 1);

  // 复位后旋转起点必须是 0，否则第一拍优先级不确定，复位不可复现。
  a_rst_ptr: assert property (@(posedge clk)
      !rst_n |-> dut.ptr == 2'b00);

  // 确认「有授出」可达，避免断言在死约束下真空成立。
  c_grant: cover property (@(posedge clk) disable iff (!rst_n) gnt_v);
  // 确认最高编号也能被授（旋转没有把 req[3] 转丢）。
  c_req3:  cover property (@(posedge clk) disable iff (!rst_n) req[3] && gnt[3]);
endmodule
