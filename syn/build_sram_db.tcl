# =============================================================================
# 把 TSMC SRAM NLDM .lib 编成 .db，给 DC / ICC2 / PT link。
# 运行：dc_shell -no_gui -f syn/icc/build_sram_db.tcl
# =============================================================================

set SRAM_ROOT "/home/ray/ic/a9soc/lib/mem/macros/tohuaxun_20190403/tsn28hpcpd127spsram_20120200_180a/ts1n28hpcphvtb128x32m4swbaso_180a"
set OUT_DIR   "/home/ray/ic/cell_lib/sram"
file mkdir $OUT_DIR

proc sram_lib2db {libpath dbpath} {
  puts "LM: read_lib $libpath"
  if {[catch {read_lib $libpath} err]} {
    puts "ERROR: read_lib ($err)"
    return 0
  }
  set libs [get_libs *]
  set lib  [lindex $libs end]
  puts "LM: write_lib $lib -> $dbpath"
  if {[catch {write_lib $lib -format db -output $dbpath} err]} {
    puts "ERROR: write_lib ($err)"
    return 0
  }
  catch { remove_lib $lib }
  return 1
}

set tt_lib [file join $SRAM_ROOT NLDM ts1n28hpcphvtb128x32m4swbaso_180a_tt0p9v25c.lib]
set ff_lib [file join $SRAM_ROOT NLDM ts1n28hpcphvtb128x32m4swbaso_180a_ffg0p99v0c.lib]
set tt_db  [file join $OUT_DIR ts1n28hpcphvtb128x32m4swbaso_180a_tt0p9v25c.db]
set ff_db  [file join $OUT_DIR ts1n28hpcphvtb128x32m4swbaso_180a_ffg0p99v0c.db]

foreach pair [list [list $tt_lib $tt_db] [list $ff_lib $ff_db]] {
  set src [lindex $pair 0]
  set dst [lindex $pair 1]
  if {![file exists $src]} {
    puts "ERROR: missing $src"
    exit 1
  }
  if {[file exists $dst] && [file mtime $dst] >= [file mtime $src]} {
    puts "LM: skip existing $dst"
    continue
  }
  if {![sram_lib2db $src $dst]} {
    exit 1
  }
}

puts "LM done: $OUT_DIR"
exit 0
