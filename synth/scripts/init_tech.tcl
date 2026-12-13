# Copyright 2026 ETH Zurich and University of Bologna.
# Licensed under the Apache License, Version 2.0, see LICENSE for details.
# SPDX-License-Identifier: Apache-2.0
#
# IHP SG13G2 (130nm) technology initialization for the RedMulE Yosys flow.
# Inspired by the croc flow (Philippe Sauter, phsauter@iis.ee.ethz.ch).

# All paths relative to synth/

# Locate the IHP Open PDK root, i.e. the directory that contains ihp-sg13g2/.
# Resolution order:
#   1. $::env(IHP_PDK_DIR)          (explicit override)
#   2. ../ihp13/pdk                 (repo-local checkout / git submodule)
#   3. /foss/pdks                   (iic-osic-tools container)
set pdk_root ""
set pdk_env_override ""
if {[info exists ::env(IHP_PDK_DIR)]} {
    set pdk_env_override $::env(IHP_PDK_DIR)
}
foreach candidate [list $pdk_env_override "../ihp13/pdk" "/foss/pdks"] {
    if {$candidate ne "" && [file isdirectory "$candidate/ihp-sg13g2"]} {
        set pdk_root $candidate
        break
    }
}

if {$pdk_root eq ""} {
    error "init_tech: cannot locate the IHP Open PDK (looked for IHP_PDK_DIR, ../ihp13/pdk, /foss/pdks)"
}

puts "0. Executing init_tech: load technology from '$pdk_root'"

set pdk_dir    ${pdk_root}/ihp-sg13g2
set pdk_cells_lib ${pdk_dir}/libs.ref/sg13g2_stdcell/lib
set pdk_sram_lib  ${pdk_dir}/libs.ref/sg13g2_sram/lib
set pdk_io_lib    ${pdk_dir}/libs.ref/sg13g2_io/lib

# Standard cells only: RedMulE is a pure-logic accelerator (buffers are
# register/latch based), so no SRAM macros need to be mapped.
# Newer iic-osic-tools images ship the liberty files gzip-compressed.
set stdcell_typ ""
foreach suffix {"" ".gz"} {
    set cand "$pdk_cells_lib/sg13g2_stdcell_typ_1p20V_25C.lib$suffix"
    if {[file exists $cand]} {
        set stdcell_typ $cand
        break
    }
}
if {$stdcell_typ eq ""} {
    error "init_tech: cannot find sg13g2_stdcell_typ_1p20V_25C.lib[.gz] in $pdk_cells_lib"
}
set tech_cells [list $stdcell_typ]

# for hilomap
set tech_cell_tiehi {sg13g2_tiehi L_HI}
set tech_cell_tielo {sg13g2_tielo L_LO}

# pre-formated for easier use in yosys commands
# all liberty files
set lib_list [split $tech_cells]
set liberty_args_list [lmap lib $lib_list {concat "-liberty" $lib}]
set liberty_args [concat {*}$liberty_args_list]
# only the standard cells
set tech_cells_args_list [lmap lib $tech_cells {concat "-liberty" $lib}]
set tech_cells_args [concat {*}$tech_cells_args_list]

# read library files
foreach file $lib_list {
	yosys read_liberty -lib "$file"
}