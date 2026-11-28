// =============================================================================
// FPV04  llc_atomic_alu  — AXI5 整数原子 ALU
// =============================================================================
// 模块功能
//   按 addr/size 从 256b beat 里抽出 32/64b 域，做 ATOP（ADD/CLR/EOR/SET/
//   SWAP/CMP 以及 min/max）。old_data 回读原值，new_data 写回。fp_en 时
//   走 llc_fp32_alu。LLC 原子路径（仿真 test 05/12）的数据正确性压在这里。
//
// 为什么 formal
//   纯组合函数：漏改相邻 32b lane、ATOP=NONE 仍改数、ADD 用错操作数，
//   都是典型「仿真偶发、formal 一拍证伪」的洞。几何缩到 size=2、对齐、
//   !fp_en；FP32 在 TCL 里 stopat，舍入/NaN 留给仿真。
// =============================================================================
module llc_atomic_alu_fpv (
    input  logic         clk,
    input  logic         rst_n,
    input  logic [255:0] mem_data,
    input  logic [255:0] op_data,
    input  logic [47:0]  addr,
    input  logic [2:0]   size,
    input  logic [5:0]   atop,
    input  logic         fp_en,
    input  logic [1:0]   fp_op
);
  logic [255:0] new_data, old_data;
  logic         cmp_pass;

  llc_atomic_alu dut (
      .mem_data(mem_data), .op_data(op_data), .addr(addr),
      .size(size), .atop(atop), .fp_en(fp_en), .fp_op(fp_op),
      .new_data(new_data), .old_data(old_data), .cmp_pass(cmp_pass)
  );

  logic [2:0]  word_off;
  logic [31:0] m32, o32;
  // 与 DUT 相同的 32b lane 选择，只给下面的参考表达式用。
  assign word_off = addr[4:2];
  assign m32      = mem_data[32*word_off +: 32];
  assign o32      = op_data [32*word_off +: 32];

  // 关掉 FP 锥：否则 stopat 后的 fp_y 是自由符号，整数断言会被它污染。
  as_no_fp: assume property (@(posedge clk) disable iff (!rst_n) !fp_en);
  // 只证 32b 域（AXI size=2）。64b lane / CMP 打包是下一阶段。
  as_sz32:  assume property (@(posedge clk) disable iff (!rst_n) size == 3'd2);
  // 32b 必须 4B 对齐，否则 word_off 和 DUT 内部抽出的域会对不齐。
  as_align: assume property (@(posedge clk) disable iff (!rst_n) addr[1:0] == 2'b00);

  // old_data 必须是原 beat。原子回读若被改成 new，主机看到的不是 RMW 前值。
  a_old: assert property (@(posedge clk) disable iff (!rst_n)
      old_data == mem_data);

  // ATOP_NONE（atop[5:4]==00）不得改任何 bit。误进 STORE/LOAD 分支会脏写。
  a_nop: assert property (@(posedge clk) disable iff (!rst_n)
      (atop[5:4] == 2'b00) |-> new_data == mem_data);

  // LOAD+ADD：本 32b lane 必须是 mem+op。编码 6'b100000 = ATOP_LOAD|ATOP_ADD。
  a_add: assert property (@(posedge clk) disable iff (!rst_n)
      (atop == 6'b100000) |-> new_data[32*word_off +: 32] == (m32 + o32));

  // LOAD+CLR：lane = mem & ~op。CLR 和 AND 写反是常见 ATOP 实现错。
  a_clr: assert property (@(posedge clk) disable iff (!rst_n)
      (atop == 6'b100001) |-> new_data[32*word_off +: 32] == (m32 & ~o32));

  // LOAD+EOR：异或。和 SET 共用 opc 低 3 bit，译码错会并进 OR。
  a_eor: assert property (@(posedge clk) disable iff (!rst_n)
      (atop == 6'b100010) |-> new_data[32*word_off +: 32] == (m32 ^ o32));

  // LOAD+SET：lane = mem | op。
  a_set: assert property (@(posedge clk) disable iff (!rst_n)
      (atop == 6'b100011) |-> new_data[32*word_off +: 32] == (m32 | o32));

  // ATOP_SWAP：本 lane 换成 op，不是 mem。SWAP 若走 ALU case 会变成 ADD 等。
  a_swap: assert property (@(posedge clk) disable iff (!rst_n)
      (atop == 6'b110000) |-> new_data[32*word_off +: 32] == o32);

  // 操作 lane0 以外时，beat[31:0] 必须原样。漏清其它 lane 是 256b 原子的典型洞。
  a_lane: assert property (@(posedge clk) disable iff (!rst_n)
      (atop == 6'b100000 && word_off != 3'd0) |-> new_data[31:0] == mem_data[31:0]);

  // ADD 可达，避免 atop 被 assume 卡死在 NONE。
  c_add: cover property (@(posedge clk) disable iff (!rst_n) atop == 6'b100000);
endmodule
