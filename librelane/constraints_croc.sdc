#############################
## Driving Cells and Loads ##
#############################

set_driving_cell [all_inputs] -lib_cell sg13g2_IOPadOut16mA -pin pad


##################
## Input Clocks ##
##################
puts "Clocks..."

set TCK_SYS $::env(CLOCK_PERIOD)
create_clock -name clk_sys -period $TCK_SYS [get_ports clk_i]

set TCK_JTG 25.0
create_clock -name clk_jtg -period $TCK_JTG [get_ports jtag_tck_i]

set TCK_RTC 30518
create_clock -name clk_rtc -period $TCK_RTC [get_ports ref_clk_i]


##################################
## Clock Groups & Uncertainties ##
##################################

# clk_sys, clk_jtg and clk_rtc are asynchronous to each other. They are NOT
# declared with set_clock_groups -asynchronous: in OpenSTA that removes every
# path between the groups and takes precedence over set_max_delay, so the CDC
# constraints below would never be applied and all crossings would be untimed.
# The crossings are bounded explicitly in the CDC section instead.

# We set reasonable uncertainties in their transistion timing
# and transition (rise/fall) times for all clocks (ns)
set_clock_uncertainty $::env(CLOCK_UNCERTAINTY_CONSTRAINT) [all_clocks]
set_clock_transition $::env(CLOCK_TRANSITION_CONSTRAINT) [all_clocks]


####################
## Cdcs and Syncs ##
####################
puts "CDC/Sync..."

# Clock Domain Crossings: paths going from an FF with one clock to an FF with another.
#  - clk_jtg <-> clk_sys: only inside the debug module's DMI CDC
#    (i_dmi_jtag/i_dmi_cdc): two cdc_2phase_clearable (request and response),
#    each with a cdc_reset_ctrlr (4-phase handshakes). The payload and the
#    clear/isolate signals that leave the CDC (e.g. into dm_top through
#    dmi_req_valid) are bundled data: they are only used after the matching
#    handshake edge has passed a 2-flop synchronizer, so they are stable for
#    several destination cycles.
#  - clk_rtc -> clk_sys: ref_clk_i sampled by the 2-flop synchronizer in the CLINT.
# Instead of single-cycle setup checks, every crossing must settle within one
# period of the faster clock of the pair (any change propagates within one
# cycle of either clock), and hold is not checked across domains.
# -ignore_clock_latency is not used: it crashes timing-driven global placement
# in the OpenROAD shipped with LibreLane 3.0.x; including the clock latencies
# makes the bound slightly conservative.
foreach {clk_a clk_b} {clk_jtg clk_sys  clk_sys clk_rtc  clk_jtg clk_rtc} {
    set cdc_max_delay [expr min([get_property [get_clocks $clk_a] period], [get_property [get_clocks $clk_b] period])]
    set_max_delay $cdc_max_delay -from [get_clocks $clk_a] -to [get_clocks $clk_b]
    set_max_delay $cdc_max_delay -from [get_clocks $clk_b] -to [get_clocks $clk_a]
    set_false_path -hold -from [get_clocks $clk_a] -to [get_clocks $clk_b]
    set_false_path -hold -from [get_clocks $clk_b] -to [get_clocks $clk_a]
}

# Optional margin: keep the synchronizer first stages of the DMI CDC close to
# their source flops, so the handshake latency is short and predictable. Not
# needed for correctness (covered by the bound above) and it does not change
# the metastability resolution time (reg_q[0] -> reg_q[1] is a normal
# single-clock path). The flops are found through their output net name, which
# survives synthesis (cell names do not). The GPIO synchronizers are excluded
# on purpose: their inputs come from pads and are timed by the GPIO input delays.
set cdc_sync_d_pins [list]
foreach net [get_nets -hierarchical {*i_dmi_cdc*/i_sync/reg_q\[0\]}] {
    foreach q_pin [get_pins -of_objects $net -filter "direction == output"] {
        foreach pin [get_pins -of_objects [get_cells -of_objects $q_pin] -filter "direction == input"] {
            if { [get_property $pin lib_pin_name] eq "D" } { lappend cdc_sync_d_pins $pin }
        }
    }
}
puts "CDC: [llength $cdc_sync_d_pins] DMI synchronizer first-stage flops found"
if { [llength $cdc_sync_d_pins] > 0 } {
    set_max_delay 3.0 -to $cdc_sync_d_pins
}


#############
## SoC Ins ##
#############
puts "Input/Outputs..."

# Reset should propagate to system domain within a clock cycle.
set_input_delay -max [ expr $TCK_JTG * 0.10 ] [get_ports {rst_ni testmode_i}]  
set_false_path -hold   -from [get_ports {rst_ni testmode_i}]
set_max_delay $TCK_SYS -from [get_ports {rst_ni testmode_i}]


##########
## JTAG ##
##########
puts "JTAG..."

set_input_delay  -min -add_delay -clock clk_jtg [ expr $TCK_JTG * 0.10 ] [get_ports {jtag_tdi_i jtag_tms_i}]
set_input_delay  -max -add_delay -clock clk_jtg [ expr $TCK_JTG * 0.30 ] [get_ports {jtag_tdi_i jtag_tms_i}]
set_output_delay -min -add_delay -clock clk_jtg [ expr $TCK_JTG * 0.10 ] [get_ports jtag_tdo_o]
set_output_delay -max -add_delay -clock clk_jtg [ expr $TCK_JTG * 0.20 ] [get_ports jtag_tdo_o]

# Reset should propagate to system domain within a clock cycle.
set_input_delay -max [ expr $TCK_JTG * 0.10 ] [get_ports jtag_trst_ni]  
set_false_path -hold    -from [get_ports jtag_trst_ni]
set_max_delay $TCK_JTG  -from [get_ports jtag_trst_ni]


##########
## GPIO ##
##########
puts "GPIO..."

set_input_delay  -min -add_delay -clock clk_sys [ expr $TCK_SYS * 0.10 ] [get_ports {gpio*}]
set_input_delay  -max -add_delay -clock clk_sys [ expr $TCK_SYS * 0.30 ] [get_ports {gpio*}]

set_output_delay -min -add_delay -clock clk_sys [ expr $TCK_SYS * 0.10 ] [get_ports {gpio*}]
set_output_delay -max -add_delay -clock clk_sys [ expr $TCK_SYS * 0.30 ] [get_ports {gpio*}]

# The timing of these signals are not important but we want to keep them in-cycle
set_output_delay -min -add_delay -clock clk_sys [ expr $TCK_SYS * 0.10 ] [get_ports {status_o unused*}]
set_output_delay -max -add_delay -clock clk_sys [ expr $TCK_SYS * 0.10 ] [get_ports {status_o unused*}]


##########
## UART ##
##########
puts "UART..."

set_input_delay  -min -add_delay -clock clk_sys [ expr $TCK_SYS * 0.10 ] [get_ports uart_rx_i]
set_input_delay  -max -add_delay -clock clk_sys [ expr $TCK_SYS * 0.30 ] [get_ports uart_rx_i]
set_output_delay -min -add_delay -clock clk_sys [ expr $TCK_SYS * 0.10 ] [get_ports uart_tx_o]
set_output_delay -max -add_delay -clock clk_sys [ expr $TCK_SYS * 0.30 ] [get_ports uart_tx_o]
