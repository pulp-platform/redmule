# Copyright 2026 ETH Zurich and University of Bologna.
# Licensed under the Apache License, Version 2.0, see LICENSE for details.
# SPDX-License-Identifier: Apache-2.0
#
# RedMulE Yosys synthesis script for IHP SG13G2 (130nm).
# Inspired by the croc flow (Philippe Sauter, phsauter@iis.ee.ethz.ch).
#
# This flow assumes it is being executed in the synth/ directory
# but just to be sure, we go there
if {[info script] ne ""} {
    cd "[file dirname [info script]]/../"
}

# Configuration variables are in yosys_common.tcl
# get environment variables
source scripts/yosys_common.tcl

# ABC logic optimization script (Lazy Man's Synthesis)
set abc_comb_script [processAbcScript scripts/abc-opt.script]

# read liberty files and prepare some variables
source scripts/init_tech.tcl

# Frontend: read_slang. With yosys >= 0.71 (iic-osic-tools >= 2026.x) the
# sv-elab/slang frontend is built into yosys; no plugin loading is needed
# (loading an out-of-tree slang.so would collide with the built-in passes).
# Older images (e.g. 2025.07.pre1) ship yosys 0.54 with an outdated slang
# that cannot elaborate hierarchical references into interface instances;
# in that case set SLANG_PLUGIN to a freshly built plugin (see
# scripts/build-slang-plugin.sh) and uncomment the plugin line below.
# yosys plugin -i $::env(SLANG_PLUGIN)

# --relax-enum-conversions / --relax-string-conversions: RedMulE passes
# plain integers into fp_format_e-typed ports and has a few string-typed
# sim-only parameters; slang's default strictness rejects them.
# --ignore-assertions: SVA inside interfaces is not synthesizable anyway.
# SYNTH_PARAMS (optional): extra read_slang arguments, e.g. top-level
# parameter overrides like "-G Height=8 -G Width=8 -G DataW=128" for a
# smaller accelerator configuration.
if {[info exists ::env(SYNTH_PARAMS)] && $::env(SYNTH_PARAMS) ne ""} {
    set synth_params [split $::env(SYNTH_PARAMS)]
} else {
    set synth_params {}
}
yosys read_slang --top $top_design -F $sv_flist \
        --keep-hierarchy \
        --allow-use-before-declare \
        --ignore-assertions \
        --relax-enum-conversions --relax-string-conversions \
        {*}$synth_params

# map dont_touch attribute commonly applied to output-nets of async regs to keep
yosys attrmap -rename dont_touch keep
# copy the keep attribute to their driving cells (retain on net for debugging)
yosys attrmvcp -copy -attr keep


# -----------------------------------------------------------------------------
# this section heavily borrows from the yosys synth command:
# synth - check
yosys hierarchy -top $top_design
yosys check
yosys proc
yosys tee -q -o "${rep_dir}/${top_design}_elaborated.rpt" stat
yosys write_verilog -norename -noexpr -attr2comment ${tmp_dir}/${top_design}_yosys_elaborated.v

# synth - coarse:
# similar to yosys synth -run coarse -noalumacc
yosys opt_expr
yosys opt -noff
yosys fsm
yosys tee -q -o "${rep_dir}/${top_design}_initial_opt.rpt" stat
yosys wreduce
yosys peepopt
yosys opt_clean
yosys opt -full
yosys booth
yosys share
yosys opt
yosys memory -nomap
yosys tee -q -o "${rep_dir}/${top_design}_memories.rpt" stat
yosys write_verilog -norename -noexpr -attr2comment ${tmp_dir}/${top_design}_yosys_memories.v
yosys memory_map
yosys opt -fast

yosys opt_dff -sat -nodffe -nosdff
yosys share
yosys opt -full
yosys clean -purge

yosys write_verilog -norename ${tmp_dir}/${top_design}_yosys_abstract.v
yosys tee -q -o "${rep_dir}/${top_design}_abstract.rpt" stat -tech cmos

yosys techmap
yosys opt -fast
yosys clean -purge


# -----------------------------------------------------------------------------
yosys tee -q -o "${rep_dir}/${top_design}_generic.rpt" stat -tech cmos
yosys tee -q -o "${rep_dir}/${top_design}_generic.json" stat -json -tech cmos

# flatten all hierarchy except marked modules
yosys flatten

yosys clean -purge


# -----------------------------------------------------------------------------
# Preserve flip-flop names as far as possible
# split internal nets
yosys splitnets -format __v
# rename DFFs from the driven signal
yosys rename -wire -suffix _reg t:*DFF*
# rename all other cells
yosys autoname t:*DFF* %n
yosys clean -purge

# print paths to important instances (hierarchy and naming is final here)
yosys select -write ${rep_dir}/${top_design}_registers.rpt t:*DFF*


# -----------------------------------------------------------------------------
# mapping to technology

# first map flip-flops
yosys dfflibmap {*}$tech_cells_args

# then perform bit-level optimization and mapping on all combinational clouds in ABC
# target period (per optimized block/module) in picoseconds
# override with TOP_PERIOD_PS in the environment (default: 100 MHz)
if {[info exists ::env(TOP_PERIOD_PS)]} {
    set period_ps $::env(TOP_PERIOD_PS)
} else {
    set period_ps 10000
}
# call ABC
yosys abc {*}$tech_cells_args -D $period_ps -script $abc_comb_script -constr src/abc.constr -showtmp

yosys clean -purge


# -----------------------------------------------------------------------------
# prep for OpenROAD
yosys write_verilog -norename -noexpr -attr2comment ${out_dir}/${top_design}_yosys_debug.v

yosys splitnets -ports -format __v
yosys setundef -zero
yosys clean -purge
# map constants to tie cells
yosys hilomap -singleton -hicell {*}$tech_cell_tiehi -locell {*}$tech_cell_tielo

# final reports
yosys tee -q -o "${rep_dir}/${top_design}_synth.rpt" check
yosys tee -q -o "${rep_dir}/${top_design}_area.rpt" stat -top $top_design {*}$liberty_args
yosys tee -q -o "${rep_dir}/${top_design}_area_logic.rpt" stat -top $top_design {*}$tech_cells_args

# final netlist
yosys write_verilog -noattr -noexpr -nohex -nodec ${out_dir}/${top_design}_yosys.v