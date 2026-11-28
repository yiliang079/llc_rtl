# TSMC SRAM 宏版增量 route_opt。工作库 llc_lib_tsram_incr
# （由 run_tsram_incr_route.sh 从 llc_lib_tsram_route 拷来，不删源库）。
set USE_TSMC_SRAM 1
set INCR_LIB_NAME llc_lib_tsram_incr
source [file join [file dirname [file normalize [info script]]] run_incr_route.tcl]
