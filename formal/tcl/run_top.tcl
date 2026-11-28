# Smoke FPV on llc_top (LLC_SYN_SMOKE). SRAM outputs are stopat'd.
if {![info exists FORMAL] || $FORMAL eq ""} {
  set FORMAL [file normalize [file join [file dirname [file normalize [info script]]] ..]]
}
source [file join $FORMAL tcl common.tcl]

if {![info exists TAG]} { set TAG top }

puts "LLC_FPV top TAG=$TAG FORMAL=$FORMAL"
cd $FORMAL

catch { set_proofgrid_bridge off }
analyze -sv12 -f [file join $FORMAL filelist_top.f]
if {[catch {elaborate -top llc_top -non_constant_loop_limit 512}]} {
  elaborate -top llc_top -non_constant_loop_limit 1024
}
clock clk
reset ~rst_n

catch { stopat -module llc_sram_1rw }

get_design_info
llc_prove_and_report $TAG
exit 0
