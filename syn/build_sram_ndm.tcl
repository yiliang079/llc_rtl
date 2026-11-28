# =============================================================================
# SRAM 宏 NDM：foundry LEF。Liberty 需要 lc_shell（本机未装，LCSH-3 / LMUI-018）。
# 物理视图足够 place / CTS / route 摆宏。时序用 syn/dc/sram_timing.tcl 反标。
# 运行：bash syn/scripts/build_sram_libs.sh
# =============================================================================

set script_dir [file dirname [file normalize [info script]]]
set LLC_ROOT   [file normalize [file join $script_dir ../..]]
source [file join $script_dir defaults.tcl]

set SRAM_LEF $TECH_SRAM_LEF
set NDM_OUT  $TECH_SRAM_NDM

foreach f [list $SRAM_LEF $TECH_TF] {
  if {![file exists $f]} {
    puts "ERROR: missing $f"
    exit 1
  }
}

file mkdir [file dirname $NDM_OUT]
set work [file join $LLC_ROOT syn icc work ndm_sram_build]
file mkdir $work
cd $work

puts "LM: create_workspace SRAM physical (LEF only)  tf=$TECH_TF"
create_workspace -flow physical -technology $TECH_TF tsram_ws
set_app_options -name lib.workspace.keep_all_physical_cells -value true
catch { set_app_options -name lib.workspace.allow_missing_related_pg_pins -value true }

puts "LM: read_lef $SRAM_LEF"
read_lef $SRAM_LEF

if {[catch {check_workspace} err]} {
  puts "WARN: check_workspace ($err)"
}

if {[file exists $NDM_OUT]} {
  puts "LM: remove old NDM $NDM_OUT"
  file delete -force $NDM_OUT
}

puts "LM: commit_workspace -> $NDM_OUT"
commit_workspace -output $NDM_OUT
puts "LM done: $NDM_OUT"
exit 0
