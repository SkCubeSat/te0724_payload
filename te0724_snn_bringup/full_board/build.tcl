# Source after completing the wiring, with zsys open.
set kit [file dirname [file normalize [info script]]]
set bd [get_files */zsys.bd]
open_bd_design $bd
current_bd_instance /
foreach {pin peer} {control gpio_io_o readback gpio2_io_i clk s_axi_aclk resetn s_axi_aresetn} {
    set wire [get_bd_nets -quiet -of_objects [get_bd_pins full_bridge_0/$pin]]
    set target [get_bd_nets -quiet -of_objects [get_bd_pins snn_gpio/$peer]]
    if {$wire eq "" || $target ne $wire} {error "Check full_bridge_0/$pin and snn_gpio/$peer"}
}
validate_bd_design
save_bd_design
set space [get_bd_addr_spaces processing_system7_0/Data]
set mappings [get_bd_addr_segs -of_objects $space -filter {NAME =~ *snn_gpio*}]
if {[llength $mappings] != 1} {error "Assign snn_gpio in the PS Data address space in Address Editor, then rerun."}
set base [format 0x%08X [expr {wide([get_property OFFSET $mappings])}]]
generate_target all $bd
# These runs are in the development copy. Rebuild even when a previous .bit exists.
reset_run synth_1
launch_runs impl_1 -to_step write_bitstream -jobs 2
wait_on_run impl_1
set run [get_runs impl_1]
if {![string match "*write_bitstream Complete*" [get_property STATUS $run]]} {
    error "Implementation did not finish: [get_property STATUS $run]"
}
set top [get_property TOP [get_filesets sources_1]]
set bit [file join [get_property DIRECTORY $run] ${top}.bit]
if {![file isfile $bit]} {error "Missing $bit"}
set f [open [file join $kit base.txt] w]
puts $f $base
close $f
puts "Program xc7z010_1 with: $bit"
puts "PS snn_gpio base: $base"

open_run impl_1
report_utilization -file [file join $kit utilization.rpt]
report_timing_summary -file [file join $kit timing.rpt]
puts "Review timing.rpt and utilization.rpt in $kit before programming."
