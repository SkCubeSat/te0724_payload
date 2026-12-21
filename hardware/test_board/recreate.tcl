# Run in a fresh Vivado batch process from the staged root.
set hwdir [file dirname [file normalize [info script]]]
set reporoot [file dirname [file dirname $hwdir]]
set workdir [file join $reporoot vivado-work]
if {[file exists $workdir]} {error "Use a clean checkout or move vivado-work first"}
if {![string match 2024.2* [version -short]]} {error "Use Vivado 2024.2.2"}
set_param board.repoPaths [list [file join $hwdir board_files]]
create_project test_board $workdir -part xc7z010clg400-1
set_property board_part trenz.biz:te0724_10_1i:part0:1.0 [current_project]
set_property target_language VHDL [current_project]
set_property XPM_LIBRARIES {XPM_CDC XPM_MEMORY} [current_project]
set_property ip_repo_paths [list [file join $hwdir ip_lib]] [current_project]
update_ip_catalog
foreach rel {
    mask_patch/runs/frame/parameters.vhd
    bias_lab/if_update.vhd
    mask_patch/runs/frame/conv2_parameters.vhd
    mask_patch/runs/frame/head_parameters.vhd
    full_snn_bram/snn_ram.vhd
    full_snn_bram/frame_engine.vhd
    full_board/full_bridge.vhd
} {
    set path [file join $reporoot te0724_snn_bringup $rel]
    if {![file isfile $path]} {error "Missing $path"}
    add_files -norecurse -fileset sources_1 $path
    if {[string match full_snn_bram/* $rel]} {
        set_property file_type {VHDL 2008} [get_files $path]
    }
}
update_compile_order -fileset sources_1
source [file join $hwdir zsys_bd.tcl]
foreach cell {full_bridge_0 snn_gpio processing_system7_0 axi_reg32_0 labtools_fmeter_0} {
    if {[llength [get_bd_cells -quiet $cell]] != 1} {error "Missing $cell"}
}
validate_bd_design
save_bd_design
set bdf [get_files -quiet */zsys.bd]
if {[llength $bdf]!=1} {error "Expected a single generated zsys.bd"}
generate_target all $bdf
set wrappers [make_wrapper -files $bdf -top]
add_files -norecurse $wrappers
set_property top zsys_wrapper [get_filesets sources_1]
foreach x {_i_bitgen_common.xdc vivado_target.xdc _i_io.xdc} {
    set path [file join $hwdir constraints $x]
    add_files -fileset constrs_1 -norecurse $path
    if {$x ne "vivado_target.xdc"} {set_property USED_IN_SYNTHESIS false [get_files $path]}
}
update_compile_order -fileset sources_1
report_ip_status -file [file join $workdir ip_status.rpt]
puts "PROJECT CREATED. Inspect IP status and run implementation separately."
