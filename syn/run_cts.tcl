# =============================================================================
# 文件：syn/icc/run_cts.tcl
# 作用：ICC2 布局 + 时钟树综合（CTS）。读 DC 网表，不重做逻辑综合。
#
# 和 DC 对齐：
#   TSMC 28HPC+ 7T SVT · TT 0.9V 25C setup · FF 0.88V 0C hold
#   clk 2.00 ns · SMOKE mapped.v · SRAM 占位 LEF
#
# 阶段：
#   1. 工艺库 NDM + create_lib
#   2. 读 mapped.v / SDC
#   3. floorplan，固定 SRAM，place_pins，摆标准单元
#   4. clock_opt 只做 build_clock（不布时钟线）
#   5. 传播时钟，报告 skew / setup / hold
#
# 运行：bash syn/scripts/run_cts.sh
# =============================================================================

set script_dir [file dirname [file normalize [info script]]]
set LLC_ROOT   [file normalize [file join $script_dir ../..]]
source [file join $script_dir defaults.tcl]

set WORK_DIR [file join $LLC_ROOT syn icc work]
set RPT_DIR  [file join $LLC_ROOT syn icc reports]
set NET_DIR  [file join $LLC_ROOT syn icc netlist]
if {$USE_TSMC_SRAM} {
  set LIB_NAME llc_lib_tsram
  set RPT_DIR  [file join $LLC_ROOT syn tsram icc reports]
  set NET_DIR  [file join $LLC_ROOT syn tsram icc netlist]
  if {![info exists CORE_UTIL_SET_BY_USER]} {
    set CORE_UTIL 0.50
  }
  set CLK_PIN_OFFSET 280.0
  puts "ICC2: TSMC SRAM flow lib=$LIB_NAME  reports=$RPT_DIR"
}
foreach d [list $WORK_DIR $RPT_DIR $NET_DIR] { file mkdir $d }
cd $WORK_DIR

set sh_continue_on_error false
set_host_options -max_cores $MAX_CORES

proc cts_try {label body} {
  puts "ICC2: $label"
  if {[catch {uplevel 1 $body} err]} {
    puts "WARN: $label ($err)"
    return 0
  }
  return 1
}

proc cts_rpt {file body} {
  if {[catch {redirect $file {uplevel 1 $body}} err]} {
    puts "WARN: report $file ($err)"
  }
}

# -----------------------------------------------------------------------------
# 1. 时序库 + NDM 参考库
# -----------------------------------------------------------------------------

set tt_db [file join $TECH_DB_DIR $TECH_TT]
set ff_db [file join $TECH_DB_DIR $TECH_FF]
foreach f [list $tt_db $ff_db $TECH_TF $TECH_LEF] {
  if {![file exists $f]} {
    puts "ERROR: missing $f"
    exit 1
  }
}

set search_path   [concat $search_path [list . $TECH_DB_DIR]]
set target_library [list $tt_db]
set link_library   [concat [list *] [list $tt_db $ff_db]]
if {$USE_TSMC_SRAM} {
  set stt [file join $TECH_SRAM_DB_DIR $TECH_SRAM_TT]
  set sff [file join $TECH_SRAM_DB_DIR $TECH_SRAM_FF]
  if {[file exists $stt] && [file exists $sff]} {
    set search_path [concat $search_path [list $TECH_SRAM_DB_DIR]]
    set link_library [concat $link_library [list $stt $sff]]
    puts "ICC2: SRAM timing from .db"
  } else {
    puts "ICC2: SRAM .db missing — physical NDM + datasheet annotate"
  }
}

set site_lef [file join $script_dir site.lef]
set sram_lef [file join $script_dir sram_bb.lef]
set NDM $TECH_NDM

set ref_libs [list]
if {[file exists $NDM]} {
  puts "ICC2: ref NDM $NDM"
  lappend ref_libs $NDM
} else {
  puts "ICC2: no NDM, create_lib will ingest LEF (site + stdcell)"
  lappend ref_libs $site_lef $TECH_LEF
}
if {$USE_TSMC_SRAM} {
  if {![file exists $TECH_SRAM_NDM]} {
    puts "ERROR: missing $TECH_SRAM_NDM — run syn/icc/build_sram_ndm.tcl"
    exit 1
  }
  puts "ICC2: ref SRAM NDM $TECH_SRAM_NDM"
  lappend ref_libs $TECH_SRAM_NDM
} else {
  lappend ref_libs $sram_lef
}

