// =============================================================================
// 00b 业务性能：Synopsys AXI VIP Performance Analysis（UG §4.4）
//
// 用 master[0]/slave[0].perf_status：
//   start_performance_monitoring → 激励 → stop → get_perf_metric
// 激励按 00b/00c 缩到 RTL 可跑完：冷扫 / 热复用 / 同 bank / Bypass 对照 /
// 朴素 vs 分块 matmul（每元素独占 256B line）/ 多 ID outstanding。
//
// 运行：make TEST=llc_test_25_perf_suite sim
// JSON：+PERF_JSON=path  （默认 ../build_vip/llc_perf.json）
// =============================================================================

class llc_perf_rec;
  // ---- 声明：窗口标签 -------------------------------------------------------
  string name;
  string ctrl;
  string lab;
  // ---- 声明：事务计数 -------------------------------------------------------
  int    host_rd, host_wr;
  int    ddr_rd, ddr_wr;
  int    ddr_rd_beats, ddr_wr_beats;
  int    page_hit, page_miss;
  real   elapsed_ns;
  // ---- 声明：VIP perf_status（master / slave） ------------------------------
  real   m_avg_rd, m_min_rd, m_max_rd, m_rd_tp;
  real   m_avg_wr, m_min_wr, m_max_wr, m_wr_tp;
  real   s_avg_rd, s_min_rd, s_max_rd, s_rd_tp;
  real   s_avg_wr, s_min_wr, s_max_wr, s_wr_tp;
  string lat_unit, tp_unit;
endclass

