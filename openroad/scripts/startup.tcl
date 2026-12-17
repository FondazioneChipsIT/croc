# Copyright 2024 ETH Zurich and University of Bologna.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Authors:
# - Tim Fischer <fischeti@iis.ee.ethz.ch>

###############################################################################
# Setup
###############################################################################
set proj_name  [expr {[info exists ::env(PROJ_NAME)]  ? $::env(PROJ_NAME)  : "croc"}]
set top_design [expr {[info exists ::env(TOP_DESIGN)] ? $::env(TOP_DESIGN) : "croc_chip"}]
# CPU cores OpenROAD may use (NUM_THREADS, set in env.sh). Timing analysis and
# repair (OpenSTA) run N worker threads next to the busy main thread, so they
# get one thread less to stay within NUM_THREADS cores; detailed routing, whose
# main thread waits for its workers, uses all of them (see 04_routing.tcl).
set num_threads [expr {[info exists ::env(NUM_THREADS)] ? $::env(NUM_THREADS) : 2}]
set sta_threads [expr {max(1, $num_threads - 1)}]
set_thread_count $sta_threads

set netlist "../yosys/out/${proj_name}_yosys.v"
set report_dir reports
set save_dir   save
set out_dir    out

file mkdir $report_dir
file mkdir $save_dir
file mkdir $out_dir

utl::report "Setting up project $proj_name"
utl::report " - Netlist: $netlist"
utl::report " - Project: $proj_name"
utl::report " - Top design: $top_design"
utl::report " - Report directory: $report_dir"
utl::report " - Save directory: $save_dir"
utl::report " - Output directory: $out_dir"
# Helper scripts
source scripts/reports.tcl
source scripts/checkpoint.tcl
source scripts/floorplan_util.tcl

source scripts/init_tech.tcl
