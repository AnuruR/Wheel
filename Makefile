# WHEEL SoC - top-level Makefile
#
#   make sim TB=tb_gpio        build + run one testbench (fails unless it prints PASS)
#   make test                  run every testbench in tb/
#   make fw                    build firmware/firmware.hex
#   make bit                   firmware + Vivado synth/impl -> build/top_wheel.bit
#   make project               firmware + Vivado GUI project -> vivado/wheel.xpr
#   make gui                   open vivado/wheel.xpr in the Vivado GUI
#   make program               load build/top_wheel.bit over JTAG (until power-off)
#   make flash                 write build/top_wheel.bit to QSPI flash (permanent)
#   make clean
#
# Vivado is found on PATH, else the newest /opt/Xilinx/*/Vivado/bin/vivado;
# override with  make bit VIVADO=/path/to/vivado
#
# Override the cross-compiler prefix for firmware if needed, e.g.
#   make fw CROSS=/opt/Xilinx/2026.1/gnu/riscv/lin/bin/riscv64-unknown-elf-

IVERILOG ?= iverilog
IVFLAGS  := -Wall -g2005 -Itb
VVP      ?= vvp

TB       ?= tb_address_decoder
RTL      := $(wildcard rtl/*.v)
TBS      := $(basename $(notdir $(wildcard tb/tb_*.v)))
BUILD    := build

VIVADO   ?= $(or $(shell command -v vivado 2>/dev/null),\
                 $(lastword $(sort $(wildcard /opt/Xilinx/*/Vivado/bin/vivado))),vivado)
VIVADO_BATCH = $(VIVADO) -mode batch -nojournal

.PHONY: sim test fw bit project gui program flash clean
.SECONDARY:

sim: $(BUILD)/$(TB).vvp
	@echo "=== Running $(TB) ==="
	@$(VVP) -n $< | tee $(BUILD)/$(TB).log
	@grep -q '^PASS' $(BUILD)/$(TB).log || { echo "*** $(TB) did not PASS ***"; exit 1; }

$(BUILD)/%.vvp: tb/%.v $(RTL) $(wildcard tb/*.vh) | $(BUILD)
	$(IVERILOG) $(IVFLAGS) -s $* -o $@ $< $(RTL)

# The firmware-level testbench runs the real compiled C program.
$(BUILD)/tb_top_wheel.vvp: firmware/firmware.hex

# Rebuild the image only when a firmware source changed (`make fw` always
# runs the firmware Makefile, which is itself incremental).
FW_SRC := $(wildcard firmware/*.c firmware/*.h firmware/*.S) firmware/linker.ld

firmware/firmware.hex: $(FW_SRC)
	$(MAKE) -C firmware $(if $(CROSS),CROSS=$(CROSS))

fw:
	$(MAKE) -C firmware $(if $(CROSS),CROSS=$(CROSS))

bit: fw | $(BUILD)
	$(VIVADO_BATCH) -log $(BUILD)/vivado_build.log -source scripts/build.tcl
	@grep -q "All user specified timing constraints are met" $(BUILD)/timing.rpt \
	  && echo "=== build/top_wheel.bit ready (timing met) ===" \
	  || { echo "*** timing NOT met - see build/timing.rpt ***"; exit 1; }

# Vivado GUI project (references rtl/, tb/, constraints/, firmware.hex in place).
# Re-running it recreates vivado/ from scratch.
project: fw
	$(VIVADO_BATCH) -nolog -source scripts/create_project.tcl
	@echo "Open it with:  make gui"

# Open the GUI project (create it first if it does not exist yet).
gui:
	@test -f vivado/wheel.xpr || $(MAKE) --no-print-directory project
	cd vivado && $(VIVADO) wheel.xpr > /dev/null 2>&1 &

program:
	$(VIVADO_BATCH) -log $(BUILD)/vivado_program.log -source scripts/program.tcl

flash:
	$(VIVADO_BATCH) -log $(BUILD)/vivado_flash.log -source scripts/flash.tcl

test:
	@set -e; for t in $(TBS); do $(MAKE) --no-print-directory sim TB=$$t; done
	@echo "=== ALL TESTBENCHES PASSED ==="

$(BUILD):
	mkdir -p $@

clean:
	rm -f $(BUILD)/*.vvp $(BUILD)/*.log $(BUILD)/*.vcd
	$(MAKE) -C firmware clean
