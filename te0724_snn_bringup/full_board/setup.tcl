# Source inside the development copy of the working 4x4 project.
set kit [file dirname [file normalize [info script]]]
set root [file dirname $kit]
set bd [get_files -quiet */zsys.bd]
if {[llength $bd]!=1} {error "Expected one zsys.bd"}
open_bd_design $bd
current_bd_instance /
if {[llength [get_bd_cells -quiet snn_gpio]]!=1} {error "Open the working PS replay project with snn_gpio"}
set libs [get_property XPM_LIBRARIES [current_project]]
if {[lsearch -exact $libs XPM_MEMORY]<0} {
    lappend libs XPM_MEMORY
    set_property XPM_LIBRARIES $libs [current_project]
}
foreach rel {mask_patch/runs/frame/parameters.vhd mask_patch/runs/frame/conv2_parameters.vhd mask_patch/runs/frame/head_parameters.vhd patch_lab/if_update.vhd full_snn_bram/snn_ram.vhd full_snn_bram/frame_engine.vhd full_board/full_bridge.vhd} {
    set path [file normalize [file join $root $rel]]
    if {![file isfile $path]} {error "Missing $path"}
    set matches {}
    foreach f [get_files -quiet -of_objects [get_filesets sources_1]] {
        if {[file tail $f] eq [file tail $path] && [get_property IS_ENABLED $f] && [get_property USED_IN_SYNTHESIS $f]} {
            lappend matches $f
        }
    }
    if {[llength $matches]>1} {error "Multiple active sources: $matches"}
    if {[llength $matches]==0} {
        add_files -norecurse -fileset sources_1 $path
        set active [get_files $path]
    } else {
        set active [lindex $matches 0]
        if {[file normalize $active] ne $path} {
            set a [open $active rb]
            set b [open $path rb]
            set equal [string equal [read $a] [read $b]]
            close $a
            close $b
            if {!$equal} {error "Different source already active: $active versus $path"}
        }
    }
    if {[file tail $path] in {frame_engine.vhd snn_ram.vhd}} {
        set_property FILE_TYPE {VHDL 2008} $active
    }
}
update_compile_order -fileset sources_1
if {![llength [get_bd_cells -quiet full_bridge_0]]} {
    create_bd_cell -type module -reference full_bridge full_bridge_0
}
save_bd_design
puts "Added full_bridge_0. Replace the old bridge instance in the development copy and connect its four pins."
