// =============================================================================
// FPV06  llc_pkg 地址辅助（PIPT）
// =============================================================================
// 模块功能
//   sector_align / line_align 清低位；crosses_sector / crosses_line 判断
//   一次访问是否跨 128B / 256B 边界；addr_sec_beat / addr_sector 取 beat
//   和扇区号。这些函数是 cross_split、bank 译码、文档 04 的同一套几何。
//
// 为什么 formal
//   纯组合。对齐少清一位、跨界漏判，会在「地址卡在 0x7F + size≥1」这种
//   边沿上把一次访问拆错或拆漏。仿真按 case 打几个地址；formal 对 48b
//   任意 a（size≤5）证已知边沿。clk 只为了和其它 unit 共用同一套 JG 脚本。
// =============================================================================
module llc_addr_fpv (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [47:0] a,
    input  logic [2:0]  size
);
  import llc_pkg::*;

  logic [47:0] sa, la;
  logic        xs, xl;

  assign sa = sector_align(a);
  assign la = line_align(a);
  assign xs = crosses_sector(a, size);
  assign xl = crosses_line(a, size);

  // 与 split 同一窗口：size≤5（32B）。更大的跨界公式仍对，但不在本套件。
  as_size: assume property (@(posedge clk) disable iff (!rst_n) size <= 3'd5);

  // 扇区对齐：低 7 位清零，高位不动。少清一位会把同一扇区映射成两个 set。
  a_sec0: assert property (@(posedge clk) disable iff (!rst_n)
      sa[6:0] == 7'b0 && sa[47:7] == a[47:7]);

  // 行对齐：低 8 位清零。和 LINE_OFF_W=8 / 256B 文档一致。
  a_line0: assert property (@(posedge clk) disable iff (!rst_n)
      la[7:0] == 8'b0 && la[47:8] == a[47:8]);

  // 扇区内 beat = addr[6:5]（128B / 32B = 4 beat）。译码错会写错 data 行。
  a_sec_beat: assert property (@(posedge clk) disable iff (!rst_n)
      addr_sec_beat(a) == a[6:5]);

  // 扇区号 = addr[7]（256B line 里两扇区）。和 cross_split 的 a[7] 切分一致。
  a_sector: assert property (@(posedge clk) disable iff (!rst_n)
      addr_sector(a) == a[7]);

  // 扇区最后一字节再访问 ≥2B，必须判跨扇区。漏判会当单次 op 写到下一扇区。
  a_cross_known: assert property (@(posedge clk) disable iff (!rst_n)
      (a[6:0] == 7'h7F && size >= 3'd1) |-> xs);

  // 扇区起点、跨度 ≤128B，不跨该扇区。误判会把合法单次访问拆成两次。
  a_no_cross: assert property (@(posedge clk) disable iff (!rst_n)
      (a[6:0] == 7'h00 && size <= 3'd7) |-> !xs);

  // 行最后一字节再访问 ≥2B，必须判跨行。漏判原子跨行就不会走 SLVERR。
  a_line_known: assert property (@(posedge clk) disable iff (!rst_n)
      (a[7:0] == 8'hFF && size >= 3'd1) |-> xl);

  // 跨扇区可达，避免 as_size 把 xs 证成恒假。
  c_xs: cover property (@(posedge clk) disable iff (!rst_n) xs);
endmodule
