# 打开已保存的 llc_top 版图。用法：
#   source setup.sh
#   icc2_shell -gui -f syn/icc/open_gui.tcl
# 宏版布线：
#   icc2_shell -gui -x 'set LIB_NAME llc_lib_tsram_route' -f syn/icc/open_gui.tcl
set script_dir [file dirname [file normalize [info script]]]
set LLC_ROOT   [file normalize [file join $script_dir ../..]]
if {![info exists LIB_NAME]} { set LIB_NAME llc_lib }
set LIB_PATH   [file join $LLC_ROOT syn icc work $LIB_NAME]

if {![file exists $LIB_PATH]} {
  puts "ERROR: missing $LIB_PATH"
  exit 1
}

puts "ICC2 GUI: open_lib $LIB_PATH"
open_lib $LIB_PATH
open_block llc_top
current_block llc_top
catch { start_gui }
catch { gui_zoom -window [gui_get_current_window -types Layout] -fit }
set macros [get_cells -quiet -hierarchical -filter {ref_name =~ TS1N28*}]
if {[sizeof_collection $macros] > 0} {
  catch { change_selection $macros }
  puts "ICC2 GUI: selected [sizeof_collection $macros] TS1N28 macros (Fit 看核；左下 2x8)。"
} else {
  puts "ICC2 GUI: block llc_top. Fit 看核；搜 ZCTS 看时钟树。"
}