if {![info exists LIB_NAME]} { set LIB_NAME llc_lib }
set LIB_PATH [file join $WORK_DIR $LIB_NAME]
if {[file exists $LIB_PATH]} {
  file delete -force $LIB_PATH
}

puts "ICC2: create_lib $LIB_NAME"
create_lib $LIB_PATH -technology $TECH_TF -ref_libs $ref_libs

# TLU+：没有它 place_opt/clock_opt 的抽取器起不来（NEX-018 / OPT-041）
proc cts_read_tlup {name tlup} {
  global TECH_TLUP_MAP
  if {![file exists $tlup]} {
    puts "WARN: missing TLU+ $tlup"
    return 0
  }
  if {[file exists $TECH_TLUP_MAP]} {
    if {![catch {read_parasitic_tech -tlup $tlup -layermap $TECH_TLUP_MAP -name $name}]} {
      return 1
    }
    puts "WARN: TLU+ $name with map failed, retry without -layermap"
  }
  if {[catch {read_parasitic_tech -tlup $tlup -name $name} err]} {
    puts "WARN: read_parasitic_tech $name ($err)"
    return 0
  }
  return 1
}
puts "ICC2: read_parasitic_tech typical + rcbest"
cts_read_tlup typical $TECH_TLUP_TYP
cts_read_tlup rcbest  $TECH_TLUP_RCB

# -----------------------------------------------------------------------------
# 2. 读 DC 网表 + SDC
# -----------------------------------------------------------------------------

set NET [file join $LLC_ROOT syn netlist ${TOP_MODULE}.mapped.v]
if {$USE_TSMC_SRAM} {
  set NET [file join $LLC_ROOT syn tsram netlist ${TOP_MODULE}.mapped.v]
}
set SDC [file join [file dirname $NET] ${TOP_MODULE}.sdc]
if {![file exists $NET]} {
  puts "ERROR: missing $NET — run bash syn/scripts/run_dc.sh first"
  exit 1
}

puts "ICC2: read_verilog $NET"
read_verilog -top $TOP_MODULE $NET
current_block $TOP_MODULE
link_block

# MCMM：一个功能 mode，TT 做 setup，FF 做 hold（对齐 DC set_min_library）
create_mode func
create_corner tt
create_corner ff
create_scenario -name func_tt -mode func -corner tt
create_scenario -name func_ff -mode func -corner ff
current_scenario func_tt

catch { set_scenario_status [get_scenarios func_tt] -active true -setup true  -hold false }
catch { set_scenario_status [get_scenarios func_ff] -active true -setup false -hold true  }

catch { set_parasitic_parameters -late_spec typical -early_spec typical -corners tt }
catch { set_parasitic_parameters -late_spec rcbest  -early_spec rcbest  -corners ff }

if {[file exists $SDC]} {
  puts "ICC2: read_sdc $SDC"
  read_sdc $SDC
} else {
  puts "WARN: no SDC, create_clock 2ns"
  create_clock -name $CLK_NAME -period 2.0 [get_ports $CLK_NAME]
  set_clock_uncertainty 0.10 [get_clocks $CLK_NAME]
}

# 把同一份 SDC 拷到 hold 角；没有 TLU+ 时仍用估计 RC
current_scenario func_ff
if {[file exists $SDC]} {
  catch { read_sdc $SDC }
} else {
  catch { create_clock -name $CLK_NAME -period 2.0 [get_ports $CLK_NAME] }
}
current_scenario func_tt

if {$USE_TSMC_SRAM} {
  set sram_ts [file join $LLC_ROOT syn dc sram_timing.tcl]
  if {[file exists $sram_ts]} {
    puts "ICC2: source $sram_ts"
    current_scenario func_tt
    catch { source $sram_ts }
    current_scenario func_ff
    catch { sram_ts_annotate }
    current_scenario func_tt
  }
}

# DC 的 dont_touch_network 会挡住 CTS。write_sdc 通常已经不带，这里再清一次。
catch { remove_dont_touch_network [get_clocks $CLK_NAME] }
catch { set_ideal_network -no_propagate [get_ports $CLK_NAME] }
catch { remove_ideal_network [get_ports $CLK_NAME] }

set sram_cs [get_cells -quiet -hierarchical -filter {ref_name =~ llc_sram*}]
if {$USE_TSMC_SRAM} {
  set sram_cs [get_cells -quiet -hierarchical -filter {ref_name =~ TS1N28*}]
}
if {[sizeof_collection $sram_cs] > 0} {
  catch { set_dont_touch $sram_cs }
  catch { set_fixed_objects $sram_cs }
  puts "ICC2: SRAM macros = [sizeof_collection $sram_cs]"
}

