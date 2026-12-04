# Write the design to the Nexys A7 Quad-SPI flash (non-volatile: the board
# boots WHEEL on power-up when jumper JP1 is set to QSPI).
# Run from the repository root:
#   vivado -mode batch -nojournal -nolog -source scripts/flash.tcl [-tclargs <file.bit>]
#
# Steps: .bit -> .mcs (write_cfgmem), load Vivado's SPI-programmer bitstream
# over JTAG, erase/program/verify the flash, then reboot the FPGA from flash.

set bit [expr {$argc > 0 ? [lindex $argv 0] : "./build/top_wheel.bit"}]
set mcs [file rootname $bit].mcs
set prm [file rootname $bit].prm
set flash_part s25fl128sxxxxxx0-spi-x1_x2_x4     ;# Spansion S25FL128S, 16 MB

if {![file exists $bit]} { error "bitstream $bit not found - run `make bit` first" }

# 1. configuration-memory image
write_cfgmem -force -format mcs -size 16 -interface SPIx4 \
    -loadbit "up 0x0 $bit" -file $mcs

# 2. connect to the board
open_hw_manager
connect_hw_server -allow_non_jtag
open_hw_target
set dev [lindex [get_hw_devices xc7a100t*] 0]
if {$dev eq ""} { error "no xc7a100t found on the JTAG chain - is the board on and connected?" }
current_hw_device $dev
refresh_hw_device -update_hw_probes false $dev

# 3. describe the flash and what to do with it
create_hw_cfgmem -hw_device $dev [lindex [get_cfgmem_parts $flash_part] 0]
set mem [get_property PROGRAM.HW_CFGMEM $dev]
set_property PROGRAM.ADDRESS_RANGE        {use_file} $mem
set_property PROGRAM.FILES                [list $mcs] $mem
set_property PROGRAM.PRM_FILE             $prm $mem
set_property PROGRAM.UNUSED_PIN_TERMINATION {pull-none} $mem
set_property PROGRAM.BLANK_CHECK 0 $mem
set_property PROGRAM.ERASE       1 $mem
set_property PROGRAM.CFG_PROGRAM 1 $mem
set_property PROGRAM.VERIFY      1 $mem
set_property PROGRAM.CHECKSUM    0 $mem

# 4. load the indirect SPI programming core into the FPGA, then program flash
create_hw_bitstream -hw_device $dev [get_property PROGRAM.HW_CFGMEM_BITFILE $dev]
program_hw_devices $dev
refresh_hw_device $dev
program_hw_cfgmem -hw_cfgmem $mem
puts "Flash programmed and verified from $mcs"

# 5. reconfigure the FPGA from flash so WHEEL starts now
boot_hw_device $dev

close_hw_target
disconnect_hw_server
close_hw_manager
