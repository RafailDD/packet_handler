# verif/uvm/Makefile — open-source UVM verification environment for
# packet_handler (IEEE 1800.2 UVM on Verilator, xezim when supported).
#
# Main targets:
#   make deps            : fetch the pinned Accellera UVM 1800.2 library
#   make verilator       : build + run one test on Verilator
#                          (TEST=smoke_test SEED=1 NUM_PACKETS=300)
#   make regress SEEDS=N : full regression (base/smoke/random x N seeds),
#                          summary + merged functional/code coverage in reports/
#   make xezim           : run one test on xezim (XEZIM=/path/to/xezim)
#   make cov-probe       : probe whether the pinned Verilator supports covergroups
#   make clean

# ---- tool setup (mirrors the root Makefile / CI: Verilator v5.052+ container,
# ---- Accellera UVM 1800.2, xezim 0.11.6) ----
SHELL := /bin/bash
.SHELLFLAGS := -o pipefail -c
VERILATOR   ?= verilator
XEZIM       ?= xezim
VERILATOR_FLAGS := --binary -j 2 --timing -Wall -Wno-fatal --top-module tb_top -CFLAGS -O0
COV_FLAG    :=
ifeq ($(COV),1)
  COV_FLAG := --coverage
endif

SRAM ?= 0
ifeq ($(SRAM),1)
  SRAM_FLAG := +define+PH_SKY130_SRAM
  OBJ_DIR ?= obj_dir_sram
else
  SRAM_FLAG :=
  OBJ_DIR ?= obj_dir
endif

# ---- pinned Accellera UVM 1800.2-2020 library (uvm-core, tag + commit) ----
UVM_TAG    ?= 2020.3.1
UVM_COMMIT ?= 78c06547a2a0a29b3dc9dcafae62b75b2ff61544
BUILD_DIR  := build
UVM_CORE   := $(BUILD_DIR)/uvm-core
UVM_INC    := -I$(UVM_CORE)/src -I$(UVM_CORE)/src/macros
UVM_SRC    := $(UVM_CORE)/src/uvm_pkg.sv

# ---- testbench sources (DUT compiled as a black box, ports only) ----
TB_SRC := packet_if.sv ph_rand_pkg.sv ph_vif_pkg.sv ph_items_pkg.sv \
          sva/port_sva.sv \
          env/tx_agent.sv env/rx_agent.sv env/status_monitor.sv \
          env/refmodel.sv env/scoreboard.sv env/cov_collector.sv env/ph_env.sv \
          seq/ph_seqs.sv seq/reset_illegal/ri_seqs.sv seq/format/ph_format_seqs.sv \
          tests/ph_tests.sv tests/reset_illegal/ri_cov_collector.sv \
          tests/reset_illegal/ri_tests.sv tests/format/ph_format_cov.sv \
          tests/format/ph_format_tests.sv \
          seq/flowctl/flowctl_item.sv seq/flowctl/flowctl_driver.sv \
          seq/flowctl/flowctl_seqs.sv \
          tests/flowctl/flowctl_mon.sv tests/flowctl/flowctl_tests.sv \
          seq/system/system_seqs.sv \
          tests/system/system_mon.sv tests/system/system_tests.sv \
          tb_top.sv
