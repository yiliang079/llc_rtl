# TSMC SRAM 宏版布线。工作库 llc_lib_tsram_route（由 run_tsram_route.sh 从 CTS 库拷来）。
set USE_TSMC_SRAM 1
source [file join [file dirname [file normalize [info script]]] run_route.tcl]