# -----------------------------------------------------------------------------
# 3. Floorplan + 摆单元
# -----------------------------------------------------------------------------

puts "ICC2: initialize_floorplan util=$CORE_UTIL"
if {![cts_try "initialize_floorplan 4-offset" {
  initialize_floorplan \
      -core_utilization $CORE_UTIL \
      -core_offset [list $CORE_OFFSET $CORE_OFFSET $CORE_OFFSET $CORE_OFFSET] \
      -flip_first_row true
}]} {
  if {![cts_try "initialize_floorplan scalar-offset" {
    initialize_floorplan -core_utilization $CORE_UTIL -core_offset $CORE_OFFSET
  }]} {
    puts "ERROR: initialize_floorplan failed"
    exit 2
  }
}

# SRAM 靠核左下：黑盒两颗并排；foundry 16 颗按 2 行 × 8 列（way × slice）。
if {[sizeof_collection $sram_cs] > 0} {
  set x0 [expr {$CORE_OFFSET + 0.28}]
  set y0 [expr {$CORE_OFFSET + 0.28}]
  if {$USE_TSMC_SRAM} {
    set col 0
    set row 0
    foreach_in_collection c $sram_cs {
      set x [expr {$x0 + $col * $SRAM_PITCH_X}]
      set y [expr {$y0 + $row * $SRAM_PITCH_Y}]
      cts_try "move SRAM [get_object_name $c] ($col,$row)" {
        move_objects -to [list $x $y] $c
      }
      catch { set_fixed_objects $c }
      incr col
      if {$col >= $SRAM_COLS} {
        set col 0
        incr row
      }
    }
  } else {
    set x $x0
    set y $y0
    foreach_in_collection c $sram_cs {
      cts_try "move SRAM [get_object_name $c]" {
        move_objects -to [list $x $y] $c
      }
      catch { set_fixed_objects $c }
      set x [expr {$x + 52.0}]
    }
  }
}

# -----------------------------------------------------------------------------
# 3b. IO pin：CTS 要 clk 有物理端子，否则树根被跳过
#     左 s_*（CPU）· 右 m_*（访存）· 上 APB · 下 clk/rst_n（躲开 SRAM）
# -----------------------------------------------------------------------------
puts "ICC2: place_pins"
cts_try "set_block_pin_constraints" {
  set_block_pin_constraints -self \
      -allowed_layers $PIN_LAYERS \
      -pin_spacing $PIN_SPACING \
      -pin_length 0.50
}

cts_try "pin clk" {
  set_individual_pin_constraints -ports [get_ports $CLK_NAME] \
      -sides 1 -offset $CLK_PIN_OFFSET -layers $CLK_PIN_LAYER -pin_spacing 2.0
}
if {[sizeof_collection [get_ports -quiet $RST_NAME]] > 0} {
  cts_try "pin $RST_NAME" {
    set_individual_pin_constraints -ports [get_ports $RST_NAME] \
        -sides 1 -offset [expr {$CLK_PIN_OFFSET + 8.0}] -layers M4 -pin_spacing 1.0
  }
}
if {[sizeof_collection [get_ports -quiet s_*]] > 0} {
  cts_try "pin s_* left" {
    set_individual_pin_constraints -ports [get_ports s_*] -sides 4
  }
}
if {[sizeof_collection [get_ports -quiet m_*]] > 0} {
  cts_try "pin m_* right" {
    set_individual_pin_constraints -ports [get_ports m_*] -sides 2
  }
}
if {[sizeof_collection [get_ports -quiet p*]] > 0} {
  cts_try "pin p* top" {
    set_individual_pin_constraints -ports [get_ports p*] -sides 3
  }
}

if {![cts_try "place_pins -self" { place_pins -self }]} {
  cts_try "place_pins clk then -self" {
    place_pins -ports [get_ports $CLK_NAME]
    place_pins -self
  }
}

set clk_bb [get_attribute -quiet [get_ports $CLK_NAME] bounding_box]
puts "ICC2: clk pin bbox = $clk_bb"
if {$clk_bb eq "" || $clk_bb eq "{}"} {
  puts "WARN: clk still has no pin shape, create_terminal on bottom edge"
  cts_try "create_terminal clk" {
    set x $CLK_PIN_OFFSET
    create_terminal -port [get_ports $CLK_NAME] -layer $CLK_PIN_LAYER \
        -bounding_box [list $x 0.0 [expr {$x + 0.14}] 0.50]
  }
  set clk_bb [get_attribute -quiet [get_ports $CLK_NAME] bounding_box]
  puts "ICC2: clk pin bbox (retry) = $clk_bb"
}

