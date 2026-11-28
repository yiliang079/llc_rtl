# Last Level Cache (LLC) — SystemVerilog
# Primary simulator: Verilator. Also compatible with Questa/VCS.

TOP      := tb_llc
RTL_DIR  := rtl
TB_DIR   := tb
BUILD    := build

VERILATOR ?= verilator
VFLAGS    := -sv --binary --timing --trace --top-module $(TOP) \
             -I$(RTL_DIR)/include \
             -Wno-WIDTH -Wno-UNOPTFLAT -Wno-CASEINCOMPLETE -Wno-TIMESCALEMOD \
             -Wno-UNPACKED -Wno-BLKANDNBLK -Wno-SYNCASYNCNET \
             --unroll-count 1024

SRCS := \
	$(RTL_DIR)/include/llc_pkg.sv \
	$(RTL_DIR)/llc_sram_1rw.sv \
	$(RTL_DIR)/llc_fifo.sv \
	$(RTL_DIR)/llc_plru.sv \
	$(RTL_DIR)/llc_fp32_alu.sv \
	$(RTL_DIR)/llc_atomic_alu.sv \
	$(RTL_DIR)/llc_tag_array.sv \
	$(RTL_DIR)/llc_data_array.sv \
	$(RTL_DIR)/llc_rr_arb.sv \
	$(RTL_DIR)/llc_csr.sv \
	$(RTL_DIR)/llc_id_reorder.sv \
	$(RTL_DIR)/llc_cross_split.sv \
	$(RTL_DIR)/llc_axi_slave.sv \
	$(RTL_DIR)/llc_axi_master.sv \
	$(RTL_DIR)/llc_mem_arb.sv \
	$(RTL_DIR)/llc_bank.sv \
	$(RTL_DIR)/llc_top.sv \
	$(TB_DIR)/axi_ddr_model.sv \
	$(TB_DIR)/tb_llc.sv

.PHONY: all sim lint clean vip-list vip-gate vip-gls spyglass formal

# Synopsys AXI VIP UVM TB（需 DESIGNWARE_HOME + VCS）
vip-list:
	$(MAKE) -C tb_axi_vip list

vip-gate:
	$(MAKE) -C tb_axi_vip gate-smoke

vip-gls:
	$(MAKE) -C tb_axi_vip gate-gls

all: sim

$(BUILD)/V$(TOP): $(SRCS)
	mkdir -p $(BUILD)
	$(VERILATOR) $(VFLAGS) -Mdir $(BUILD) $(SRCS)

sim: $(BUILD)/V$(TOP)
	./$(BUILD)/V$(TOP)

# Verilator --lint-only if VERILATOR is installed (optional; WSL image may not have it)
lint:
	@if command -v $(VERILATOR) >/dev/null 2>&1; then \
	  $(VERILATOR) --lint-only -sv -I$(RTL_DIR)/include $(RTL_DIR)/include/llc_pkg.sv \
	    $(filter-out $(TB_DIR)/%,$(SRCS)) --top-module llc_top \
	    -Wno-WIDTH -Wno-UNOPTFLAT -Wno-CASEINCOMPLETE; \
	else \
	  echo "Verilator not found; use: bash lint/scripts/run_lint.sh"; \
	fi

# VCS vlogan + SpyGlass (setup.sh is sourced by the script if needed)
spyglass:
	bash lint/scripts/run_lint.sh

# Cadence JasperGold FPV（见 formal/ 与 docs/23_formal.html）
formal:
	$(MAKE) -C formal prove

clean:
	rm -rf $(BUILD)
