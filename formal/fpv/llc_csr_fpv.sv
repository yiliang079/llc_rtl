// =============================================================================
// FPV05  llc_csr  — APB3 编程寄存器
// =============================================================================
// 模块功能
//   APB3：CTRL（enable/persist/bufmode/QoS）、STATUS、INFO 几何只读、
//   hit/miss 计数。pready 恒 1、pslverr 恒 0。输出 llc_enable 等直接来自
//   ctrl 位域。仿真 test 01 打软件模型；formal 证「任意 APB 交错下」位域
//   和只读几何不会走样。
//
// 为什么 formal
//   写 CTRL 的下一拍 flop 必须等于 pwdata；读 INFO 的下一拍必须是 pkg
//   几何常数。仿真按寄存器 map 走一遍，formal 覆盖「半包 ENABLE、乱序
//   地址、连续写」等非法但硬件仍会看到的组合。assume 只保留
//   penable→psel（禁止无 SETUP 的 ENABLE）。
// =============================================================================
module llc_csr_fpv (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        psel,
    input  logic        penable,
    input  logic        pwrite,
    input  logic [11:0] paddr,
    input  logic [31:0] pwdata,
    input  logic        hit_pulse,
    input  logic        miss_pulse
);
  import llc_pkg::*;
  logic [31:0] prdata;
  logic        pready, pslverr;
  logic        llc_enable, lightest_on_qos0;
  logic [1:0]  persist, bufmode;

  llc_csr dut (
      .pclk(clk), .presetn(rst_n),
      .psel(psel), .penable(penable), .pwrite(pwrite),
      .paddr(paddr), .pwdata(pwdata), .prdata(prdata),
      .pready(pready), .pslverr(pslverr),
      .llc_enable(llc_enable), .persist(persist), .bufmode(bufmode),
      .lightest_on_qos0(lightest_on_qos0),
      .hit_pulse(hit_pulse), .miss_pulse(miss_pulse)
  );

  // APB3：ENABLE 周期必须伴随 PSEL。否则 wr/rd 译码和总线约定不一致。
  as_apb: assume property (@(posedge clk) disable iff (!rst_n)
      penable |-> psel);

  // 本 CSR 无等待态。pready 掉 0 会让软件模型以为要插 wait，APB 超时。
  a_pready:  assert property (@(posedge clk) disable iff (!rst_n) pready);
  // 从不报 SLVERR。软件把 pslverr 当非法地址，这里误拉高会误伤合法访问。
  a_pslverr: assert property (@(posedge clk) disable iff (!rst_n) !pslverr);

  // 复位 ctrl=32'h1：cache 默认开、WB、normal、QoS 轻载关。和编程模型一致。
  a_rst: assert property (@(posedge clk)
      !rst_n |-> llc_enable && persist == 2'b00 && bufmode == 2'b00 && !lightest_on_qos0);

  // 端口位域必须是 ctrl 的连线切片，不能再打一拍或重编码。
  a_ctrl_bits: assert property (@(posedge clk) disable iff (!rst_n)
      llc_enable == dut.ctrl[0] && persist == dut.ctrl[2:1] &&
      bufmode == dut.ctrl[4:3] && lightest_on_qos0 == dut.ctrl[5]);

  // 写 CTRL 的下一拍 flop 等于当拍 pwdata。少一拍软件回读会看到旧值。
  a_ctrl_wr: assert property (@(posedge clk) disable iff (!rst_n)
      (psel && penable && pwrite && paddr[11:2] == 10'h000)
      |=> dut.ctrl == $past(pwdata));

  localparam logic [31:0] INFO_Q = {
      8'(llc_pkg::SEC_OFF_W), 8'(llc_pkg::LINE_OFF_W),
      8'(llc_pkg::NUM_WAYS), 8'(llc_pkg::NUM_BANKS)
  };

  // INFO 是几何只读。写不进去；读的下一拍必须等于 pkg，不能回到 DEAD_BEEF。
  a_info: assert property (@(posedge clk) disable iff (!rst_n)
      (psel && penable && !pwrite && paddr[11:2] == 10'h002)
      |=> prdata == INFO_Q);

  // 写 CTRL 可达，否则 a_ctrl_wr 的 antecedent 永远假。
  c_wr: cover property (@(posedge clk) disable iff (!rst_n)
      psel && penable && pwrite && paddr[11:2] == 10'h000);
endmodule
