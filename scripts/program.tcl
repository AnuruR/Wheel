# Program the Nexys A7 FPGA over JTAG (volatile: lost on power-off).
# Run from the repository root:
#   vivado -mode batch -nojournal -nolog -source scripts/program.tcl [-tclargs <file.bit>]

set bit [expr {$argc > 0 ? [lindex $argv 0] : "./build/top_wheel.bit"}]
if {![file exists $bit]} { error "bitstream $bit not found - run `make bit` first" }

open_hw_manager
connect_hw_server -allow_non_jtag
open_hw_target

set dev [lindex [get_hw_devices xc7a100t*] 0]
if {$dev eq ""} { error "no xc7a100t found on the JTAG chain - is the board on and connected?" }
current_hw_device $dev
refresh_hw_device -update_hw_probes false $dev

set_property PROGRAM.FILE $bit $dev
program_hw_devices $dev
puts "Programmed $dev with $bit"

close_hw_target
disconnect_hw_server
close_hw_manager
