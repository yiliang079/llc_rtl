// -----------------------------------------------------------------------------
// llc_ddr_timing.sv
//
// 作用
//   在现有 AXI VIP slave 口上补一层「假 DRAM」时序，用来量 LLC 的
//   「256B line 吃 row-buffer」。不是 Synopsys Memory VIP，也不走 JEDEC
//   命令总线：DUT 后端仍是 AXI，本类只改 slave 事务的 rvalid/bvalid 延迟。
//
// 为什么不直接用 VIP 存储器
//   svt_axi_slave_memory_sequence 按地址读写，没有 bank、没有打开的 row，
//   每笔延迟差不多。那样证不出「同行再访问便宜、换行要重开」。
//
// 接到 TB 的路径
//   llc_base_test 建一个本对象，fork run_clk()，再 start
//   llc_ddr_timing_mem_seq。后者继承 VIP 存储器：数据仍从 mem 来，
//   randomize 之后调用 apply_xact() 改延迟。
//
// 地址怎么拆（默认 page=256B、4 bank）
//
//   [47 : 10]  row     开行单位。256B 对齐后，一条 LLC line = 一行
//   [9  :  8]  bank    与 LLC 交错相同，连续 256B 打进四家店
//   [7  :  0]  column  行内偏移。sector0/sector1 只差 bit7 → 一定同行
//
//   page 改成 2048 时：column=[10:0]，bank=[12:11]，row=[47:13]。
//   那时连续 8 条 256B line 共享一行，冷扫也会 page hit。
//
// 三句话时序（单位：DUT clk，默认 2 ns）
//   同行     ：row 已打开 → 只付 CL，拍与拍之间 tCCD
//   换行     ：同 bank 另一 row → 先 PRE(tRP) 再 ACT(tRCD) 再 CL；bank 串行
//   换 bank  ：ACT 之间只隔 tRRD，两家店可以同时开门
//
// 这不是完整 JEDEC：没有 tFAW、refresh、ODT、训练。够用来对照
// 「同 line 两扇区」和「错 bank 并行」。
// -----------------------------------------------------------------------------
class llc_ddr_timing extends uvm_object;
  `uvm_object_utils(llc_ddr_timing)

  // ---- 开关与几何 ----------------------------------------------------------
  // enabled：+DDR_TIMING=0 关掉，apply_xact 直接返回，slave 恢复 VIP 默认延迟
  bit enabled = 1;
  // page_bytes：一行有多大。默认 256 = LLC line，两个 sector 同行
  int page_bytes = 256;
  // num_banks：独立 open-row 的家数。默认 4，bank 位紧挨 page
  int num_banks  = 4;

  // ---- JEDEC 风格参数（时钟数，不是 ns） ------------------------------------
  // tRCD：ACT → 第一条 RD/WR。page miss 比 hit 多付的就是它
  int tRCD = 8;
  // tRP ：PRE 关掉旧行之后，多久才能再 ACT
  int tRP  = 8;
  // tRAS：ACT 之后至少这么久才能 PRE。写进 bank_free，防止行开太短
  int tRAS = 16;
  // tRRD：不同 bank 两次 ACT 的最小间隔（命令总线）。换 bank 并行靠它，不是靠 tRCD
  int tRRD = 4;
  // tCCD：数据拍间距。4-beat fill 在第一拍之后每拍再等这个
  int tCCD = 2;
  // tCL / tCWL：RD/WR 命令到第一拍数据（读）或写延迟（写）
  int tCL  = 8;
  int tCWL = 6;
  // tRTP：读完到可以 PRE。更新 bank_free，避免读未完就换行
  int tRTP = 4;
  // max_delay：写进 VIP rvalid_delay 的上限。须 ≤ SVT_AXI_MAX_RVALID_DELAY
  // （本仓 llc_tb_defines.svh 已抬到 256；VIP 默认 16 会卡死 tRP+tRCD+CL）
  int max_delay = 256;

  // ---- 运行时状态：绝对时钟（run_clk 每 posedge +1） -------------------------
  // cyc：墙钟。schedule() 用它把「DRAM 绝对时刻」换成「相对现在的延迟」
  int cyc;
  // row_open[b] / open_row[b]：bank b 当前是否开着、开的是哪一行
  bit     row_open[];
  longint open_row[];
  // bank_free[b]：bank b 最早能再发 ACT/PRE 的时刻（tRAS / tRTP 的较大者）
  int     bank_free[];
  // act_bus_free：下一次 ACT 最早时刻（全局 tRRD）
  int     act_bus_free;
  // data_bus_free：下一次第一拍数据最早时刻（DQ 共享，拍与拍 tCCD）
  int     data_bus_free;

  // ---- 计数：给性能 JSON / UVM_INFO -----------------------------------------
  int page_hit;
  int page_miss;
  int n_rd;
  int n_wr;
  int last_hit;       // 上一笔是不是同行
  int last_first_ck;  // 上一笔第一拍相对 cyc 的延迟
  int last_bank;
  longint last_row;

  function new(string name="llc_ddr_timing");
    super.new(name);
  endfunction

  // plusarg 覆盖默认几何和几个关键 timing，再按 num_banks 分配数组。
  // 必须在 run_clk / apply 之前调一次（llc_base_test.build_phase）。
  function void configure();
    int v;
    if ($value$plusargs("DDR_TIMING=%d", v)) enabled = (v != 0);
    void'($value$plusargs("DDR_PAGE_BYTES=%d", page_bytes));
    void'($value$plusargs("DDR_NUM_BANKS=%d", num_banks));
    void'($value$plusargs("DDR_TRCD=%d", tRCD));
    void'($value$plusargs("DDR_TRP=%d", tRP));
    void'($value$plusargs("DDR_TCL=%d", tCL));
    void'($value$plusargs("DDR_TCCD=%d", tCCD));
    if (page_bytes < 256) page_bytes = 256;
    if (num_banks < 1) num_banks = 1;
    row_open  = new[num_banks];
    open_row  = new[num_banks];
    bank_free = new[num_banks];
    `uvm_info("DDR_TM", $sformatf(
        "enabled=%0d page=%0dB banks=%0d tRCD=%0d tRP=%0d tRAS=%0d tRRD=%0d CL=%0d CWL=%0d tCCD=%0d",
        enabled, page_bytes, num_banks, tRCD, tRP, tRAS, tRRD, tCL, tCWL, tCCD), UVM_LOW)
  endfunction

  // 跟 DUT 同一拍走。不用 $realtime：timescale / UVM 打印单位容易偏 1000×。
  task run_clk(virtual llc_rst_if vif);
    forever @(posedge vif.clk) cyc++;
  endtask

  // 性能套件每个测量窗口开始时调用。
  // 上一 case 的 DQ/命令占用按墙钟早结束了，但模型里的 *_free 可能还停在旧 cyc；
  // 若不拉回「现在」，后一个窗口的第一笔会被虚假的总线忙碌拉长。
  // 故意不动 row_open：sector1 测同行时，要靠窗口外预热留下的开行。
  function void idle_buses();
    act_bus_free  = cyc;
    data_bus_free = cyc;
  endfunction

  // PA → (bank, row)。column 不单独返回：只影响「是否同行」，
  // 同行判定看 row 号，不看扇区内偏移。
  function void decode(logic [47:0] addr, output int bank, output longint row);
    int page_w, bank_w;
    page_w = $clog2(page_bytes);
    bank_w = (num_banks <= 1) ? 0 : $clog2(num_banks);
    if (bank_w == 0)
      bank = 0;
    else
      // num_banks 假定 2 的幂；非 2 的幂时掩码会折到低位
      bank = int'((addr >> page_w) & (num_banks - 1));
    row = addr >> (page_w + bank_w);
  endfunction

  function int max2(int a, int b);
    return (a > b) ? a : b;
  endfunction

  // VIP is_valid 会拒掉超出 SVT_AXI_MAX_RVALID_DELAY 的值（曾用 16 炸过 24）
  function int clamp_delay(int d);
    if (d < 0) return 0;
    if (d > max_delay) return max_delay;
    return d;
  endfunction

  // 核心：按当前 open-row / 总线状态，算出第一拍相对「现在」多少拍，
  // 并推进该 bank 和下一次 ACT/DQ 的空闲时刻。
  //
  // t_cmd  ：能发本笔命令的时刻（hit=现在；miss=等 bank + 可选 PRE + tRRD）
  // t_cas  ：能发 RD/WR 的时刻（hit=t_cmd；miss=ACT 后再等 tRCD）
  // t_data0：第一拍数据上 DQ 的时刻（再和 data_bus_free 取大，加 CL/CWL）
  //
  // 返回值给 apply_xact 填 rvalid_delay[0]（相对 AR 握手）。
  function int schedule(logic [47:0] addr, int nbeats, bit is_write);
    int bank, t_cmd, t_cas, t_data0, cas;
    longint row;
    bit hit;

    if (nbeats < 1) nbeats = 1;
    decode(addr, bank, row);
    last_bank = bank;
    last_row  = row;
    t_cmd = cyc;
    cas = is_write ? tCWL : tCL;

    hit = row_open[bank] && (open_row[bank] == row);
    if (hit) begin
      // 行已在 buffer 里，不必 PRE/ACT
      page_hit++;
      last_hit = 1;
      t_cas = t_cmd;
    end else begin
      page_miss++;
      last_hit = 0;
      // 等本 bank 做完上一笔的 tRAS/tRTP
      t_cmd = max2(t_cmd, bank_free[bank]);
      // 已有别的行开着：先 PRE，再等 tRP
      if (row_open[bank])
        t_cmd += tRP;
      // 不同 bank 的 ACT 也要隔 tRRD（命令总线）
      t_cmd = max2(t_cmd, act_bus_free);
      act_bus_free = t_cmd + tRRD;
      t_cas = t_cmd + tRCD;
      row_open[bank] = 1;
      open_row[bank] = row;
      bank_free[bank] = t_cmd + tRAS;
    end

    // DQ 一次只能服务一个 burst 的拍
    t_data0 = max2(t_cas + cas, data_bus_free);
    last_first_ck = clamp_delay(t_data0 - cyc);
    data_bus_free = t_data0 + nbeats * tCCD;
    // 读/写拍走完之后还要 tRTP 才能关行
    bank_free[bank] = max2(bank_free[bank], t_data0 + (nbeats - 1) * tCCD + tRTP);

    if (is_write) n_wr++; else n_rd++;
    return last_first_ck;
  endfunction

  // 把 schedule() 的结果写进 VIP slave 事务。必须在 randomize 之后：
  // 存储器 sequence 会先随机 rvalid_delay，这里覆盖。
  //
  // 读：第一拍相对 AR 握手；后续拍相对上一拍握手，间距 tCCD。
  // 写：BVALID 相对最后一拍 W 握手。hit 只留 CWL；miss 把 PRE+ACT 也算进 B。
  //     写延迟是近似（W 数据可能已经在飞），对 LLC 来说 fill 是读、WB 才是写。
  function void apply_xact(svt_axi_transaction xact);
    int n, first, i;
    bit is_wr;

    if (!enabled || xact == null) return;
    is_wr = (xact.transmitted_channel == svt_axi_transaction::WRITE);
    n = xact.burst_length;
    if (n < 1) n = 1;
    first = schedule(xact.addr, n, is_wr);

    if (!is_wr) begin
      xact.reference_event_for_first_rvalid_delay = svt_axi_transaction::READ_ADDR_HANDSHAKE;
      xact.reference_event_for_next_rvalid_delay  = svt_axi_transaction::PREV_READ_HANDSHAKE;
      if (xact.rvalid_delay.size() != n)
        xact.rvalid_delay = new[n];
      xact.rvalid_delay[0] = first;
      for (i = 1; i < n; i++)
        xact.rvalid_delay[i] = tCCD;
    end else begin
      xact.reference_event_for_bvalid_delay = svt_axi_transaction::LAST_DATA_HANDSHAKE;
      xact.bvalid_delay = last_hit ? tCWL : clamp_delay(tRP + tRCD + tCWL);
    end

    `uvm_info("DDR_TM", $sformatf("%s addr=%h bank=%0d row=%0h %s first=%0dck beats=%0d",
              is_wr ? "WR" : "RD", xact.addr, last_bank, last_row,
              last_hit ? "HIT" : "MISS", first, n), UVM_HIGH)
  endfunction

  // 累计值，给 llc_perf.json 的 ddr_timing 字段；窗口增量在 test 里自己做差。
  function string snap_s();
    int tot;
    tot = page_hit + page_miss;
    return $sformatf("hit=%0d miss=%0d rate=%0d%% rd=%0d wr=%0d",
                     page_hit, page_miss,
                     (tot == 0) ? 0 : (page_hit * 100 / tot),
                     n_rd, n_wr);
  endfunction
endclass
