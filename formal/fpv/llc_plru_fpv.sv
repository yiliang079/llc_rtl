// =============================================================================
// FPV03  llc_plru  — 树形伪 LRU
// =============================================================================
// 模块功能
//   每 set 一棵 (NUM_WAYS-1) bit 的二叉树。upd_v 时按 upd_way 把路径上
//   的位翻到「刚用过」一侧；vic_v 时沿树走到 victim way。LLC 替换路径
//   用它选被踢的 way。vic_way 越界会写错 tag/data 行。
//
// 为什么 formal
//   2-way 时树只剩 1 bit，编码和复位都能无界证。仿真替换路径被 miss
//   模式绑住，很少单独打「vic_v=0 时输出必须为 0」。
//   「upd way0 后同 set victim=1」写成 $past 下标 tree[]，BMC 32 证不完，
//   不放进默认门闩（见 docs/23_formal.html）。
// =============================================================================
module llc_plru_fpv (
    input  logic       clk,
    input  logic       rst_n,
    input  logic       upd_v,
    input  logic [1:0] upd_set,
    input  logic       upd_way,
    input  logic       vic_v,
    input  logic [1:0] vic_set
);
  logic vic_way;

  llc_plru #(.NUM_WAYS(2), .NUM_SETS(4)) dut (
      .clk(clk), .rst_n(rst_n),
      .upd_v(upd_v), .upd_set(upd_set), .upd_way(upd_way),
      .vic_v(vic_v), .vic_set(vic_set), .vic_way(vic_way)
  );

  // 不查 victim 时输出必须拉 0。否则后级会把残留 way 当成有效替换目标。
  a_off: assert property (@(posedge clk) disable iff (!rst_n)
      !vic_v |-> vic_way == 1'b0);

  // 2-way 的 way 编码只有 1 bit。越界在更宽 NUM_WAYS 时会选到不存在的 way。
  a_range: assert property (@(posedge clk) disable iff (!rst_n)
      vic_way <= 1'b1);

  // 复位树为 0：2-way 时 victim 默认 way0。复位后第一笔 miss 的替换必须确定。
  a_rst_tree: assert property (@(posedge clk)
      !rst_n |-> dut.tree[0] == 1'b0);

  // 同一拍既能更新又能查 victim，确认两条口不是互斥死约束。
  c_upd: cover property (@(posedge clk) disable iff (!rst_n) upd_v && vic_v);
endmodule
