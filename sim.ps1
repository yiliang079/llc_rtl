# PowerShell helper for Verilator on Windows
$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $Root
New-Item -ItemType Directory -Force -Path "build" | Out-Null

$srcs = @(
  "rtl/include/llc_pkg.sv",
  "rtl/llc_sram_1rw.sv",
  "rtl/llc_fifo.sv",
  "rtl/llc_plru.sv",
  "rtl/llc_fp32_alu.sv",
  "rtl/llc_atomic_alu.sv",
  "rtl/llc_tag_array.sv",
  "rtl/llc_data_array.sv",
  "rtl/llc_rr_arb.sv",
  "rtl/llc_csr.sv",
  "rtl/llc_id_reorder.sv",
  "rtl/llc_cross_split.sv",
  "rtl/llc_axi_slave.sv",
  "rtl/llc_axi_master.sv",
  "rtl/llc_mem_arb.sv",
  "rtl/llc_bank.sv",
  "rtl/llc_top.sv",
  "tb/axi_ddr_model.sv",
  "tb/tb_llc.sv"
)

$vflags = @(
  "-sv", "--binary", "--timing", "--trace",
  "--top-module", "tb_llc",
  "-Irtl/include",
  "-Wno-WIDTH", "-Wno-UNOPTFLAT", "-Wno-CASEINCOMPLETE", "-Wno-TIMESCALEMOD",
  "-Wno-UNPACKED", "-Wno-BLKANDNBLK", "-Wno-SYNCASYNCNET",
  "--unroll-count", "1024",
  "-Mdir", "build"
)

Write-Host "Running Verilator..."
& verilator @vflags @srcs
if ($LASTEXITCODE -ne 0) { throw "Verilator failed" }
Write-Host "Running simulation..."
& .\build\Vtb_llc
