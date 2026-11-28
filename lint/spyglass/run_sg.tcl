# SpyGlass RTL lint (batch). Invoked from lint/work:
#   sg_shell -tcl ../spyglass/run_sg.tcl
#
# Goals (GuideWare latest / block / initial_rtl):
#   lint/lint_rtl                 coding + synthesizability
#   adv_lint/adv_lint_struct      combo loops, latches, FSM
#   cdc/clock_reset_integrity     clock/reset structure (single-clock still useful)

set script_dir [file dirname [file normalize [info script]]]
set LLC_ROOT   [file normalize [file join $script_dir ../..]]
set RPT_DIR    [file join $LLC_ROOT lint reports]
set LOG_DIR    [file join $LLC_ROOT lint logs]
file mkdir $RPT_DIR
file mkdir $LOG_DIR

if {![info exists env(SPYGLASS_HOME)] || $env(SPYGLASS_HOME) eq ""} {
  puts "ERROR: SPYGLASS_HOME is not set. source setup.sh first."
  exit 1
}
set GW [file join $env(SPYGLASS_HOME) GuideWare latest block initial_rtl]
if {![file isdirectory $GW]} {
  puts "ERROR: missing GuideWare at $GW"
  exit 1
}

new_project llc_lint -force

set_option language_mode mixed
set_option enableSV yes
set_option top llc_top
set_option incdir [list \
    [file join $LLC_ROOT rtl] \
    [file join $LLC_ROOT rtl include] \
    [file join $LLC_ROOT syn rtl_bb]]
set_option define {SYNTHESIS}
set_option enable_save_restore no
# 默认 mthresh=4096：tag/ROB/bank 命令结构体会被当成黑盒，llc_top 端口丢失，
# SGDC 的 clock/reset 全部 Fatal。1Mbit 覆盖 tag meta（~73k）和 ROB。
set_option mthresh 1048576
# 数据 SRAM 空壳：不要展开 mem[]，和 DC 一样当宏。
set_option stop {llc_sram_1rw}
set_option handlememory yes

set abs_f [file join $LOG_DIR filelist.abs.f]
set fo [open $abs_f w]
set fl [open [file join $script_dir filelist.f] r]
while {[gets $fl line] >= 0} {
  set line [string trim $line]
  if {$line eq "" || [string match "#*" $line]} { continue }
  set f [file join $LLC_ROOT $line]
  if {![file exists $f]} {
    puts "ERROR: missing $f"
    exit 1
  }
  puts "READ $f"
  puts $fo $f
}
close $fl
close $fo
read_file -type sourcelist $abs_f

read_file -type sgdc [file join $script_dir llc.sgdc]
current_methodology $GW

proc llc_run_goal {goal rpt_dir} {
  set safe [string map {/ _} $goal]
  set out  [file join $rpt_dir ${safe}.moresimple.rpt]
  puts "============================================================"
  puts " GOAL $goal"
  puts "============================================================"
  if {[catch {
    current_goal $goal
    run_goal
    write_report moresimple > $out
    write_report summary > [file join $rpt_dir ${safe}.summary.rpt]
  } err]} {
    puts "WARN: goal $goal failed: $err"
    set fh [open $out w]
    puts $fh "GOAL FAILED: $goal"
    puts $fh $err
    close $fh
    return 1
  }
  puts "WROTE $out"
  return 0
}

set nfail 0
incr nfail [llc_run_goal lint/lint_rtl $RPT_DIR]
incr nfail [llc_run_goal adv_lint/adv_lint_struct $RPT_DIR]
incr nfail [llc_run_goal cdc/clock_reset_integrity $RPT_DIR]

puts "============================================================"
puts " SpyGlass done. failed_goals=$nfail"
puts " Reports: $RPT_DIR"
puts "============================================================"
exit
