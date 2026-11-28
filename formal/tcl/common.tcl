# Shared JG helpers. Sourced by run_one.tcl / run_top.tcl.

if {![info exists FORMAL]} {
  set FORMAL [file normalize [file join [file dirname [info script]] ..]]
}
if {![info exists LLC_ROOT]} {
  set LLC_ROOT [file normalize [file join $FORMAL ..]]
}

proc llc_clock_reset {clk rstn} {
  clock $clk
  reset ~$rstn
}

proc llc_prove_and_report {tag} {
  global FORMAL
  set outdir [file join $FORMAL work $tag]
  file mkdir $outdir
  # WSL: jg_bridge websocket handshake often fails. Prove without the bridge.
  catch { set_proofgrid_bridge off }
  catch { set_prove_orchestration off }
  catch { set_engine_mode {B} }
  catch { set_proofgrid_mode local }
  catch { set_proofgrid_max_local_jobs 1 }
  if {[catch {set_prove_time_limit 2m}]} {}
  if {[catch {set_max_trace_length 32}]} {}
  if {[catch { prove -all -engine_mode {B} }]} {}
  # B is BMC. Next-state |=> leftovers need induction; Ht hits max_trace immediately.
  if {[catch {set_max_trace_length 0}]} {}
  if {[catch { prove -all -engine_mode {I} }]} {
    catch { prove -all }
  }
  set rpt [file join $outdir prove.rpt]
  redirect -file $rpt -force { report }
  puts "LLC_FPV report: $rpt"
  llc_check_report $rpt
}

proc llc_check_report {rpt} {
  set fh [open $rpt r]
  set txt [read $fh]
  close $fh
  set ncex 0
  set nunk 0
  set section ""
  foreach line [split $txt "\n"] {
    if {[regexp {assertions} $line]} { set section assert }
    if {[regexp {covers} $line]} { set section cover }
    if {$section eq "assert" && [regexp {-\s+cex\s+:\s+([1-9][0-9]*)} $line -> n]} {
      incr ncex $n
    }
    if {$section eq "assert" && [regexp {-\s+unknown\s+:\s+([1-9][0-9]*)} $line -> n]} {
      incr nunk $n
    }
    if {$section eq "assert" && [regexp {-\s+undetermined\s+:\s+([1-9][0-9]*)} $line -> n]} {
      incr nunk $n
    }
    if {[regexp {^\[[0-9]+\]\s+\S+\s+(unprocessed|unknown|undetermined|cex)\y} $line]} {
      if {![regexp {:precondition} $line] && ![regexp {\.c_} $line]} {
        incr nunk
        puts "LLC_FPV open: $line"
      }
    }
  }
  if {$ncex > 0 || $nunk > 0} {
    puts "LLC_FPV FAIL: cex=$ncex unknown/undetermined=$nunk  ($rpt)"
    exit 1
  }
  puts "LLC_FPV PASS: all assertions proven  ($rpt)"
}
