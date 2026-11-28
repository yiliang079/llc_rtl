# =============================================================================
# 文件：syn/icc/defaults.tcl
# 作用：ICC2 布局 + CTS 旋钮。run_cts.tcl 先 source 本文件。
# 与 DC 对齐：同一套 7T SVT TT/FF、clk=2.00 ns、SMOKE 网表。
# =============================================================================

if {![info exists TOP_MODULE]}     { set TOP_MODULE     llc_top }
if {![info exists CLK_NAME]}       { set CLK_NAME       clk }
if {![info exists CORE_UTIL]}      { set CORE_UTIL      0.70 }
if {![info exists TARGET_SKEW_NS]} { set TARGET_SKEW_NS 0.050 }
if {![info exists MAX_CORES]}      { set MAX_CORES      8 }
if {![info exists CORE_OFFSET]}    { set CORE_OFFSET    4.0 }

# Block 端子（无 IO 库）。边号 1底 2右 3顶 4左。clk 钉底边中段，躲开左下 SRAM。
if {![info exists PIN_LAYERS]}     { set PIN_LAYERS     {M4 M5 M6} }
if {![info exists CLK_PIN_LAYER]}  { set CLK_PIN_LAYER  M5 }
if {![info exists CLK_PIN_OFFSET]} { set CLK_PIN_OFFSET 160.0 }
if {![info exists PIN_SPACING]}    { set PIN_SPACING    0.20 }
if {![info exists RST_NAME]}       { set RST_NAME       rst_n }

# 布线（run_route.tcl）。时钟走 M3–M6：M1/M2 是 7T 标准单元轨道。
if {![info exists CLK_MIN_LAYER]}  { set CLK_MIN_LAYER  M3 }
if {![info exists CLK_MAX_LAYER]}  { set CLK_MAX_LAYER  M6 }
if {![info exists ROUTE_LIB_NAME]} { set ROUTE_LIB_NAME llc_lib_route }

# TSMC 128×32 SRAM 宏（8 切成 256 bit）。默认关：旧 SMOKE 仍用 sram_bb.lef / llc_lib。
# 打开：bash syn/scripts/run_tsram_*.sh 会 -x 'set USE_TSMC_SRAM 1'
if {![info exists USE_TSMC_SRAM]}  { set USE_TSMC_SRAM  0 }
if {![info exists LIB_NAME]}       { set LIB_NAME       llc_lib }
if {![info exists TECH_SRAM_DB_DIR]} {
  set TECH_SRAM_DB_DIR "/home/ray/ic/cell_lib/sram"
}
if {![info exists TECH_SRAM_TT]} {
  set TECH_SRAM_TT "ts1n28hpcphvtb128x32m4swbaso_180a_tt0p9v25c.db"
}
if {![info exists TECH_SRAM_FF]} {
  set TECH_SRAM_FF "ts1n28hpcphvtb128x32m4swbaso_180a_ffg0p99v0c.db"
}
if {![info exists TECH_SRAM_LEF]} {
  set TECH_SRAM_LEF [file join $TECH_SRAM_DB_DIR ts1n28hpcphvtb128x32m4swbaso_180a.lef]
}
if {![info exists TECH_SRAM_NDM]} {
  set TECH_SRAM_NDM [file join $TECH_SRAM_DB_DIR ts1n28hpcphvtb128x32m4swbaso_180a.ndm]
}
if {![info exists SRAM_PITCH_X]}   { set SRAM_PITCH_X   29.12 }
if {![info exists SRAM_PITCH_Y]}   { set SRAM_PITCH_Y   94.50 }
if {![info exists SRAM_COLS]}      { set SRAM_COLS      8 }

# 与 DC syn/dc/tech.tcl 同一套本机路径
if {![info exists TECH_DB_DIR]} {
  set TECH_DB_DIR "/home/ray/ic/cell_lib"
}
if {![info exists TECH_TT]} {
  set TECH_TT "tcbn28hpcplusbwp7t40p140tt0p9v25c.db"
}
if {![info exists TECH_FF]} {
  set TECH_FF "tcbn28hpcplusbwp7t40p140ffg0p88v0c.db"
}
if {![info exists TECH_TF]} {
  set TECH_TF [file join $TECH_DB_DIR tf tsmcn28_9lm4X2Y2RUTRDL_7t.tf]
}
if {![info exists TECH_LEF]} {
  set TECH_LEF [file join $TECH_DB_DIR lef tcbn28hpcplusbwp7t40p140.lef]
}
if {![info exists TECH_NDM]} {
  set TECH_NDM [file join $TECH_DB_DIR ndm tcbn28hpcplusbwp7t40p140.ndm]
}
if {![info exists TECH_TLUP_TYP]} {
  set TECH_TLUP_TYP [file join $TECH_DB_DIR tlup cln28hpc+_1p09m+ut-alrdl_4x2y2r_typical.tluplus]
}
if {![info exists TECH_TLUP_RCB]} {
  set TECH_TLUP_RCB [file join $TECH_DB_DIR tlup cln28hpc+_1p09m+ut-alrdl_4x2y2r_rcbest.tluplus]
}
if {![info exists TECH_TLUP_MAP]} {
  set TECH_TLUP_MAP [file join $TECH_DB_DIR tlup tsmcn28_9lm4X2Y2R.tlup.map]
}
