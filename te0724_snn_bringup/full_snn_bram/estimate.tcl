set kit [file dirname [file normalize [info script]]]
set root [file dirname $kit]
if {$argc != 2} {error "Pass the previous frame run directory and XC7Z010 part"}
lassign $argv run part
set run [file normalize $run]
if {![string match -nocase xc7z010* $part]} {error "Expected the XC7Z010 part from the I33 project"}
create_project -in_memory -part $part
set_property XPM_LIBRARIES {XPM_MEMORY} [current_project]
foreach name {parameters conv2_parameters head_parameters} {
    read_vhdl -vhdl2008 [file join $run $name.vhd]
}
read_vhdl -vhdl2008 [file join $root patch_lab if_update.vhd]
read_vhdl -vhdl2008 [file join $kit snn_ram.vhd]
read_vhdl -vhdl2008 [file join $kit frame_engine.vhd]
synth_design -top frame_engine -mode out_of_context -part $part
report_utilization -file utilization.rpt
report_utilization -hierarchical -file hierarchy.rpt
set halves [llength [get_cells -quiet -hierarchical -filter {REF_NAME == RAMB18E1}]]
set tiles [llength [get_cells -quiet -hierarchical -filter {REF_NAME == RAMB36E1}]]
set boxes [get_cells -quiet -hierarchical -filter {IS_BLACKBOX == 1}]
set used [expr {$tiles + 0.5*$halves}]
puts "Core BRAM tiles: $used / 60 ($tiles RAMB36E1, $halves RAMB18E1)"
puts "Reports in [pwd]"
if {[llength $boxes]} {error "Unresolved black boxes: $boxes"}
if {$used < 23} {error "Too little BRAM for the intended storage. Inspect hierarchy.rpt"}
if {$used > 60} {error "Core exceeds XC7Z010 BRAM capacity"}
puts "Inspect Slice LUTs, LUT as Memory, Slice Registers and Block RAM Tile in utilization.rpt."
