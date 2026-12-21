# Source from the open development copy of the project.
set kit [file dirname [file normalize [info script]]]
set root [file dirname $kit]
proc same_bytes {a b} {
    foreach path [list $a $b] {
        set stream [open $path rb]
        lappend contents [read $stream]
        close $stream
    }
    return [string equal {*}$contents]
}
set files [list]
foreach name {parameters.vhd conv2_parameters.vhd head_parameters.vhd} {
    lappend files [file join $root mask_patch runs frame $name]
}
set core [file join $root patch_lab conv1_patch.vhd]
if {[info exists ::env(CONV1_SOURCE)]} {set core $::env(CONV1_SOURCE)}
lappend files [file join $root patch_lab if_update.vhd] $core
foreach path {two_layer_patch/conv_pair.vhd mask_patch/readout.vhd mask_patch/mask_top.vhd mask_runtime/mask_runtime_top.vhd ps_replay/ps_mask_bridge.vhd} {
    lappend files [file join $root $path]
}
foreach path $files {
    set path [file normalize $path]
    if {![file isfile $path]} {error "Missing $path"}
    set matches {}
    foreach f [get_files -quiet -of_objects [get_filesets sources_1]] {
        if {[file tail $f] eq [file tail $path] && [get_property IS_ENABLED $f] && [get_property USED_IN_SYNTHESIS $f]} {
            lappend matches $f
        }
    }
    if {[llength $matches] > 1} {error "Multiple active sources for $path: $matches"}
    if {[llength $matches] == 1} {
        if {![same_bytes [lindex $matches 0] $path]} {error "Active source differs from passing source: $matches versus $path"}
    } else {
        add_files -norecurse -fileset sources_1 $path
    }
    if {[file tail $path] eq "mask_runtime_top.vhd"} {
        set_property FILE_TYPE {VHDL 2008} [get_files -all */mask_runtime_top.vhd]
    }
}
update_compile_order -fileset sources_1
set bd [get_files -quiet */zsys.bd]
if {[llength $bd] != 1} {error "Expected one zsys.bd; found $bd"}
open_bd_design $bd
current_bd_instance /
if {![llength [get_bd_cells -quiet ps_mask_bridge_0]]} {
    create_bd_cell -type module -reference ps_mask_bridge ps_mask_bridge_0
}
if {![llength [get_bd_cells -quiet snn_gpio]]} {
    create_bd_cell -type ip -vlnv xilinx.com:ip:axi_gpio:2.0 snn_gpio
}
set_property -dict [list CONFIG.C_IS_DUAL 1 CONFIG.C_GPIO_WIDTH 32 CONFIG.C_GPIO2_WIDTH 32 CONFIG.C_ALL_OUTPUTS 1 CONFIG.C_ALL_INPUTS_2 1 CONFIG.C_DOUT_DEFAULT 0x00000000] [get_bd_cells snn_gpio]
save_bd_design
puts "Ready for wiring: snn_gpio and ps_mask_bridge_0"
