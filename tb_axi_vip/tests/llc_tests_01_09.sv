// =============================================================================
// llc_tests_01_09.sv
//
// HTML §1 定向测试：每个 class = 1 个验证点。运行：+UVM_TESTNAME=<class 名>
// 本文件只写 test_body()；env / sequence 由 llc_base_test 建好。
//
//   01  llc_test_01_csr_info         APB INFO 几何只读
//   02  llc_test_02_wr_rd_miss_hit   写缺失 fill + 读命中
//   03  llc_test_03_sector1_fill     sector1 单独 fill
//   04  llc_test_04_sector0_intact   sector1 fill 不冲掉 sector0
//   05  llc_test_05_atomic_add       整数 AtomicAdd
//   06  llc_test_06_fp32_add         USER 编码 FP32 add
//   07  llc_test_07_bank_interleave  连续 line 打进不同 bank
//   08  llc_test_08_burst_256b       全宽 256b 突发
//   09  llc_test_09_lightest         USER[0] / QoS0 轻填充
// =============================================================================

// -----------------------------------------------------------------------------
// Case 01  CSR INFO
// 验证点：APB 只读 INFO@0x08 = {SEC_OFF_W, LINE_OFF_W, NUM_WAYS, NUM_BANKS}
// -----------------------------------------------------------------------------
class llc_test_01_csr_info extends llc_base_test;
  `uvm_component_utils(llc_test_01_csr_info)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    bit [31:0] info;
    apb.rd(12'h008, info);
    if (info[7:0]   !== llc_pkg::NUM_BANKS)  `uvm_error("VP01", $sformatf("NUM_BANKS got %0d", info[7:0]))
    if (info[15:8]  !== llc_pkg::NUM_WAYS)   `uvm_error("VP01", $sformatf("NUM_WAYS got %0d", info[15:8]))
    if (info[23:16] !== llc_pkg::LINE_OFF_W) `uvm_error("VP01", $sformatf("LINE_OFF_W got %0d", info[23:16]))
    if (info[31:24] !== llc_pkg::SEC_OFF_W)  `uvm_error("VP01", $sformatf("SEC_OFF_W got %0d", info[31:24]))
    if (info[7:0] === llc_pkg::NUM_BANKS &&
        info[15:8] === llc_pkg::NUM_WAYS &&
        info[23:16] === llc_pkg::LINE_OFF_W &&
        info[31:24] === llc_pkg::SEC_OFF_W)
      `uvm_info("VP01", $sformatf("INFO=%08h PASS", info), UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// Case 02  WR/RD 0x1000
// 验证点：写缺失触发 128B sector fill，随后读命中返回写入值
// -----------------------------------------------------------------------------
class llc_test_02_wr_rd_miss_hit extends llc_base_test;
  `uvm_component_utils(llc_test_02_wr_rd_miss_hit)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    bit [31:0] rd;
    int fills_before;
    fills_before = env.scb.ddr_rd_cnt;
    mst.write32(8'h1, 48'h0000_1000, 32'hA5A5_1234);
    mst.read32 (8'h1, 48'h0000_1000, rd);
    if (rd !== 32'hA5A5_1234)
      `uvm_error("VP02", $sformatf("got %08h", rd))
    if (env.scb.ddr_rd_cnt <= fills_before)
      `uvm_error("VP02", "write-miss did not issue DDR fill")
    `uvm_info("VP02", "write-miss fill + read-hit PASS", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// Case 03  sector1 @ 0x1080
// 验证点：同一 256B line 的另一 128B sector 按需填充（不整行替换）
// -----------------------------------------------------------------------------
class llc_test_03_sector1_fill extends llc_base_test;
  `uvm_component_utils(llc_test_03_sector1_fill)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    bit [31:0] rd;
    mst.write32(8'h2, 48'h0000_1000, 32'h1111_0000); // sector 0
    mst.write32(8'h2, 48'h0000_1080, 32'hBEEF_0001); // sector 1，同行
    mst.read32 (8'h2, 48'h0000_1080, rd);
    if (rd !== 32'hBEEF_0001)
      `uvm_error("VP03", $sformatf("sector1 got %08h", rd))
    else
      `uvm_info("VP03", "sector1 on-demand fill PASS", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// Case 04  sector0 still
// 验证点：填 sector1 后 sector0 数据仍在（扇区独立 valid）
// -----------------------------------------------------------------------------
class llc_test_04_sector0_intact extends llc_base_test;
  `uvm_component_utils(llc_test_04_sector0_intact)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    bit [31:0] rd0, rd1;
    mst.write32(8'h2, 48'h0000_1000, 32'hA5A5_1234);
    mst.write32(8'h2, 48'h0000_1080, 32'hBEEF_0001);
    mst.read32 (8'h2, 48'h0000_1000, rd0);
    mst.read32 (8'h2, 48'h0000_1080, rd1);
    if (rd0 !== 32'hA5A5_1234 || rd1 !== 32'hBEEF_0001)
      `uvm_error("VP04", $sformatf("s0=%08h s1=%08h", rd0, rd1))
    else
      `uvm_info("VP04", "both sectors intact PASS", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// Case 05  atomic ADD
// 验证点：AXI5 AtomicLoad ADD，再读 = 旧值+1
// AWATOP=6'b100000 → type=LOAD, op=ADD
// -----------------------------------------------------------------------------
class llc_test_05_atomic_add extends llc_base_test;
  `uvm_component_utils(llc_test_05_atomic_add)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    bit [31:0] rd;
    mst.write32(8'h3, 48'h0000_1000, 32'hA5A5_1234);
    mst.write32(8'h3, 48'h0000_1000, 32'h1, 6'b100000); // Load-Add 1
    mst.read32 (8'h3, 48'h0000_1000, rd);
    if (rd !== 32'hA5A5_1235)
      `uvm_error("VP05", $sformatf("after ADD got %08h", rd))
    else
      `uvm_info("VP05", "AXI5 atomic ADD PASS", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// Case 06  FP32 ADD  1.0+1.0=2.0
// 验证点：AWUSER[3]=1, [2:1]=00 FADD；再读应为 0x40000000
// -----------------------------------------------------------------------------
class llc_test_06_fp32_add extends llc_base_test;
  `uvm_component_utils(llc_test_06_fp32_add)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    bit [31:0] rd;
    mst.write32(8'h4, 48'h0000_2000, 32'h3F800000);                  // 1.0
    mst.write32(8'h4, 48'h0000_2000, 32'h3F800000, 6'b100000, 8'h08); // FP + 1.0
    mst.read32 (8'h4, 48'h0000_2000, rd);
    if (rd !== 32'h40000000)
      `uvm_error("VP06", $sformatf("FP32 got %08h exp 40000000", rd))
    else
      `uvm_info("VP06", "FP32 ADD 1+1=2 PASS", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// Case 07  bank interleave
// 验证点：0x1100 与 0x1200 相差 256B，打到不同 bank，数据互不干扰
// -----------------------------------------------------------------------------
class llc_test_07_bank_interleave extends llc_base_test;
  `uvm_component_utils(llc_test_07_bank_interleave)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    bit [31:0] a, b;
    mst.write32(8'h5, 48'h0000_1100, 32'h1111_1111);
    mst.write32(8'h5, 48'h0000_1200, 32'h2222_2222);
    mst.read32 (8'h5, 48'h0000_1100, a);
    mst.read32 (8'h5, 48'h0000_1200, b);
    if (a !== 32'h1111_1111 || b !== 32'h2222_2222)
      `uvm_error("VP07", $sformatf("a=%08h b=%08h", a, b))
    else
      `uvm_info("VP07", "bank interleave PASS", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// Case 08  burst 8 beats × 32B = 256B
// 验证点：INCR AxSIZE=5 LEN=7 读完整 cache line
// -----------------------------------------------------------------------------
class llc_test_08_burst_256b extends llc_base_test;
  `uvm_component_utils(llc_test_08_burst_256b)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    logic [255:0] payload[];
    int i;
    payload = new[8];
    for (i = 0; i < 8; i++) payload[i] = {8{32'(32'hCAFE0000 + i)}};
    mst.burst_rw(1, 8'h6, 48'h0000_3000, 8, 5, 1, payload);
    mst.burst_rw(0, 8'h6, 48'h0000_3000, 8, 5, 1, payload);
    for (i = 0; i < 8; i++)
      if (payload[i][31:0] !== 32'hCAFE0000 + i)
        `uvm_error("VP08", $sformatf("beat%0d %h", i, payload[i][31:0]))
    `uvm_info("VP08", "256B burst PASS", UVM_LOW)
  endtask
endclass

// -----------------------------------------------------------------------------
// Case 09  lightest USER[0]
// 验证点：AR/AW USER[0]=1 走 lightest linefill 通路，数据仍正确
// -----------------------------------------------------------------------------
class llc_test_09_lightest extends llc_base_test;
  `uvm_component_utils(llc_test_09_lightest)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  virtual task test_body();
    bit [31:0] rd;
    mst.write32(8'h7, 48'h0000_4000, 32'h7777_7777, 6'b0, 8'h01);
    mst.read32 (8'h7, 48'h0000_4000, rd, 8'h01);
    if (rd !== 32'h7777_7777)
      `uvm_error("VP09", $sformatf("got %08h", rd))
    else
      `uvm_info("VP09", "lightest USER[0] PASS", UVM_LOW)
  endtask
endclass
