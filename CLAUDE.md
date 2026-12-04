# WHEEL FPGA Mini-Computer (Digilent Nexys A7-100T)

## Architecture Overview
- **CPU:** PicoRV32 (RV32I instruction set).
- **System Clock:** 100 MHz (`CLK100MHZ`, pin E3).
- **Reset:** Active-low board reset (`CPU_RESETN`) converted to active-high internally.
- **Memory Map:**
  - `0x0000_0000 - 0x0000_3FFF`: Boot ROM (16 KB)
  - `0x0001_0000 - 0x0001_FFFF`: BRAM RAM (64 KB)
  - `0x1000_0000 - 0x1000_00FF`: GPIO (LEDs at `0x00`, Switches at `0x04`, Buttons at `0x08`)
  - `0x1000_1000 - 0x1000_10FF`: Timer
  - `0x1000_2000 - 0x1000_20FF`: UART TX/RX
  - `0x1000_3000 - 0x1000_3FFF`: VGA text console (80x30, regs at +0xF00)
  - `0x1000_4000 - 0x1000_40FF`: PS/2 keyboard (RX only)

## Toolchain & Simulation Rules
- **Simulator:** Icarus Verilog (`iverilog -Wall -g2005`).
- **Language Standard:** Strict Verilog-2001 (`-g2005`).
- **Test-Driven Verification:** Every module in `rtl/` MUST have a self-checking testbench in `tb/` (or `sim/`). Do not proceed to the next module until `make sim TB=<name>` prints `PASS`.
- **Firmware Compilation:** Use `riscv64-elf-gcc -march=rv32i -mabi=ilp32` for bare-metal C compilation (add a `Makefile` in `firmware/` to handle this and output a `.hex` file for `$readmemh`).
