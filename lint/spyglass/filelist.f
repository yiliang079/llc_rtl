# SpyGlass / VCS lint filelist. Paths relative to LLC_ROOT.
# SRAM uses the synthesis black box so 2MB mem[] is not elaborated.
# llc_pkg.sv first, llc_top.sv last.
syn/rtl_bb/llc_sram_1rw.sv
rtl/include/llc_pkg.sv
rtl/llc_fifo.sv
rtl/llc_plru.sv
rtl/llc_fp32_alu.sv
rtl/llc_atomic_alu.sv
rtl/llc_tag_array.sv
rtl/llc_data_array.sv
rtl/llc_rr_arb.sv
rtl/llc_csr.sv
rtl/llc_id_reorder.sv
rtl/llc_cross_split.sv
rtl/llc_axi_slave.sv
rtl/llc_axi_master.sv
rtl/llc_mem_arb.sv
rtl/llc_bank.sv
rtl/llc_top.sv
