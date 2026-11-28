# TSMC SRAM 宏版 CTS。独立库 llc_lib_tsram，不删 GUI 正在看的 llc_lib。
set USE_TSMC_SRAM 1
source [file join [file dirname [file normalize [info script]]] run_cts.tcl]
