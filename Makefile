# WHEEL SoC - simulation Makefile
#
#   make sim TB=tb_gpio        build + run one testbench (fails unless it prints PASS)
#   make test                  run every testbench in tb/
#   make fw                    build firmware/firmware.hex
#   make clean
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

.PHONY: sim test fw clean
.SECONDARY:

sim: $(BUILD)/$(TB).vvp
	@echo "=== Running $(TB) ==="
	@$(VVP) -n $< | tee $(BUILD)/$(TB).log
	@grep -q '^PASS' $(BUILD)/$(TB).log || { echo "*** $(TB) did not PASS ***"; exit 1; }

$(BUILD)/%.vvp: tb/%.v $(RTL) $(wildcard tb/*.vh) | $(BUILD)
	$(IVERILOG) $(IVFLAGS) -s $* -o $@ $< $(RTL)

# The firmware-level testbench runs the real compiled C program.
$(BUILD)/tb_top_wheel.vvp: firmware/firmware.hex

firmware/firmware.hex: fw

fw:
	$(MAKE) -C firmware $(if $(CROSS),CROSS=$(CROSS))

test:
	@set -e; for t in $(TBS); do $(MAKE) --no-print-directory sim TB=$$t; done
	@echo "=== ALL TESTBENCHES PASSED ==="

$(BUILD):
	mkdir -p $@

clean:
	rm -f $(BUILD)/*.vvp $(BUILD)/*.log $(BUILD)/*.vcd
	$(MAKE) -C firmware clean