class llc_test_25_perf_suite extends llc_base_test;
  `uvm_component_utils(llc_test_25_perf_suite)

  // ---- 声明 -----------------------------------------------------------------
  llc_perf_rec recs[$];
  int          n_host_rd;
  int          n_host_wr;
  string       json_path;

  function new(string n, uvm_component p);
    super.new(n, p);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    // 性能套件比定向长：覆盖父类 20ms
    uvm_top.set_timeout(80ms, 1);
    json_path = "../build_vip/llc_perf.json";
    void'($value$plusargs("PERF_JSON=%s", json_path));
  endfunction

  virtual task test_body();
    apb.set_ctrl(1'b1, llc_pkg::PERSIST_WB, llc_pkg::BUF_NORMAL);
    repeat (8) @(posedge rst_if.clk);

    run_stream_cold("stream_cold_rd_normal", "normal_wb", "00b-cold",
                    48'h0010_0000, 16, 1'b0);
    run_reuse("reuse_rd_normal", "normal_wb", "00b-reuse",
              48'h0020_0000, 8, 1'b0);
    run_same_bank("same_bank_rd_normal", "normal_wb", "00b-samebank",
                  48'h0030_0000, 16, 1'b0);

    apb.set_ctrl(1'b1, llc_pkg::PERSIST_WB, llc_pkg::BUF_BYPASS);
    repeat (8) @(posedge rst_if.clk);
    run_stream_cold("stream_cold_rd_bypass", "bypass", "00b-cold-bypass",
                    48'h0040_0000, 16, 1'b1);
    run_reuse("reuse_rd_bypass", "bypass", "00b-reuse-bypass",
              48'h0050_0000, 8, 1'b1);

    apb.set_ctrl(1'b1, llc_pkg::PERSIST_WB, llc_pkg::BUF_NORMAL);
    repeat (8) @(posedge rst_if.clk);
    run_matmul("matmul_naive_n4", "normal_wb", "00c-lab1-naive",
               48'h0060_0000, 4, 0);
    run_matmul("matmul_blocked_n4", "normal_wb", "00c-lab1-block",
               48'h0090_0000, 4, 2);
    run_ooo("stream_ooo_8id", "normal_wb", "00c-lab5-mshr",
            48'h00C0_0000, 8);
    run_row_hit_sector("row_hit_sector1", "normal_wb", "00b-rowbuf",
                       48'h00D0_0000, 4);

    dump_json();
    `uvm_info("PERF", $sformatf("suite done, %0d cases → %s", recs.size(), json_path), UVM_LOW)
  endtask

  // ---- 冷扫：连续 256B 步进，每笔都是新 line ----
  task run_stream_cold(string name, string ctrl, string lab,
                       logic [47:0] base, int n, bit is_bypass);
    int i;
    bit [31:0] rd;
    begin_win();
    for (i = 0; i < n; i++) begin
      mst.read32(8'h1, base + (i << 8), rd);
      n_host_rd++;
    end
    end_win(name, ctrl, lab);
  endtask

  // ---- 热复用：先铺窗口，再计时扫同一批地址 ----
  task run_reuse(string name, string ctrl, string lab,
                 logic [47:0] base, int n, bit is_bypass);
    int i;
    bit [31:0] rd;
    for (i = 0; i < n; i++) begin
      mst.write32(8'h2, base + (i << 8), 32'hA000_0000 + i);
      mst.read32 (8'h2, base + (i << 8), rd);
    end
    repeat (4) @(posedge rst_if.clk);
    begin_win();
    for (i = 0; i < n; i++) begin
      mst.read32(8'h2, base + (i << 8), rd);
      n_host_rd++;
    end
    end_win(name, ctrl, lab);
  endtask

  // ---- 同 bank：步长 0x400，addr[9:8] 不变 ----
  task run_same_bank(string name, string ctrl, string lab,
                     logic [47:0] base, int n, bit is_bypass);
    int i;
    bit [31:0] rd;
    begin_win();
    for (i = 0; i < n; i++) begin
      mst.read32(8'h3, base + (i << 10), rd);
      n_host_rd++;
    end
    end_win(name, ctrl, lab);
  endtask

  // ---- Lab1：每元素独占 256B line。tile=0 朴素 ijk；tile>0 分块 ----
  task run_matmul(string name, string ctrl, string lab,
                  logic [47:0] base, int n, int tile);
    logic [47:0] ba, bb, bc;
    int i, j, k, ii, jj, kk, i1, j1, k1;
    bit [31:0] rd;
    ba = base;
    bb = base + 48'h0010_0000;
    bc = base + 48'h0020_0000;
    begin_win();
    if (tile <= 0) begin
      for (i = 0; i < n; i++)
        for (j = 0; j < n; j++)
          for (k = 0; k < n; k++) begin
            mst.read32 (8'h4, ba + (((i * n) + k) << 8), rd);
            n_host_rd++;
            mst.read32 (8'h4, bb + (((k * n) + j) << 8), rd);
            n_host_rd++;
            mst.write32(8'h4, bc + (((i * n) + j) << 8), 32'(i * 100 + j));
            n_host_wr++;
          end
    end else begin
      for (ii = 0; ii < n; ii += tile)
        for (jj = 0; jj < n; jj += tile)
          for (kk = 0; kk < n; kk += tile) begin
            i1 = (ii + tile > n) ? n : (ii + tile);
            j1 = (jj + tile > n) ? n : (jj + tile);
            k1 = (kk + tile > n) ? n : (kk + tile);
            for (i = ii; i < i1; i++)
              for (j = jj; j < j1; j++)
                for (k = kk; k < k1; k++) begin
                  mst.read32 (8'h5, ba + (((i * n) + k) << 8), rd);
                  n_host_rd++;
                  mst.read32 (8'h5, bb + (((k * n) + j) << 8), rd);
                  n_host_rd++;
                  mst.write32(8'h5, bc + (((i * n) + j) << 8), 32'(i * 100 + j));
                  n_host_wr++;
                end
          end
    end
    end_win(name, ctrl, lab);
  endtask

  // ---- 同 256B line 的另一扇区：LLC miss fill，DRAM 同行 hit ----
  // 每个 DRAM bank 只预热 1 条 line，避免后写把 open row 换掉。
  task run_row_hit_sector(string name, string ctrl, string lab,
                          logic [47:0] base, int n);
    int i, nb;
    bit [31:0] rd;
    nb = (n > 4) ? 4 : n;
    for (i = 0; i < nb; i++)
      mst.write32(8'h6, base + (i << 8), 32'hD000_0000 + i);
    repeat (4) @(posedge rst_if.clk);
    begin_win();
    for (i = 0; i < nb; i++) begin
      mst.read32(8'h6, base + (i << 8) + 48'h80, rd);
      n_host_rd++;
    end
    end_win(name, ctrl, lab);
  endtask

  // ---- Lab5：8 个不同 ID 同时 outstanding ----
  task run_ooo(string name, string ctrl, string lab,
               logic [47:0] base, int n);
    svt_axi_master_transaction reqs[];
    bit [31:0] rd;
    int i;
    reqs = new[n];
    begin_win();
    for (i = 0; i < n; i++)
      mst.post_read32(8'(i + 1), base + (i << 8), reqs[i]);
    for (i = 0; i < n; i++) begin
      mst.collect(reqs[i], rd);
      n_host_rd++;
    end
    end_win(name, ctrl, lab);
  endtask

  // ---- VIP start / stop + 记分板快照 ----
  int  snap_ddr_rd, snap_ddr_wr, snap_rd_beats, snap_wr_beats;
  int  snap_phit, snap_pmiss;
  real t0;

  task begin_win();
    n_host_rd = 0;
    n_host_wr = 0;
    snap_ddr_rd    = env.scb.ddr_rd_cnt;
    snap_ddr_wr    = env.scb.ddr_wr_cnt;
    snap_rd_beats  = env.scb.ddr_rd_beats;
    snap_wr_beats  = env.scb.ddr_wr_beats;
    snap_phit      = ddr_tm.page_hit;
    snap_pmiss     = ddr_tm.page_miss;
    repeat (2) @(posedge rst_if.clk);
    ddr_tm.idle_buses();
    if (!env.axi_sys.master[0].perf_status.start_performance_monitoring())
      `uvm_warning("PERF", "master start_performance_monitoring returned 0")
    if (!env.axi_sys.slave[0].perf_status.start_performance_monitoring())
      `uvm_warning("PERF", "slave start_performance_monitoring returned 0")
    t0 = $realtime;
  endtask

  task end_win(string name, string ctrl, string lab);
    llc_perf_rec r;
    real t1;
    int  midx, sidx;
    svt_axi_transaction dummy[$];
    repeat (4) @(posedge rst_if.clk);
    t1 = $realtime;
    void'(env.axi_sys.master[0].perf_status.stop_performance_monitoring());
    void'(env.axi_sys.slave[0].perf_status.stop_performance_monitoring());
    repeat (2) @(posedge rst_if.clk);

    r = new;
    r.name        = name;
    r.ctrl        = ctrl;
    r.lab         = lab;
    r.host_rd     = n_host_rd;
    r.host_wr     = n_host_wr;
    r.ddr_rd      = env.scb.ddr_rd_cnt - snap_ddr_rd;
    r.ddr_wr      = env.scb.ddr_wr_cnt - snap_ddr_wr;
    r.ddr_rd_beats = env.scb.ddr_rd_beats - snap_rd_beats;
    r.ddr_wr_beats = env.scb.ddr_wr_beats - snap_wr_beats;
    r.page_hit     = ddr_tm.page_hit  - snap_phit;
    r.page_miss    = ddr_tm.page_miss - snap_pmiss;
    // $realtime 在 1ns/1ps 下常按 precision 返回 ps；VIP 延迟单位是 ns
    r.elapsed_ns  = (t1 - t0) / 1000.0;
    r.lat_unit    = env.axi_sys.master[0].perf_status.get_unit_for_latency_metrics();
    r.tp_unit     = env.axi_sys.master[0].perf_status.get_unit_for_throughput_metrics();
    if (r.lat_unit == "") r.lat_unit = "ns";
    if (r.tp_unit == "")  r.tp_unit  = "MB/s";

    midx = env.axi_sys.master[0].perf_status.get_num_completed_performance_monitoring_intervals() - 1;
    sidx = env.axi_sys.slave[0].perf_status.get_num_completed_performance_monitoring_intervals() - 1;
    if (midx < 0) midx = 0;
    if (sidx < 0) sidx = 0;

    if (r.host_rd > 0) begin
      r.m_avg_rd = env.axi_sys.master[0].perf_status.get_perf_metric(
          svt_axi_port_perf_status::AVG_READ_LATENCY, dummy, 0, midx);
      r.m_min_rd = env.axi_sys.master[0].perf_status.get_perf_metric(
          svt_axi_port_perf_status::MIN_READ_LATENCY, dummy, 0, midx);
      r.m_max_rd = env.axi_sys.master[0].perf_status.get_perf_metric(
          svt_axi_port_perf_status::MAX_READ_LATENCY, dummy, 0, midx);
      r.m_rd_tp  = env.axi_sys.master[0].perf_status.get_perf_metric(
          svt_axi_port_perf_status::READ_THROUGHPUT, dummy, 0, midx);
    end
    if (r.host_wr > 0) begin
      r.m_avg_wr = env.axi_sys.master[0].perf_status.get_perf_metric(
          svt_axi_port_perf_status::AVG_WRITE_LATENCY, dummy, 0, midx);
      r.m_min_wr = env.axi_sys.master[0].perf_status.get_perf_metric(
          svt_axi_port_perf_status::MIN_WRITE_LATENCY, dummy, 0, midx);
      r.m_max_wr = env.axi_sys.master[0].perf_status.get_perf_metric(
          svt_axi_port_perf_status::MAX_WRITE_LATENCY, dummy, 0, midx);
      r.m_wr_tp  = env.axi_sys.master[0].perf_status.get_perf_metric(
          svt_axi_port_perf_status::WRITE_THROUGHPUT, dummy, 0, midx);
    end
    if (r.ddr_rd > 0) begin
      r.s_avg_rd = env.axi_sys.slave[0].perf_status.get_perf_metric(
          svt_axi_port_perf_status::AVG_READ_LATENCY, dummy, 0, sidx);
      r.s_min_rd = env.axi_sys.slave[0].perf_status.get_perf_metric(
          svt_axi_port_perf_status::MIN_READ_LATENCY, dummy, 0, sidx);
      r.s_max_rd = env.axi_sys.slave[0].perf_status.get_perf_metric(
          svt_axi_port_perf_status::MAX_READ_LATENCY, dummy, 0, sidx);
      r.s_rd_tp  = env.axi_sys.slave[0].perf_status.get_perf_metric(
          svt_axi_port_perf_status::READ_THROUGHPUT, dummy, 0, sidx);
    end
    if (r.ddr_wr > 0) begin
      r.s_avg_wr = env.axi_sys.slave[0].perf_status.get_perf_metric(
          svt_axi_port_perf_status::AVG_WRITE_LATENCY, dummy, 0, sidx);
      r.s_min_wr = env.axi_sys.slave[0].perf_status.get_perf_metric(
          svt_axi_port_perf_status::MIN_WRITE_LATENCY, dummy, 0, sidx);
      r.s_max_wr = env.axi_sys.slave[0].perf_status.get_perf_metric(
          svt_axi_port_perf_status::MAX_WRITE_LATENCY, dummy, 0, sidx);
      r.s_wr_tp  = env.axi_sys.slave[0].perf_status.get_perf_metric(
          svt_axi_port_perf_status::WRITE_THROUGHPUT, dummy, 0, sidx);
    end

    recs.push_back(r);
    `uvm_info("PERF_REC", $sformatf(
        "name=%s ctrl=%s lab=%s host_rd=%0d host_wr=%0d ddr_rd=%0d ddr_wr=%0d ddr_rdb=%0d ddr_wrb=%0d page_hit=%0d page_miss=%0d elapsed_ns=%.3f m_avg_rd=%.3f m_min_rd=%.3f m_max_rd=%.3f m_rd_tp=%.6f m_avg_wr=%.3f m_wr_tp=%.6f s_avg_rd=%.3f s_rd_tp=%.6f unit_lat=%s unit_tp=%s",
        r.name, r.ctrl, r.lab, r.host_rd, r.host_wr, r.ddr_rd, r.ddr_wr,
        r.ddr_rd_beats, r.ddr_wr_beats, r.page_hit, r.page_miss, r.elapsed_ns,
        r.m_avg_rd, r.m_min_rd, r.m_max_rd, r.m_rd_tp,
        r.m_avg_wr, r.m_wr_tp, r.s_avg_rd, r.s_rd_tp,
        r.lat_unit, r.tp_unit), UVM_LOW)
  endtask

  function void dump_json();
    integer fd;
    llc_perf_rec r;
    int i;
    fd = $fopen(json_path, "w");
    if (fd == 0) begin
      `uvm_error("PERF", $sformatf("cannot write %s", json_path))
      return;
    end
    $fwrite(fd, "{\n");
    $fwrite(fd, "  \"clk_hz\": 500000000,\n");
    $fwrite(fd, "  \"clk_ns\": 2.0,\n");
    $fwrite(fd, "  \"vip\": \"svt_axi_port_perf_status\",\n");
    $fwrite(fd, "  \"note\": \"RTL 500MHz, AXI slave + llc_ddr_timing row-buffer (page=256B)\",\n");
    $fwrite(fd, "  \"ddr_timing\": \"%s\",\n", ddr_tm.snap_s());
    $fwrite(fd, "  \"cases\": [\n");
    for (i = 0; i < recs.size(); i++) begin
      r = recs[i];
      $fwrite(fd, "    {\n");
      $fwrite(fd, "      \"name\": \"%s\",\n", r.name);
      $fwrite(fd, "      \"ctrl\": \"%s\",\n", r.ctrl);
      $fwrite(fd, "      \"lab\": \"%s\",\n", r.lab);
      $fwrite(fd, "      \"host_rd\": %0d,\n", r.host_rd);
      $fwrite(fd, "      \"host_wr\": %0d,\n", r.host_wr);
      $fwrite(fd, "      \"ddr_rd\": %0d,\n", r.ddr_rd);
      $fwrite(fd, "      \"ddr_wr\": %0d,\n", r.ddr_wr);
      $fwrite(fd, "      \"ddr_rd_beats\": %0d,\n", r.ddr_rd_beats);
      $fwrite(fd, "      \"ddr_wr_beats\": %0d,\n", r.ddr_wr_beats);
      $fwrite(fd, "      \"page_hit\": %0d,\n", r.page_hit);
      $fwrite(fd, "      \"page_miss\": %0d,\n", r.page_miss);
      $fwrite(fd, "      \"elapsed_ns\": %.3f,\n", r.elapsed_ns);
      $fwrite(fd, "      \"lat_unit\": \"%s\",\n", r.lat_unit);
      $fwrite(fd, "      \"tp_unit\": \"%s\",\n", r.tp_unit);
      $fwrite(fd, "      \"mst\": {\"avg_rd\": %.6f, \"min_rd\": %.6f, \"max_rd\": %.6f, \"rd_tp\": %.8f, \"avg_wr\": %.6f, \"min_wr\": %.6f, \"max_wr\": %.6f, \"wr_tp\": %.8f},\n",
              r.m_avg_rd, r.m_min_rd, r.m_max_rd, r.m_rd_tp,
              r.m_avg_wr, r.m_min_wr, r.m_max_wr, r.m_wr_tp);
      $fwrite(fd, "      \"slv\": {\"avg_rd\": %.6f, \"min_rd\": %.6f, \"max_rd\": %.6f, \"rd_tp\": %.8f, \"avg_wr\": %.6f, \"min_wr\": %.6f, \"max_wr\": %.6f, \"wr_tp\": %.8f}\n",
              r.s_avg_rd, r.s_min_rd, r.s_max_rd, r.s_rd_tp,
              r.s_avg_wr, r.s_min_wr, r.s_max_wr, r.s_wr_tp);
      $fwrite(fd, "    }%s\n", (i == recs.size() - 1) ? "" : ",");
    end
    $fwrite(fd, "  ]\n}\n");
    $fclose(fd);
  endfunction
endclass