cts_try "connect_pg_net" { connect_pg_net -automatic }

# 时钟走线规则放到 place_opt 前，免得 OPT-902
catch { set_clock_routing_rules -default_rule -min_routing_layer M3 -max_routing_layer M6 }

puts "ICC2: place_opt"
if {![cts_try "place_opt" { place_opt }]} {
  puts "WARN: place_opt incomplete, fallback create_placement"
  if {![cts_try "create_placement + legalize" {
    create_placement
    legalize_placement
  }]} {
    puts "ERROR: placement failed"
    exit 2
  }
}

# 给 17 Place 章节留快照（CTS 还没开始）
if {$USE_TSMC_SRAM} {
  current_scenario func_tt
  cts_rpt [file join $RPT_DIR 00_place_qor.rpt] { report_qor }
  cts_rpt [file join $RPT_DIR 00_place_setup.rpt] {
    report_timing -delay max -max_paths 10 -nosplit
  }
  current_scenario func_ff
  cts_rpt [file join $RPT_DIR 00_place_hold.rpt] {
    report_timing -delay min -max_paths 10 -nosplit
  }
  current_scenario func_tt
  cts_try "save_block placed" { save_block }
}

# -----------------------------------------------------------------------------
# 4. CTS
# -----------------------------------------------------------------------------

# 只让 CKBD/CKND 进时钟树（与 TSMC 7T 时钟单元名一致）
cts_try "set_lib_cell_purpose cts" {
  set_lib_cell_purpose -include none [get_lib_cells */CKBD*]
  set_lib_cell_purpose -include none [get_lib_cells */CKND*]
  set_lib_cell_purpose -include cts  [get_lib_cells */CKBD*]
  set_lib_cell_purpose -include cts  [get_lib_cells */CKND*]
}

catch { set_app_options -name cts.compile.enable_local_skew -value true }
catch { set_app_options -name cts.common.max_fanout -value 32 }
catch { set_clock_tree_options -target_skew $TARGET_SKEW_NS }

puts "ICC2: clock_opt build_clock"
if {![cts_try "clock_opt -from build_clock -to build_clock" {
  clock_opt -from build_clock -to build_clock
}]} {
  puts "WARN: clock_opt -from build_clock incomplete, trying clock_opt"
  cts_try "clock_opt" { clock_opt }
}

# 传播时钟：STA 用真实树延迟
catch { set_propagated_clock [get_clocks $CLK_NAME] }
catch { set_propagated_clock [all_clocks] }

# -----------------------------------------------------------------------------
# 5. 写出 + 报告
# -----------------------------------------------------------------------------

cts_try "save_block" { save_block }
cts_try "save_lib"   { save_lib }

cts_try "write_verilog" {
  write_verilog -hierarchy all [file join $NET_DIR ${TOP_MODULE}.cts.v]
}
cts_try "write_sdc" {
  write_sdc -output [file join $NET_DIR ${TOP_MODULE}.cts.sdc]
}

current_scenario func_tt
cts_rpt [file join $RPT_DIR pin_placement.rpt] {
  if {[catch { report_pin_placement }]} {
    report_attribute -application [get_ports *]
  }
}
cts_rpt [file join $RPT_DIR qor.rpt]            { report_qor }
cts_rpt [file join $RPT_DIR clock_qor.rpt]      { report_clock_qor }
cts_rpt [file join $RPT_DIR clock_tree.rpt] {
  if {[catch { report_clock_qor -type structure }]} {
    report_clock_qor
  }
}
cts_rpt [file join $RPT_DIR clock_skew.rpt] {
  if {[catch { report_clock_qor -type skew }]} {
    catch { report_clock_timing -type skew }
  }
}
cts_rpt [file join $RPT_DIR clock_latency.rpt] {
  if {[catch { report_clock_qor -type latency }]} {
    catch { report_clock_timing -type latency }
  }
}
cts_rpt [file join $RPT_DIR timing_setup.rpt] {
  report_timing -delay max -max_paths 20 -nosplit
}
current_scenario func_ff
cts_rpt [file join $RPT_DIR timing_hold.rpt] {
  report_timing -delay min -max_paths 20 -nosplit
}
current_scenario func_tt
cts_rpt [file join $RPT_DIR violations.rpt] {
  report_constraints -all_violators
}

puts "============================================================"
puts " CTS done. Reports : $RPT_DIR"
puts " Netlist           : $NET_DIR/${TOP_MODULE}.cts.v"
puts "============================================================"
exit 0
