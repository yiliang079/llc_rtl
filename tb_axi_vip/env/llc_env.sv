// -----------------------------------------------------------------------------
// llc_env.sv
//
// 作用
//   UVM 环境：一套 Synopsys AXI system env（master[0] + slave[0]）
//   + 自写 APB agent（CSR）+ scoreboard。
//
// 拓扑
//   VIP master[0]  →  DUT AXI slave（核侧）
//   DUT AXI master →  VIP slave[0]（假 DDR，挂 memory sequence）
//   APB agent      →  DUT CSR
//   scoreboard     ←  两个 monitor 的 item_observed_port
//
// 为什么只用一套 svt_axi_if
//   svt_axi_system_env 只认一个 vif。拆 front/back 两份时，slave[0]
//   会监视未驱动的那份 slave_if，ARESETn 一直为 X。
// -----------------------------------------------------------------------------
class llc_env extends uvm_env;
  `uvm_component_utils(llc_env)

  // ---- 声明：配置 -----------------------------------------------------------
  llc_env_cfg            cfg;

  // ---- 声明：子组件 ---------------------------------------------------------
  svt_axi_system_env     axi_sys;
  llc_apb_agent          apb;
  llc_scoreboard         scb;

  // ---- 声明：虚接口 ---------------------------------------------------------
  virtual svt_axi_if     front_vif;
  virtual svt_axi_if     back_vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);

    // ---- config_db：get -----------------------------------------------------
    if (!uvm_config_db#(llc_env_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal(get_type_name(), "no llc_env_cfg")

    // ---- config_db：set（必须在 create 之前，子组件 build 才能看见） --------
    uvm_config_db#(svt_axi_system_configuration)::set(this, "axi_sys", "cfg", cfg.axi_sys_cfg);
    // 一套 svt_axi_if：master[0] 打 DUT 前端，slave[0] 当 DUT 后端 DDR
    if (uvm_config_db#(virtual svt_axi_if)::get(this, "", "vif", front_vif) ||
        uvm_config_db#(virtual svt_axi_if)::get(this, "", "front_vif", front_vif))
      uvm_config_db#(virtual svt_axi_if)::set(this, "axi_sys", "vif", front_vif);

    // ---- create -------------------------------------------------------------
    axi_sys = svt_axi_system_env::type_id::create("axi_sys", this);
    apb     = llc_apb_agent::type_id::create("apb", this);
    scb     = llc_scoreboard::type_id::create("scb", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    // ---- 分析口：VIP monitor → scoreboard ----------------------------------
    // master[0].monitor.item_observed_port 名称随 VIP 版本可能是
    //   item_observed_port / analysis_port / xact_observed_port
    axi_sys.master[0].monitor.item_observed_port.connect(scb.mst_imp);
    axi_sys.slave[0].monitor.item_observed_port.connect(scb.slv_imp);
  endfunction
endclass
