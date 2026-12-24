# Copyright 2026 ETH Zurich and University of Bologna.
# Licensed under the Apache License, Version 2.0, see LICENSE for details.
# SPDX-License-Identifier: Apache-2.0
#
# Yosys synthesis rules for RedMulE (IHP SG13G2).
# Inspired by the croc flow (Philippe Sauter, phsauter@iis.ee.ethz.ch).

# Tools
YOSYS    ?= yosys

# Directories
SYNTH_DIR 		:= $(realpath $(dir $(realpath $(lastword $(MAKEFILE_LIST)))))
SYNTH_OUT		:= $(SYNTH_DIR)/out
SYNTH_TMP		:= $(SYNTH_DIR)/tmp
SYNTH_REPORTS	:= $(SYNTH_DIR)/reports

# top level to be synthesized (flat wrapper around the memory-mapped
# HWPE-ctrl wrapper; no CPU/XIF, flattened interface ports)
TOP_DESIGN		?= redmule_synth_wrap
# an empty value (e.g. from an empty environment variable) must not shadow
# the default
ifeq ($(strip $(TOP_DESIGN)),)
TOP_DESIGN		:= redmule_synth_wrap
endif

# extra read_slang arguments, e.g. top-level parameter overrides for a
# smaller configuration: SYNTH_PARAMS="-G Height=8 -G Width=8 -G DataW=128"
SYNTH_PARAMS		?=

# file containing include dirs, defines and paths to all source files
SV_FLIST    	:= $(realpath $(SYNTH_DIR)/..)/redmule.flist

# path to the resulting netlists (debug preserves multibit signals)
NETLIST			:= $(SYNTH_OUT)/$(TOP_DESIGN)_yosys.v
NETLIST_DEBUG	:= $(SYNTH_OUT)/$(TOP_DESIGN)_debug_yosys.v


## Synthesize netlist using Yosys
yosys: $(NETLIST)

$(NETLIST) $(NETLIST_DEBUG): $(SV_FLIST)
	@# idempotent patch: hci_core_split.sv misses the 'FD' member in its
	@# hci_size_parameter_t assignment pattern, which slang rejects and
	@# poisons downstream TCDM width calculations with X.
	@f=$$(ls $(RootDir)/.bender/git/checkouts/hci-*/rtl/core/hci_core_split.sv 2>/dev/null); \
	if [ -n "$$f" ] && ! grep -q 'FD:  DEFAULT_FD' $$f; then \
	    sed -i 's/^    EHW: DEFAULT_EHW$$/    EHW: DEFAULT_EHW,/' $$f; \
	    sed -i '/^    EHW: DEFAULT_EHW,$$/a\    FD:  DEFAULT_FD' $$f; \
	    echo "patched $$f (added FD to HCI_SIZE_PARAM assignment pattern)"; \
	fi
	@mkdir -p $(SYNTH_OUT)
	@mkdir -p $(SYNTH_TMP)
	@mkdir -p $(SYNTH_REPORTS)
	cd $(SYNTH_DIR) && \
	SV_FLIST="$(SV_FLIST)" \
	TOP_DESIGN="$(TOP_DESIGN)" \
	SYNTH_PARAMS="$(SYNTH_PARAMS)" \
	TMP="$(SYNTH_TMP)" \
	OUT="$(SYNTH_OUT)" \
	REPORTS="$(SYNTH_REPORTS)" \
	$(YOSYS) -c $(SYNTH_DIR)/scripts/yosys_synthesis.tcl \
		2>&1 | tee "$(SYNTH_DIR)/$(TOP_DESIGN).log"

ys_clean:
	rm -rf $(SYNTH_OUT)
	rm -rf $(SYNTH_TMP)
	rm -rf $(SYNTH_REPORTS)
	rm -f $(SYNTH_DIR)/$(TOP_DESIGN).log

.PHONY: ys_clean yosys