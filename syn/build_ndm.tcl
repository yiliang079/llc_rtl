# =============================================================================
# 文件：syn/icc/build_ndm.tcl
# 作用：用 icc2_lm_shell 把 7T SVT LEF + TT/FF .db 打成 NDM，给 CTS 当 ref_lib。
# 运行：icc2_lm_shell -batch -f syn/icc/build_ndm.tcl
# =============================================================================

set script_dir [file dirname [file normalize [info script]]]
set LLC_ROOT   [file normalize [file join $script_dir ../..]]
source [file join $script_dir defaults.tcl]

set NDM_DIR [file join $TECH_DB_DIR ndm]
file mkdir $NDM_DIR
set NDM_OUT [file join $NDM_DIR tcbn28hpcplusbwp7t40p140.ndm]

if {[file exists $NDM_OUT]} {
  puts "NDM already exists: $NDM_OUT"
  exit 0
}

foreach f [list \
    [file join $TECH_DB_DIR $TECH_TT] \
    [file join $TECH_DB_DIR $TECH_FF] \
    $TECH_TF $TECH_LEF] {
  if {![file exists $f]} {
    puts "ERROR: missing $f"
    exit 1
  }
}

set site_lef [file join $script_dir site.lef]
set work [file join $LLC_ROOT syn icc work ndm_build]
file mkdir $work
cd $work

puts "LM: create_workspace  tf=$TECH_TF"
# normal：同一套单元、TT/FF 两个 .db + LEF，写出带时序的 ref NDM
create_workspace -flow normal -technology $TECH_TF tcbn28_7t_ws
set_app_options -name lib.workspace.keep_all_physical_cells -value true

puts "LM: read_lef site + stdcell"
read_lef $site_lef
read_lef $TECH_LEF

puts "LM: read_db TT + FF"
read_db [file join $TECH_DB_DIR $TECH_TT]
read_db [file join $TECH_DB_DIR $TECH_FF]

if {[catch {check_workspace} err]} {
  puts "WARN: check_workspace ($err)"
}

puts "LM: commit_workspace -> $NDM_OUT"
commit_workspace -output $NDM_OUT
puts "LM done: $NDM_OUT"
exit 0
