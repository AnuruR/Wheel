create_project -in_memory -part xc7a100tcsg324-1
read_verilog [glob ./rtl/*.v]
read_xdc ./constraints/wheel.xdc
read_mem ./firmware/firmware.hex
synth_design -top top_wheel -part xc7a100tcsg324-1
opt_design
place_design
route_design
report_timing_summary -file ./build/timing.rpt
report_utilization    -file ./build/utilization.rpt
report_drc            -file ./build/drc.rpt
report_methodology    -file ./build/methodology.rpt
write_bitstream -force ./build/top_wheel.bit