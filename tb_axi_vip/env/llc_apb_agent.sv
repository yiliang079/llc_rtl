// -----------------------------------------------------------------------------
// llc_apb_agent.sv
//
// 作用
//   CSR 侧自写 APB3 主机（不用 AXI VIP）。四件套：
//     llc_apb_seq_item   一笔 PWRITE / PREAD
//     llc_apb_sequencer  把 item 交给 driver
//     llc_apb_driver     SETUP → ACCESS → 等 PREADY → 再等一拍采 PRDATA
//     llc_apb_agent      把 drv / sqr 接起来
//
// 为什么采 PRDATA 要多等一拍
//   IO delay 0.6 ns + CSR prdata 是寄存器：ACCESS 当拍采会采到复位值 0。
// -----------------------------------------------------------------------------

// =============================================================================
// seq_item
// =============================================================================
class llc_apb_seq_item extends uvm_sequence_item;
  // ---- 声明 -----------------------------------------------------------------
  rand bit        write;
  rand bit [11:0] addr;
  rand bit [31:0] wdata;
       bit [31:0] rdata;

  `uvm_object_utils_begin(llc_apb_seq_item)
    `uvm_field_int(write, UVM_ALL_ON)
    `uvm_field_int(addr,  UVM_ALL_ON)
    `uvm_field_int(wdata, UVM_ALL_ON)
    `uvm_field_int(rdata, UVM_ALL_ON)
  `uvm_object_utils_end

  function new(string name="llc_apb_seq_item");
    super.new(name);
  endfunction
endclass

// =============================================================================
// sequencer
// =============================================================================
class llc_apb_sequencer extends uvm_sequencer #(llc_apb_seq_item);
  `uvm_component_utils(llc_apb_sequencer)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
endclass

// =============================================================================
// driver
// =============================================================================
class llc_apb_driver extends uvm_driver #(llc_apb_seq_item);
  `uvm_component_utils(llc_apb_driver)

  // ---- 声明 -----------------------------------------------------------------
  virtual llc_apb_if vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    // ---- config_db ----------------------------------------------------------
    if (!uvm_config_db#(virtual llc_apb_if)::get(this, "", "vif", vif))
      `uvm_fatal(get_type_name(), "no APB vif")
  endfunction

  task run_phase(uvm_phase phase);
    llc_apb_seq_item tr;
    vif.psel = 0; vif.penable = 0; vif.pwrite = 0;
    vif.paddr = 0; vif.pwdata = 0;
    @(posedge vif.rst_n);
    forever begin
      seq_item_port.get_next_item(tr);
      // SETUP
      @(posedge vif.clk);
      vif.psel    <= 1'b1;
      vif.penable <= 1'b0;
      vif.pwrite  <= tr.write;
      vif.paddr   <= tr.addr;
      vif.pwdata  <= tr.wdata;
      // ACCESS: DUT 在本拍 posedge 采样 rd/wr，prdata 是寄存输出
      @(posedge vif.clk);
      vif.penable <= 1'b1;
      @(posedge vif.clk);
      while (!vif.pready) @(posedge vif.clk);
      // IO delay 0.6 ns + CSR prdata 是寄存器：再等一拍再采，避免采到复位值 0。
      @(posedge vif.clk);
      @(negedge vif.clk);
      tr.rdata = vif.prdata;
      vif.psel    <= 1'b0;
      vif.penable <= 1'b0;
      seq_item_port.item_done();
    end
  endtask
endclass

// =============================================================================
// agent
// =============================================================================
class llc_apb_agent extends uvm_agent;
  `uvm_component_utils(llc_apb_agent)

  // ---- 声明 -----------------------------------------------------------------
  llc_apb_driver    drv;
  llc_apb_sequencer sqr;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    // ---- create -------------------------------------------------------------
    drv = llc_apb_driver::type_id::create("drv", this);
    sqr = llc_apb_sequencer::type_id::create("sqr", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction
endclass
