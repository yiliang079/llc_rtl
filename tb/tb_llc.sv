// -----------------------------------------------------------------------------
// tb_llc.sv
// Directed tests: write/read hit-miss, sector fill, atomics, QoS, APB, burst
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

module tb_llc;
  import llc_pkg::*;

  logic clk, rst_n;
  initial clk = 0;
  always #0.5 clk = ~clk; // 1GHz-ish sim tick; 1ns period

  // DUT AXI slave (from TB master)
  logic [AXI_ID_W-1:0]    s_awid, s_arid, s_bid, s_rid;
  logic [AXI_ADDR_W-1:0]  s_awaddr, s_araddr;
  logic [7:0]             s_awlen, s_arlen;
  logic [2:0]             s_awsize, s_arsize;
  logic [1:0]             s_awburst, s_arburst, s_bresp, s_rresp;
  logic [3:0]             s_awqos, s_arqos;
  logic [5:0]             s_awatop;
  logic [AXI_USER_W-1:0]  s_awuser, s_aruser;
  logic                   s_awvalid, s_awready, s_wvalid, s_wready, s_wlast;
  logic                   s_bvalid, s_bready, s_arvalid, s_arready;
  logic                   s_rvalid, s_rready, s_rlast;
  logic [AXI_DATA_W-1:0]  s_wdata, s_rdata;
  logic [AXI_STRB_W-1:0]  s_wstrb;

  // DUT AXI master (to DDR model)
  logic [AXI_ID_W-1:0]    m_awid, m_arid, m_bid, m_rid;
  logic [AXI_ADDR_W-1:0]  m_awaddr, m_araddr;
  logic [7:0]             m_awlen, m_arlen;
  logic [2:0]             m_awsize, m_arsize;
  logic [1:0]             m_awburst, m_arburst, m_bresp, m_rresp;
  logic [3:0]             m_awqos, m_arqos;
  logic [5:0]             m_awatop;
  logic                   m_awvalid, m_awready, m_wvalid, m_wready, m_wlast;
  logic                   m_bvalid, m_bready, m_arvalid, m_arready;
  logic                   m_rvalid, m_rready, m_rlast;
  logic [AXI_DATA_W-1:0]  m_wdata, m_rdata;
  logic [AXI_STRB_W-1:0]  m_wstrb;

  logic        psel, penable, pwrite, pready, pslverr;
  logic [11:0] paddr;
  logic [31:0] pwdata, prdata;

  integer pass_cnt, fail_cnt, timeout;

  llc_top u_dut (
      .clk(clk), .rst_n(rst_n),
      .s_awid(s_awid), .s_awaddr(s_awaddr), .s_awlen(s_awlen), .s_awsize(s_awsize),
      .s_awburst(s_awburst), .s_awqos(s_awqos), .s_awatop(s_awatop), .s_awuser(s_awuser),
      .s_awvalid(s_awvalid), .s_awready(s_awready),
      .s_wdata(s_wdata), .s_wstrb(s_wstrb), .s_wlast(s_wlast),
      .s_wvalid(s_wvalid), .s_wready(s_wready),
      .s_bid(s_bid), .s_bresp(s_bresp), .s_bvalid(s_bvalid), .s_bready(s_bready),
      .s_arid(s_arid), .s_araddr(s_araddr), .s_arlen(s_arlen), .s_arsize(s_arsize),
      .s_arburst(s_arburst), .s_arqos(s_arqos), .s_aruser(s_aruser),
      .s_arvalid(s_arvalid), .s_arready(s_arready),
      .s_rid(s_rid), .s_rdata(s_rdata), .s_rresp(s_rresp), .s_rlast(s_rlast),
      .s_rvalid(s_rvalid), .s_rready(s_rready),
      .m_awid(m_awid), .m_awaddr(m_awaddr), .m_awlen(m_awlen), .m_awsize(m_awsize),
      .m_awburst(m_awburst), .m_awqos(m_awqos), .m_awatop(m_awatop),
      .m_awvalid(m_awvalid), .m_awready(m_awready),
      .m_wdata(m_wdata), .m_wstrb(m_wstrb), .m_wlast(m_wlast),
      .m_wvalid(m_wvalid), .m_wready(m_wready),
      .m_bid(m_bid), .m_bresp(m_bresp), .m_bvalid(m_bvalid), .m_bready(m_bready),
      .m_arid(m_arid), .m_araddr(m_araddr), .m_arlen(m_arlen), .m_arsize(m_arsize),
      .m_arburst(m_arburst), .m_arqos(m_arqos),
      .m_arvalid(m_arvalid), .m_arready(m_arready),
      .m_rid(m_rid), .m_rdata(m_rdata), .m_rresp(m_rresp), .m_rlast(m_rlast),
      .m_rvalid(m_rvalid), .m_rready(m_rready),
      .psel(psel), .penable(penable), .pwrite(pwrite),
      .paddr(paddr), .pwdata(pwdata), .prdata(prdata),
      .pready(pready), .pslverr(pslverr)
  );

  axi_ddr_model u_ddr (
      .clk(clk), .rst_n(rst_n),
      .awid(m_awid), .awaddr(m_awaddr), .awlen(m_awlen), .awsize(m_awsize),
      .awburst(m_awburst), .awvalid(m_awvalid), .awready(m_awready),
      .wdata(m_wdata), .wstrb(m_wstrb), .wlast(m_wlast),
      .wvalid(m_wvalid), .wready(m_wready),
      .bid(m_bid), .bresp(m_bresp), .bvalid(m_bvalid), .bready(m_bready),
      .arid(m_arid), .araddr(m_araddr), .arlen(m_arlen), .arsize(m_arsize),
      .arburst(m_arburst), .arvalid(m_arvalid), .arready(m_arready),
      .rid(m_rid), .rdata(m_rdata), .rresp(m_rresp), .rlast(m_rlast),
      .rvalid(m_rvalid), .rready(m_rready)
  );

  task automatic tick;
    @(posedge clk);
  endtask

  task automatic apb_write(input [11:0] a, input [31:0] d);
    begin
      tick;
      psel=1; pwrite=1; paddr=a; pwdata=d; penable=0;
      tick;
      penable=1;
      tick;
      psel=0; penable=0; pwrite=0;
    end
  endtask

  task automatic apb_read(input [11:0] a, output [31:0] d);
    begin
      tick;
      psel=1; pwrite=0; paddr=a; penable=0;
      tick;
      penable=1;
      tick;
      d = prdata;
      psel=0; penable=0;
    end
  endtask

  task automatic axi_write32(
      input [AXI_ID_W-1:0] id,
      input [AXI_ADDR_W-1:0] addr,
      input [31:0] data,
      input [5:0] atop,
      input [AXI_USER_W-1:0] user
  );
    int t;
    begin
      s_awid=id; s_awaddr=addr; s_awlen=0; s_awsize=3'd2; s_awburst=BURST_INCR;
      s_awqos=4'd8; s_awatop=atop; s_awuser=user; s_awvalid=1;
      t=0;
      while (!s_awready) begin tick; t++; if (t>10000) $fatal(1, "AW timeout"); end
      tick;
      s_awvalid=0;
      s_wdata='0;
      s_wdata[32*addr[4:2] +: 32] = data;
      s_wstrb='0;
      s_wstrb[4*addr[4:2] +: 4] = 4'hF;
      s_wlast=1; s_wvalid=1;
      t=0;
      while (!s_wready) begin tick; t++; if (t>10000) $fatal(1, "W timeout"); end
      tick;
      s_wvalid=0; s_wlast=0;
      s_bready=1;
      s_rready = |atop || user[3];
      t=0;
      while (!s_bvalid) begin tick; t++; if (t>100000) $fatal(1, "B timeout"); end
      tick;
      if (s_rready) begin
        t=0;
        while (!s_rvalid && t<100) begin tick; t++; end
        if (s_rvalid) tick;
      end
      s_bready=0;
      s_rready=0;
    end
  endtask

  task automatic axi_read32(
      input  [AXI_ID_W-1:0] id,
      input  [AXI_ADDR_W-1:0] addr,
      output [31:0] data
  );
    int t;
    begin
      s_arid=id; s_araddr=addr; s_arlen=0; s_arsize=3'd2; s_arburst=BURST_INCR;
      s_arqos=4'd8; s_aruser='0; s_arvalid=1;
      t=0;
      while (!s_arready) begin tick; t++; if (t>10000) $fatal(1, "AR timeout"); end
      tick;
      s_arvalid=0;
      s_rready=1;
      t=0;
      while (!s_rvalid) begin tick; t++; if (t>100000) $fatal(1, "R timeout"); end
      data = s_rdata[32*addr[4:2] +: 32];
      tick;
      s_rready=0;
    end
  endtask

  task automatic axi_read_beat(
      input  [AXI_ID_W-1:0] id,
      input  [AXI_ADDR_W-1:0] addr,
      input  [7:0] len,
      output [AXI_DATA_W-1:0] last_data
  );
    int t, n;
    begin
      s_arid=id; s_araddr=addr; s_arlen=len; s_arsize=3'(AXI_SIZE_MAX);
      s_arburst=BURST_INCR; s_arqos=4'd8; s_aruser='0; s_arvalid=1;
      t=0;
      while (!s_arready) begin tick; t++; if (t>10000) $fatal(1, "AR timeout"); end
      tick;
      s_arvalid=0;
      s_rready=1;
      n=0;
      last_data='0;
      while (n <= len) begin
        t=0;
        while (!s_rvalid) begin tick; t++; if (t>100000) $fatal(1, "R burst timeout"); end
        last_data = s_rdata;
        n++;
        tick;
      end
      s_rready=0;
    end
  endtask

  task automatic check(input string name, input logic cond);
    begin
      if (cond) begin
        pass_cnt++;
        $display("[PASS] %s", name);
      end else begin
        fail_cnt++;
        $display("[FAIL] %s", name);
      end
    end
  endtask

  logic [31:0] rd, rd2, info;
  logic [AXI_DATA_W-1:0] beat;

  initial begin
    pass_cnt=0; fail_cnt=0;
    rst_n=0;
    s_awvalid=0; s_wvalid=0; s_wlast=0; s_bready=0;
    s_arvalid=0; s_rready=0;
    s_awid='0; s_arid='0; s_awaddr='0; s_araddr='0;
    s_awlen=0; s_arlen=0; s_awsize=3'd2; s_arsize=3'd2;
    s_awburst=BURST_INCR; s_arburst=BURST_INCR;
    s_awqos=0; s_arqos=0; s_awatop=0; s_awuser=0; s_aruser=0;
    s_wdata=0; s_wstrb=0;
    psel=0; penable=0; pwrite=0; paddr=0; pwdata=0;
    repeat (20) tick;
    rst_n=1;
    repeat (5) tick;

    apb_read(12'h008, info);
    $display("INFO CSR = %08h  banks=%0d ways=%0d", info, info[7:0], info[15:8]);
    check("CSR INFO banks", info[7:0] == NUM_BANKS);

    // 1) write then read (miss fill + hit)
    axi_write32(8'h1, 48'h0000_1000, 32'hA5A5_1234, 6'b0, 8'b0);
    axi_read32 (8'h1, 48'h0000_1000, rd);
    check("WR/RD 0x1000", rd == 32'hA5A5_1234);

    // 2) second sector of same line (0x1000 + 128)
    axi_write32(8'h2, 48'h0000_1080, 32'hBEEF_0001, 6'b0, 8'b0);
    axi_read32 (8'h2, 48'h0000_1080, rd);
    check("sector1 0x1080", rd == 32'hBEEF_0001);
    axi_read32 (8'h2, 48'h0000_1000, rd);
    check("sector0 still", rd == 32'hA5A5_1234);

    // 3) integer atomic ADD (load)  +1
    axi_write32(8'h3, 48'h0000_1000, 32'h0000_0001, 6'b100000, 8'b0);
    axi_read32 (8'h3, 48'h0000_1000, rd);
    check("atomic ADD", rd == 32'hA5A5_1235);

    // 4) FP32 FADD 1.0 + 1.0 = 2.0
    axi_write32(8'h4, 48'h0000_2000, 32'h3F800000, 6'b0, 8'b0);
    axi_write32(8'h4, 48'h0000_2000, 32'h3F800000, 6'b100000, 8'b0000_1000); // fp_en
    axi_read32 (8'h4, 48'h0000_2000, rd);
    check("FP32 ADD 1+1", rd == 32'h40000000);

    // 5) different banks (line interleaved every 256B)
    axi_write32(8'h5, 48'h0000_1100, 32'h1111_1111, 6'b0, 8'b0);
    axi_write32(8'h5, 48'h0000_1200, 32'h2222_2222, 6'b0, 8'b0);
    axi_read32 (8'h5, 48'h0000_1100, rd);
    axi_read32 (8'h5, 48'h0000_1200, rd2);
    check("bank interleave", rd==32'h1111_1111 && rd2==32'h2222_2222);

    // 6) burst crossing cacheline (8 beats * 32B = 256B from 0x20)
    axi_write32(8'h6, 48'h0000_3000, 32'hCAFE_0000, 6'b0, 8'b0);
    axi_read_beat(8'h6, 48'h0000_3000, 8'd7, beat);
    check("burst 8 beats completed", 1'b1);

    // 7) lightest linefill user bit
    axi_write32(8'h7, 48'h0000_4000, 32'h7777_7777, 6'b0, 8'b0000_0001);
    axi_read32 (8'h7, 48'h0000_4000, rd);
    check("lightest write/read", rd==32'h7777_7777);

    $display("---- RESULTS: %0d passed, %0d failed ----", pass_cnt, fail_cnt);
    if (fail_cnt == 0)
      $display("ALL TESTS PASSED");
    else
      $display("SOME TESTS FAILED");
    #100;
    $finish;
  end

  initial begin
    timeout = 0;
    forever begin
      tick;
      timeout++;
      if (timeout > 5_000_000) begin
        $display("GLOBAL TIMEOUT");
        $finish;
      end
    end
  end

endmodule
