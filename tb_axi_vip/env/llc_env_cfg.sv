// -----------------------------------------------------------------------------
// llc_env_cfg.sv
//
// 作用
//   系统级配置对象：1 个 AXI5 master（打 LLC 前端）+ 1 个 AXI5 slave（当 DDR）。
//   由 llc_base_test.build_phase 创建，经 config_db 交给 llc_env。
//
// 为什么是 AXI4 + ACE_VERSION_2_0
//   VC VIP V-2023.09 没有独立 AXI5 枚举；这两项合在一起才打开 ATOP / QoS / USER。
// -----------------------------------------------------------------------------
class llc_env_cfg extends uvm_object;
  `uvm_object_utils(llc_env_cfg)

  // ---- 声明 -----------------------------------------------------------------
  // Synopsys VC VIP 系统配置：master_cfg[0] + slave_cfg[0]
  svt_axi_system_configuration axi_sys_cfg;

  function new(string name="llc_env_cfg");
    super.new(name);
  endfunction

  function void build();
    // ---- create -------------------------------------------------------------
    axi_sys_cfg = svt_axi_system_configuration::type_id::create("axi_sys_cfg");
    // create_sub_cfgs(num_masters, num_slaves)
    axi_sys_cfg.create_sub_cfgs(1, 1);

    // ---- 端口配置：宽度 / AXI5 / outstanding / USER / perf -----------------
    setup_port(axi_sys_cfg.master_cfg[0]);
    setup_port(axi_sys_cfg.slave_cfg[0]);
    axi_sys_cfg.master_cfg[0].axi_port_kind = svt_axi_port_configuration::AXI_MASTER;
    axi_sys_cfg.slave_cfg[0].axi_port_kind  = svt_axi_port_configuration::AXI_SLAVE;
    // VIP slave 存储器覆盖 DUT 全部 48-bit PA
    axi_sys_cfg.set_addr_range(0, 48'h0, 48'hFFFF_FFFF_FFFF);
  endfunction

  local function void setup_port(svt_axi_port_configuration p);
    // ---- 角色 ---------------------------------------------------------------
    p.is_active           = 1;
    // V-2023.09 没有 AXI5 枚举：AXI4 + ACE_VERSION_2_0 即 AXI5
    p.axi_interface_type  = svt_axi_port_configuration::AXI4;
    p.ace_version         = svt_axi_port_configuration::ACE_VERSION_2_0;

    // ---- 宽度（与 llc_pkg / llc_tb_defines 对齐） ---------------------------
    p.addr_width          = llc_pkg::AXI_ADDR_W;
    p.data_width          = llc_pkg::AXI_DATA_W;
    p.id_width            = llc_pkg::AXI_ID_W;
    p.addr_user_width     = llc_pkg::AXI_USER_W;
    p.data_user_width     = llc_pkg::AXI_USER_W;
    p.resp_user_width     = llc_pkg::AXI_USER_W;

    // ---- outstanding --------------------------------------------------------
    p.num_outstanding_xact = 16;
    p.num_read_outstanding_xact  = 16;
    p.num_write_outstanding_xact = 16;

    // ---- 协议功能 -----------------------------------------------------------
    p.atomic_transactions_enable = 1;
    // DUT 用 AxQOS（demand=8 / lightest=0）；VIP 默认 awqos_enable=0 会强制 qos==0
    p.awqos_enable = 1;
    p.arqos_enable = 1;
    // VIP 默认 awuser_enable=0 时 AWUSER/ARUSER 为 X → DUT lightest=X → mem_arb 三项请求全 X，fill 永不发出
    p.awuser_enable = 1;
    p.aruser_enable = 1;
    // 按 256b 节拍的真实 byte lane / strobe 驱动，避免 VIP 把窄访问右对齐后写错扇区尾
    p.wysiwyg_enable = 1;
    p.wysiwyg_enable.rand_mode(0);

    // ---- Performance Analysis（UG §4.4 / svt_axi_port_perf_status） ---------
    // interval=-1：手工 start/stop；约束 != -1 才会建 calc，否则 get_perf_metric 报 not monitored
    p.perf_recording_interval = -1;
    p.perf_exclude_inactive_periods_for_throughput = 1;
    p.perf_inactivity_algorithm_type = svt_axi_port_configuration::EXCLUDE_BEGIN_END;
    p.perf_max_read_xact_latency      = 1.0e6;
    p.perf_min_read_xact_latency      = 0;
    p.perf_avg_max_read_xact_latency  = 1.0e6;
    p.perf_avg_min_read_xact_latency  = 0;
    p.perf_max_write_xact_latency     = 1.0e6;
    p.perf_min_write_xact_latency     = 0;
    p.perf_avg_max_write_xact_latency = 1.0e6;
    p.perf_avg_min_write_xact_latency = 0;
    p.perf_max_read_throughput  = 1000.0;
    p.perf_max_write_throughput = 1000.0;
  endfunction
endclass
