# =============================================================================
# 文件：syn/icc/run_incr_route.tcl
# 作用：在已经 routed 的块上再跑一刀 route_opt，收 setup。
# 不做 place / build_clock / route_clock / final_opto。
#
# 库由 bash 从 llc_lib_route（或 llc_lib_tsram_route）拷到 llc_lib_incr
# （或 llc_lib_tsram_incr）。不删第一次布线那份。
# 依据：docs/14_route.html#incr 、 docs/21_incr_route_tsram.html
# =============================================================================

set script_dir [file dirname [file normalize [info script]]]
set LLC_ROOT   [file normalize [file join $script_dir ../..]]
source [file join $script_dir defaults.tcl]

if {![info exists INCR_LIB_NAME]} { set INCR_LIB_NAME llc_lib_incr }

set WORK_DIR [file join $LLC_ROOT syn icc work]
set RPT_DIR  [file join $LLC_ROOT syn icc reports incr]
set NET_DIR  [file join $LLC_ROOT syn icc netlist]
if {$USE_TSMC_SRAM} {
  if {$INCR_LIB_NAME eq "llc_lib_incr"} {
    set INCR_LIB_NAME llc_lib_tsram_incr
  }
  set RPT_DIR [file join $LLC_ROOT syn tsram icc reports incr]
  set NET_DIR [file join $LLC_ROOT syn tsram icc netlist]
  puts "ICC2: TSMC SRAM incr lib=$INCR_LIB_NAME"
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
  global RPT_DIR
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

set LIB_PATH [file join $WORK_DIR $INCR_LIB_NAME]
if {![file exists $LIB_PATH]} {
  puts "ERROR: missing $LIB_PATH — run bash syn/scripts/run_incr_route.sh (copies routed lib)"
  exit 1
}

puts "ICC2: open_lib $LIB_PATH"
open_lib $LIB_PATH
open_block $TOP_MODULE
current_block $TOP_MODULE
catch { set_propagated_clock [all_clocks] }

# 宏不动：size / 重布只动标准单元。dont_touch 第一次 CTS 就该有，这里再钉一次。
if {$USE_TSMC_SRAM} {
  set macros [get_cells -quiet -hierarchical -filter {ref_name =~ TS1N28*}]
  if {[sizeof_collection $macros] > 0} {
    catch { set_dont_touch $macros }
    puts "ICC2: dont_touch [sizeof_collection $macros] TS1N28 macros"
  }
}

# 时钟规则留下：route_opt 碰到时钟邻网时仍走 M3–M6，不重新长树。
puts "ICC2: keep clock routing rules $CLK_MIN_LAYER..$CLK_MAX_LAYER"
catch {
  set_clock_routing_rules -default_rule \
      -min_routing_layer $CLK_MIN_LAYER \
      -max_routing_layer $CLK_MAX_LAYER
}

# 04 必须能对上第一次 03：宏版 clk setup −0.02 / hold −0.01；黑盒 −0.11 / −0.01。
rt_snapshot 04_pre_incr

rt_rpt [file join $RPT_DIR 04_pre_incr_drc.rpt] {
  if {[catch { report_route_drc }]} {
    catch { report_drc }
  }
}
rt_try "check_routes (DRC probe)" { check_routes }

# 这一刀收 setup。不开 extra hold：final_opto 已经把 hold 收到 uncertainty 附近。
catch { set_app_options -name route_opt.flow.enable_ccd -value true }
catch { set_app_options -name opt.timing.effort -value high }
catch { set_app_options -name route_opt.flow.enable_power -value false }

puts "ICC2: incremental route_opt (setup / size; no final_opto)"
if {![rt_try "route_opt" { route_opt }]} {
  puts "WARN: incremental route_opt incomplete"
}
rt_snapshot 05_incr

rt_try "save_block" { save_block }
rt_try "save_lib"   { save_lib }

# 文件名带 incr，不覆盖第一次 routed.v / SPEF。
rt_try "write_verilog incr" {
  write_verilog -hierarchy all [file join $NET_DIR ${TOP_MODULE}.incr.v]
}
rt_try "write_sdc incr" {
  write_sdc -output [file join $NET_DIR ${TOP_MODULE}.incr.sdc]
}
rt_try "write_parasitics SPEF incr" {
  write_parasitics -output [file join $NET_DIR ${TOP_MODULE}.incr.spef]
}

current_scenario func_tt
rt_rpt [file join $RPT_DIR 05_incr_drc.rpt] {
  if {[catch { report_route_drc }]} {
    catch { report_drc }
  }
}

puts "============================================================"
puts " Incr route_opt done. Snapshots : $RPT_DIR"
puts " Netlist                       : $NET_DIR/${TOP_MODULE}.incr.v"
puts "============================================================"
exit 0
