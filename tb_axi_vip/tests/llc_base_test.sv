// -----------------------------------------------------------------------------
// llc_base_test.sv
//
// 作用
//   所有 case 的公共底座：建 env、等复位、启动 VIP Slave 存储器应答、
//   挂起 master / APB sequence，再跑子类的 test_body()。
//
// 启动约定
//   llc_vip_master_seq / llc_apb_rw_seq 的 body() 会挂起直到 shutdown()。
//   本类 fork start() 之后才调 test_body()，子类才能合法 write32 / apb.wr。
//
// plusarg
//   +DDR_TIMING=0 关掉假 DRAM 时序（slave 恢复 VIP 默认延迟）
// -----------------------------------------------------------------------------
class llc_base_test extends uvm_test;
  `uvm_component_utils(llc_base_test)

  // ---- 声明：配置 / 环境 ----------------------------------------------------
  llc_env_cfg        cfg;
  llc_env            env;

  // ---- 声明：挂起式工具序列（run_phase 里 create + start） ------------------
  llc_vip_master_seq mst;   // 前端 VIP master 上的“工具序列”
  llc_apb_rw_seq     apb;   // CSR

  // ---- 声明：假 DRAM 时序 ---------------------------------------------------
  llc_ddr_timing     ddr_tm;

  // ---- 声明：虚接口 ---------------------------------------------------------
  virtual llc_rst_if rst_if;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);

    // ---- create：cfg --------------------------------------------------------
    cfg = llc_env_cfg::type_id::create("cfg");
    cfg.build();

    // ---- config_db：把 cfg 交给 env（必须在 env create 之前） ---------------
    uvm_config_db#(llc_env_cfg)::set(this, "env", "cfg", cfg);

    // ---- create：env --------------------------------------------------------
    env = llc_env::type_id::create("env", this);

    // ---- config_db：复位口 --------------------------------------------------
    void'(uvm_config_db#(virtual llc_rst_if)::get(this, "", "rst_vif", rst_if));

    // ---- factory：跨 sector 原子，VIP is_valid 会拒未对齐地址 ---------------
    svt_axi_master_transaction::type_id::set_type_override(llc_axi_master_xact::get_type());

    // ---- create：假 DRAM 时序 ----------------------------------------------
    ddr_tm = llc_ddr_timing::type_id::create("ddr_tm");
    ddr_tm.configure();

    // ---- config_db：时序对象给 slave memory sequence ------------------------
    uvm_config_db#(llc_ddr_timing)::set(this, "*", "ddr_timing", ddr_tm);

    uvm_top.set_timeout(20ms, 1);
  endfunction

  // 子类覆盖这个任务：此时 mst/apb 已 start，可直接 write32/rd
  virtual task test_body();
    `uvm_fatal(get_type_name(), "test_body not implemented")
  endtask

  task run_phase(uvm_phase phase);
    llc_ddr_timing_mem_seq ddr_mem;
    phase.raise_objection(this, "llc_base_test");
    wait_reset();

    // ---- create：存储器 + 前端工具 + APB 工具 -------------------------------
    // VIP Slave 存储器 + DRAM row-buffer 时序（+DDR_TIMING=0 关掉）
    ddr_mem = llc_ddr_timing_mem_seq::type_id::create("ddr_mem");
    ddr_mem.tm = ddr_tm;
    mst     = llc_vip_master_seq::type_id::create("mst");
    apb     = llc_apb_rw_seq::type_id::create("apb");

    // ---- start：四条并行，join_none 后等 hanging ----------------------------
    fork
      ddr_tm.run_clk(rst_if);
      ddr_mem.start(env.axi_sys.slave[0].sequencer);
      mst.start(env.axi_sys.master[0].sequencer);
      apb.start(env.apb.sqr);
    join_none

    wait (mst.hanging && apb.hanging);
    repeat (5) @(posedge env.apb.drv.vif.clk);

    test_body();

    repeat (20) @(posedge env.apb.drv.vif.clk);
    mst.shutdown();
    apb.shutdown();
    phase.drop_objection(this, "llc_base_test");
  endtask

  task wait_reset();
    virtual llc_apb_if vif;
    // ---- config_db ----------------------------------------------------------
    if (!uvm_config_db#(virtual llc_apb_if)::get(this, "env.apb.drv", "vif", vif))
      `uvm_fatal(get_type_name(), "apb vif")
    @(posedge vif.rst_n);
    repeat (5) @(posedge vif.clk);
  endtask
endclass
