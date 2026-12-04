# NEXUS — bare-metal RISC-V SoC for the Nexys A7-100T

PicoRV32 (RV32I) at 100 MHz with boot ROM, RAM, GPIO, timer and a full-duplex
UART, running a small interactive serial shell written in C.

## Memory map

| Address                     | Block                                   |
|-----------------------------|-----------------------------------------|
| `0x0000_0000 – 0x0000_3FFF` | Boot ROM (16 KB, from `firmware.hex`)   |
| `0x0001_0000 – 0x0001_FFFF` | RAM (64 KB)                             |
| `0x1000_0000`               | GPIO: `LED` +0x00, `SW` +0x04, `BTN` +0x08 |
| `0x1000_1000`               | Timer: `COUNT`, `COMPARE`, `CTRL`, `STATUS` |
| `0x1000_2000`               | UART: `TXDATA` +0x00, `STATUS` +0x04, `RX_DATA` +0x08 |

Register details are in the header comment of each file in `rtl/` and in
`firmware/nexus.h`.

## Layout

```
rtl/          Verilog-2001 RTL (top_nexus.v = board top, nexus_soc.v = SoC)
tb/           self-checking Icarus testbenches (+ shared .vh helpers)
sim/          hex images used by unit/integration testbenches
firmware/     start.S, linker.ld, nexus.h, main.c (shell), Makefile
constraints/  nexus.xdc (pins used) + Digilent master XDC for reference
scripts/      build.tcl (Vivado non-project flow -> build/top_nexus.bit)
```

## Requirements

- Icarus Verilog (`iverilog`, `vvp`)
- RISC-V GCC: `riscv64-elf-gcc` (falls back automatically to the copy bundled
  with Vivado under `/opt/Xilinx/*/gnu/riscv/`), or `make fw CROSS=<prefix>`
- Vivado (tested with 2026.1) for the bitstream

## Usage

```sh
make fw                      # build firmware/firmware.hex
make sim TB=tb_uart_rx       # run one testbench (fails unless it prints PASS)
make test                    # run every testbench (tb_top_nexus takes ~2 min)

make fw && vivado -mode batch -source scripts/build.tcl   # -> build/top_nexus.bit
```

Every RTL module must have a passing self-checking testbench before it is
integrated (see `CLAUDE.md`).

## On the board

Program `build/top_nexus.bit`, then open a terminal on the board's USB-UART
(usually `/dev/ttyUSB1`) at 115200 8N1, e.g. `picocom -b 115200 /dev/ttyUSB1`,
and press CPU_RESET:

```
NEXUS OS Booting...
Type 'help' for a list of commands.
nexus> led A5A5
LED = 0xA5A5
```

Shell commands: `help`, `sw` (switch state in hex), `led <hex>`.
