# Creates vivado/wheel.xpr referencing the sources in place (make project).
set root [file normalize [file join [file dirname [info script]] ..]]
set proj_dir [file join $root vivado]
set part xc7a100tcsg324-1

set hex [file join $root firmware firmware.hex]
if {![file exists $hex]} {
    error "firmware/firmware.hex not found - run `make fw` first (or use `make project`)"
}

create_project wheel $proj_dir -part $part -force
set_property target_language Verilog [current_project]
set_property simulator_language Verilog [current_project]

# design sources
add_files -norecurse -fileset sources_1 [lsort [glob [file join $root rtl *.v]]]
# boot ROM image: top_wheel's ROM_INIT is "firmware.hex", found by file name
add_files -norecurse -fileset sources_1 $hex
set_property file_type {Memory File} [get_files $hex]
set_property top top_wheel [get_filesets sources_1]

# constraints (only the WHEEL subset, not the Digilent master file)
add_files -norecurse -fileset constrs_1 [file join $root constraints wheel.xdc]

# simulation sources (Icarus via `make sim` is the reference flow)
set sim [get_filesets sim_1]
add_files -norecurse -fileset sim_1 [lsort [glob [file join $root tb tb_*.v]]]
foreach vh [glob [file join $root tb *.vh]] {
    add_files -norecurse -fileset sim_1 $vh
    set_property file_type {Verilog Header} [get_files $vh]
}
set_property include_dirs [file join $root tb] $sim
set_property top tb_gpio $sim
set_property top_lib xil_defaultlib $sim
# The testbenches finish with $finish; don't stop after the default 1000 ns.
set_property -name {xsim.simulate.runtime} -value {-all} -objects $sim

update_compile_order -fileset sources_1
update_compile_order -fileset sim_1

puts "=== Created [file join $proj_dir wheel.xpr] ==="
close_project
