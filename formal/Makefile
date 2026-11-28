# JasperGold FPV for LLC.
#   source ../setup.sh   # adds jg to PATH if needed
#   make prove           # unit suite (must pass)
#   make prove-top       # llc_top smoke, SRAM stopat
#   make gui UNIT=arb    # interactive

FORMAL   := $(abspath .)
LLC_ROOT := $(abspath ..)
JG       ?= jg
JGFLAGS  := -fpv -batch -no_jges -acquire_proj -no_wait
WORKDIR  := $(FORMAL)/work
# Cadence license is not Synopsys LM_LICENSE_FILE. Source the IC Jasper env
# so CDS_LIC_FILE=5280@127.0.0.1 and CDS_LIC_ONLY=1 (see /home/ray/ic/setup_jasper.sh).
JASPER_SETUP ?= /home/ray/ic/setup_jasper.sh
ifneq ($(wildcard $(JASPER_SETUP)),)
  JG_ENV := set +u && JASPER_SETUP_QUIET=1 source $(JASPER_SETUP) && \
    export JASPER_KERNEL_CHECK=0 JASPER_COMM_LOCAL_SERVERNAME=127.0.0.1 &&
else
  JG_ENV :=
endif

UNITS := arb fifo plru alu csr split addr
UNIT_TOP_arb   := llc_rr_arb_fpv
UNIT_TOP_fifo  := llc_fifo_fpv
UNIT_TOP_plru  := llc_plru_fpv
UNIT_TOP_alu   := llc_atomic_alu_fpv
UNIT_TOP_csr   := llc_csr_fpv
UNIT_TOP_split := llc_cross_split_fpv
UNIT_TOP_addr  := llc_addr_fpv

.PHONY: all prove prove-top prove-all gui summary clean help $(addprefix prove-,$(UNITS))

all: prove

help:
	@echo "make prove          unit FPV: $(UNITS)"
	@echo "make prove-top      llc_top + SRAM stopat"
	@echo "make prove-all      units then top"
	@echo "make gui UNIT=arb   interactive JG"
	@echo "make summary        collect prove.rpt"

define RUN_UNIT
prove-$(1):
	@mkdir -p $(WORKDIR)/$(1)
	@rm -rf $(WORKDIR)/$(1)/jgproject
	$(JG_ENV) $(JG) $(JGFLAGS) -proj $(WORKDIR)/$(1)/jgproject \
	  -tcl $(FORMAL)/tcl/run_one.tcl \
	  -define FORMAL $(FORMAL) \
	  -define TOP $(UNIT_TOP_$(1)) \
	  -define TAG $(1)
endef
$(foreach u,$(UNITS),$(eval $(call RUN_UNIT,$(u))))

prove: $(addprefix prove-,$(UNITS))
	@$(MAKE) --no-print-directory summary

prove-top:
	@mkdir -p $(WORKDIR)/top
	@rm -rf $(WORKDIR)/top/jgproject
	$(JG_ENV) $(JG) $(JGFLAGS) -proj $(WORKDIR)/top/jgproject \
	  -tcl $(FORMAL)/tcl/run_top.tcl \
	  -define FORMAL $(FORMAL) \
	  -define TAG top

prove-all: prove prove-top

UNIT ?= arb
gui:
	$(JG_ENV) $(JG) -fpv -proj $(WORKDIR)/$(UNIT)/jgproject \
	  -tcl $(FORMAL)/tcl/run_one.tcl \
	  -define FORMAL $(FORMAL) \
	  -define TOP $(UNIT_TOP_$(UNIT)) \
	  -define TAG $(UNIT)

summary:
	@echo "==== LLC FPV reports ===="
	@ok=0; fail=0; \
	for u in $(UNITS) top; do \
	  f=$(WORKDIR)/$$u/prove.rpt; \
	  if [ -f $$f ]; then \
	    echo "-- $$u --"; \
	    grep -E -i 'proven|cex|undetermined|unreachable|covered' $$f | head -40 || true; \
	    if grep -E -i 'cex|falsified' $$f >/dev/null; then fail=$$((fail+1)); \
	    else ok=$$((ok+1)); fi; \
	  fi; \
	done; \
	echo "reports with no cex: $$ok   with cex: $$fail"

clean:
	rm -rf $(WORKDIR)
