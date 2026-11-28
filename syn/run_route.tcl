# =============================================================================
# 文件：syn/icc/run_route.tcl
# 作用：在 CTS 存盘块上布时钟、收 hold、布信号。不重做 place / build_clock。
#
# 依据见 docs/14_route.html。步骤（本机 clock_opt -list_only）：
#   route_clock  时钟详细布线
#   final_opto   按已综合时钟做数据路径优化（收 hold / 贴 setup）
#   route_opt    信号线
# =============================================================================

set script_dir [file dirname [file normalize [info script]]]
set LLC_ROOT   [file normalize [file join $script_dir ../..]]
source [file join $script_dir defaults.tcl]

set WORK_DIR [file join $LLC_ROOT syn icc work]
set RPT_DIR  [file join $LLC_ROOT syn icc reports route]
set NET_DIR  [file join $LLC_ROOT syn icc netlist]
if {$USE_TSMC_SRAM} {
  if {![info exists ROUTE_LIB_NAME] || $ROUTE_LIB_NAME eq "llc_lib_route"} {
    set ROUTE_LIB_NAME llc_lib_tsram_route
  }
  set RPT_DIR [file join $LLC_ROOT syn tsram icc reports route]
  set NET_DIR [file join $LLC_ROOT syn tsram icc netlist]
  puts "ICC2: TSMC SRAM route lib=$ROUTE_LIB_NAME"
}
foreach d [list $WORK_DIR $RPT_DIR $NET_DIR] { file mkdir $d }
cd $WORK_DIR

set sh_continue_on_error false
set_host_options -max_cores $MAX_CORES

proc rt_try {label body} {
  puts "ICC2: $label"
  if {[catch {uplevel 1 $body} err]} {
    puts "WARN: $label ($err)"
    return 0
  }
  return 1
}

proc rt_rpt {file body} {
  if {[catch {redirect $file {uplevel 1 $body}} err]} {
    puts "WARN: report $file ($err)"
  }
}

proc rt_snapshot {tag} {
  global RPT_DIR CLK_NAME
  puts "ICC2: snapshot $tag"
  current_scenario func_tt
  rt_rpt [file join $RPT_DIR ${tag}_qor.rpt]       { report_qor }
  rt_rpt [file join $RPT_DIR ${tag}_clock_qor.rpt] { report_clock_qor }
  rt_rpt [file join $RPT_DIR ${tag}_setup.rpt] {
    report_timing -delay max -max_paths 10 -nosplit
  }
  current_scenario func_ff
  rt_rpt [file join $RPT_DIR ${tag}_hold.rpt] {
    report_timing -delay min -max_paths 10 -nosplit
  }
  current_scenario func_tt
}

set LIB_PATH [file join $WORK_DIR $ROUTE_LIB_NAME]
if {![file exists $LIB_PATH]} {
  puts "ERROR: missing $LIB_PATH — run bash syn/scripts/run_route.sh (it copies llc_lib)"
  exit 1
}

puts "ICC2: open_lib $LIB_PATH"
open_lib $LIB_PATH
open_block $TOP_MODULE
current_block $TOP_MODULE
catch { set_propagated_clock [all_clocks] }

# -----------------------------------------------------------------------------
# 布时钟依据：7T 的 M1/M2 是 stdcell 电源轨和针脚层。
# 时钟 NDR 用 M3–M6，避开轨道短路，RC 也比 M1 稳。
# 不重建 build_clock：1071 个 repeater 已经摆好。
# -----------------------------------------------------------------------------
puts "ICC2: clock routing rules $CLK_MIN_LAYER..$CLK_MAX_LAYER"
catch {
  set_clock_routing_rules -default_rule \
      -min_routing_layer $CLK_MIN_LAYER \
      -max_routing_layer $CLK_MAX_LAYER
}

rt_snapshot 00_pre

puts "ICC2: clock_opt route_clock"
if {![rt_try "clock_opt -from route_clock -to route_clock" {
  clock_opt -from route_clock -to route_clock
}]} {
  puts "WARN: route_clock incomplete, trying clock_opt -from route_clock"
  rt_try "clock_opt -from route_clock" { clock_opt -from route_clock }
}
rt_snapshot 01_route_clock

# -----------------------------------------------------------------------------
# 收 hold：final_opto = datapath optimization based on synthesized clocks。
# CTS 后 hold −0.14 是捕获沿晚于发射沿（local skew ~0.18）+ uncertainty 0.10。
# 这一步插 delay / 调尺寸，不是再长一层时钟树。
# -----------------------------------------------------------------------------
catch { set_app_options -name clock_opt.flow.enable_ccd -value true }
puts "ICC2: clock_opt final_opto (hold / datapath)"
if {![rt_try "clock_opt -from final_opto -to final_opto" {
  clock_opt -from final_opto -to final_opto
}]} {
  puts "WARN: final_opto incomplete"
}
rt_snapshot 02_final_opto

puts "ICC2: route_opt signal nets"
if {![rt_try "route_opt" { route_opt }]} {
  puts "WARN: route_opt incomplete"
}
rt_snapshot 03_route_opt

rt_try "save_block" { save_block }
rt_try "save_lib"   { save_lib }

rt_try "write_verilog routed" {
  write_verilog -hierarchy all [file join $NET_DIR ${TOP_MODULE}.routed.v]
}
rt_try "write_sdc routed" {
  write_sdc -output [file join $NET_DIR ${TOP_MODULE}.routed.sdc]
}
rt_try "write_parasitics SPEF" {
  write_parasitics -output [file join $NET_DIR ${TOP_MODULE}.spef]
}

current_scenario func_tt
rt_rpt [file join $RPT_DIR route_drc.rpt] {
  if {[catch { report_route_drc }]} {
    catch { report_drc }
  }
}

puts "============================================================"
puts " Route done. Snapshots : $RPT_DIR"
puts " Netlist               : $NET_DIR/${TOP_MODULE}.routed.v"
puts "============================================================"
exit 0