ifeq ($(SRAM),1)
  DUT_SRC := ../../packet_handler.v $(wildcard ../../macros/*_sram_model.v)
else
  DUT_SRC := ../../packet_handler.v
endif

TEST        ?= base_test
SEED        ?= 1
SEEDS       ?= 5
SEED_START  ?= 1
NUM_PACKETS ?= 300
STRESS_PACKETS ?= 80
REPORTS     ?= reports
RUN_DIR     := $(REPORTS)/runs
COV_DIR     := $(REPORTS)/cov

SIM         := $(OBJ_DIR)/Vtb_top

.PHONY: deps verilator run regress coverage-closure merge-cov check-cov xezim cov-probe clean

deps: $(UVM_CORE)/src/uvm_pkg.sv

$(UVM_CORE)/src/uvm_pkg.sv:
	@mkdir -p $(BUILD_DIR)
	git clone --depth 1 --branch $(UVM_TAG) https://github.com/accellera-official/uvm-core.git $(UVM_CORE)
	@test "$$(git -C $(UVM_CORE) rev-parse HEAD)" = "$(UVM_COMMIT)" || \
	  { echo "ERROR: uvm-core commit mismatch (expected $(UVM_COMMIT))"; exit 1; }

verilator: deps
	@mkdir -p $(RUN_DIR) $(COV_DIR)
	$(VERILATOR) $(VERILATOR_FLAGS) $(COV_FLAG) --Mdir $(OBJ_DIR) $(SRAM_FLAG) +define+UVM_NO_DPI +define+PH_COVERGROUPS $(UVM_INC) \
	  $(UVM_SRC) $(TB_SRC) $(DUT_SRC) -o Vtb_top 2>&1 | tee $(RUN_DIR)/build_$(TEST).log
	./$(SIM) +UVM_TESTNAME=$(TEST) +SEED=$(SEED) +NUM_PACKETS=$(NUM_PACKETS) \
	  +COV_FILE=$(COV_DIR)/$(TEST)_seed$(SEED).json \
	  +RI_COV_FILE=$(COV_DIR)/ri_$(TEST)_seed$(SEED).json \
	  +FMT_COV_FILE=$(COV_DIR)/fmt_$(TEST)_seed$(SEED).json \
	  +FC_COV_FILE=$(COV_DIR)/flowctl_$(TEST)_seed$(SEED).json \
	  +SYS_COV_FILE=$(COV_DIR)/sys_$(TEST)_seed$(SEED).json \
	  +STRESS_PACKETS=$(STRESS_PACKETS) 2>&1 | tee $(RUN_DIR)/$(TEST)_seed$(SEED).log

run: deps
	@mkdir -p $(RUN_DIR) $(COV_DIR)
	./$(SIM) +UVM_TESTNAME=$(TEST) +SEED=$(SEED) +NUM_PACKETS=$(NUM_PACKETS) \
	  +COV_FILE=$(COV_DIR)/$(TEST)_seed$(SEED).json \
	  +RI_COV_FILE=$(COV_DIR)/ri_$(TEST)_seed$(SEED).json \
	  +FMT_COV_FILE=$(COV_DIR)/fmt_$(TEST)_seed$(SEED).json \
	  +FC_COV_FILE=$(COV_DIR)/flowctl_$(TEST)_seed$(SEED).json \
	  +SYS_COV_FILE=$(COV_DIR)/sys_$(TEST)_seed$(SEED).json \
	  +STRESS_PACKETS=$(STRESS_PACKETS) 2>&1 | tee $(RUN_DIR)/$(TEST)_seed$(SEED).log

coverage-closure: deps
	@if [ -x "$(SIM)" ]; then \
	  $(MAKE) --no-print-directory run TEST=test_stress_cross_exhaustive SEED=1 SRAM=$(SRAM) OBJ_DIR=$(OBJ_DIR) REPORTS=$(REPORTS); \
	else \
	  $(MAKE) --no-print-directory verilator TEST=test_stress_cross_exhaustive SEED=1 SRAM=$(SRAM) OBJ_DIR=$(OBJ_DIR) REPORTS=$(REPORTS); \
	fi
	@$(MAKE) --no-print-directory merge-cov REPORTS=$(REPORTS)

merge-cov:
	@python3 scripts/merge_cov.py $(REPORTS)/cov $(REPORTS)/cov/coverage_merged.json

check-cov:
	@python3 scripts/check_cov.py $(REPORTS)/cov/coverage_merged.json

regress: deps
	@SRAM=$(SRAM) OBJ_DIR=$(OBJ_DIR) STRESS_PACKETS=$(STRESS_PACKETS) SEED_START=$(SEED_START) REPORTS=$(REPORTS) bash scripts/regress.sh $(SEEDS) $(NUM_PACKETS)

xezim: deps
	@mkdir -p $(RUN_DIR)
	$(XEZIM) -s tb_top $(SRAM_FLAG) +define+UVM_NO_DPI $(UVM_INC) \
	  $(UVM_SRC) $(TB_SRC) $(DUT_SRC) \
	  +UVM_TESTNAME=$(TEST) +SEED=$(SEED) +NUM_PACKETS=$(NUM_PACKETS) 2>&1 \
	  | tee $(RUN_DIR)/xezim_$(TEST)_seed$(SEED).log || \
	  { echo "xezim run failed — see log (xezim support is best-effort)"; exit 1; }

cov-probe:
	@mkdir -p $(REPORTS)
	@echo "=== covergroup probe on $$( $(VERILATOR) --version ) ===" | tee $(REPORTS)/cov_probe.txt
	@if $(VERILATOR) --lint-only --timing scripts/cov_probe.sv >> $(REPORTS)/cov_probe.txt 2>&1; then \
	  echo "RESULT: covergroups SUPPORTED by this Verilator" | tee -a $(REPORTS)/cov_probe.txt; \
	else \
	  echo "RESULT: covergroups NOT SUPPORTED by this Verilator -> using coverage subscriber (coverage.json)" | tee -a $(REPORTS)/cov_probe.txt; \
	fi

clean:
	rm -rf obj_dir obj_dir_sram $(REPORTS) $(BUILD_DIR)
