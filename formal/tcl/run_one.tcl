# Prove one FPV wrapper.
#   jg -fpv -batch -tcl tcl/run_one.tcl -define TOP llc_rr_arb_fpv -define TAG arb
if {![info exists FORMAL] || $FORMAL eq ""} {
  set FORMAL [file normalize [file join [file dirname [file normalize [info script]]] ..]]
}
source [file join $FORMAL tcl common.tcl]

if {![info exists TOP]} { set TOP llc_rr_arb_fpv }
if {![info exists TAG]} { set TAG $TOP }
if {![info exists CLK]} { set CLK clk }
if {![info exists RSTN]} { set RSTN rst_n }

puts "LLC_FPV unit TOP=$TOP TAG=$TAG FORMAL=$FORMAL"
cd $FORMAL

catch { set_proofgrid_bridge off }
analyze -sv12 -f [file join $FORMAL filelist_unit.f]
# llc_cross_split: span is 9-bit (max 511) so the byte loop needs >511.
if {[catch {elaborate -top $TOP -non_constant_loop_limit 512}]} {
  elaborate -top $TOP -non_constant_loop_limit 1024
}
llc_clock_reset $CLK $RSTN

if {$TOP eq "llc_atomic_alu_fpv"} {
  catch { stopat -module llc_fp32_alu }
}

get_design_info
llc_prove_and_report $TAG
exit 0
