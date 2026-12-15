# WHEEL

A small RISC-V computer on the Digilent Nexys A7-100T. It has a PicoRV32 CPU
(RV32I, 100 MHz), ROM, RAM, GPIO, a timer, an 80x30 VGA text console, a PS/2
keyboard interface and a UART, and runs a simple shell written in C.

## Requirements

- Vivado (tested with 2026.1)
- RISC-V GCC (`riscv64-elf-gcc`, or the one bundled with Vivado)
- Icarus Verilog for simulation
- A VGA monitor and a USB keyboard

## Build and run

```sh
make bit        # firmware + bitstream -> build/top_wheel.bit
make program    # load over JTAG, lost at power-off
make flash      # write to QSPI flash (set jumper JP1 to QSPI)
```

`make` finds Vivado on `PATH` or under `/opt/Xilinx`. To use the Vivado GUI,
run `make project` and then `make gui`.

To skip Vivado's start-up when loading, use
[openFPGALoader](https://github.com/trabucayre/openFPGALoader) instead of
`make program` and `make flash`:

```sh
openFPGALoader -b nexys_a7_100 --detect                              # is the FPGA visible?
openFPGALoader -b nexys_a7_100 build/top_wheel.bit                   # load over JTAG
openFPGALoader -b nexys_a7_100 -f --verify -r build/top_wheel.bit    # write flash, verify, reboot
```

Close the Vivado Hardware Manager first, since only one program can use the
JTAG cable at a time.

Plug the keyboard into the USB HOST port. The same console is also available
over the USB serial port:

```sh
picocom -b 115200 /dev/ttyUSB1
```

Press CPU_RESET to restart.

## Shell commands

| Command | Description |
|---------|-------------|
| `help` | list commands |
| `sw` | show the switches |
| `btn` | show which buttons are held |
| `led <hex>` | set the LEDs, e.g. `led A5A5` |
| `color <fg> <bg>` | set text colours (12-bit RGB), e.g. `color 0F0 000` |
| `peek <addr>` | read a word |
| `poke <addr> <val>` | write a word |
| `uptime` | time since reset |
| `clear` | clear the screen |

Numbers are hex. `peek` and `poke` addresses must be multiples of 4.

## Simulation

```sh
make sim TB=tb_uart_rx    # one testbench
make test                 # all of them (about 12 minutes)
```

`tb_top_wheel` boots the real firmware and accounts for most of that time.

## Memory map

| Address | Block | Registers |
|---------|-------|-----------|
| `0x00000000` | Boot ROM, 16 KB | |
| `0x00010000` | RAM, 64 KB | |
| `0x10000000` | GPIO | LED `00`, SW `04`, BTN `08` |
| `0x10001000` | Timer | COUNT `00`, COMPARE `04`, CTRL `08`, STATUS `0C` |
| `0x10002000` | UART | TXDATA `00`, STATUS `04`, RXDATA `08` |
| `0x10003000` | VGA | text `000`, CTRL `F00`, cursor `F04`/`F08`, FG `F0C`, BG `F10` |
| `0x10004000` | PS/2 | RXDATA `00`, STATUS `04` |

## Layout

```
rtl/          Verilog sources (top_wheel.v is the board top level)
tb/           testbenches
sim/          hex images used by the testbenches
firmware/     startup code, linker script and shell
constraints/  pin constraints
scripts/      Vivado Tcl scripts and font ROM generator
```

## Credits

- CPU: [PicoRV32](https://github.com/YosysHQ/picorv32)
- Font: [Spleen](https://github.com/fcambus/spleen) 8x16 (BSD-2-Clause)
