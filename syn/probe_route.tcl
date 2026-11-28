# Probe: reopen CTS block and print clock_opt stages. No P&R.
set LLC_ROOT /home/ray/ic/LLC
set LIB_PATH [file join $LLC_ROOT syn icc work llc_lib]
open_lib $LIB_PATH
open_block llc_top -read
current_block llc_top
puts "PROBE: block=[get_object_name [current_block]]"
puts "PROBE: scenarios=[get_object_name [get_scenarios]]"
puts "PROBE: clock_opt -list_only"
if {[catch {clock_opt -list_only} err]} {
  puts "PROBE: clock_opt -list_only failed ($err)"
}
puts "PROBE: route_opt -list_only"
if {[catch {route_opt -list_only} err]} {
  puts "PROBE: route_opt -list_only failed ($err)"
}
exit 0
