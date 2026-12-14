# WHEEL — bare-metal RISC-V SoC for the Nexys A7-100T

PicoRV32 (RV32I) at 100 MHz with boot ROM, RAM, GPIO, timer, an 80x30 VGA
text console, a PS/2 (USB) keyboard interface and a UART: a standalone
computer with a small interactive shell written in C. Plug in a monitor and a
USB keyboard and it works on its own; the UART mirrors everything for
debugging.

## Quick start

From a fresh clone, with the board plugged in over USB and switched on, a
VGA monitor on the **VGA** port and a USB keyboard on the **USB HOST** port:

```sh
make bit                          # firmware + synthesis + implementation (~2 min)
make program                      # load it onto the FPGA over JTAG
```

The monitor shows the shell; type on the keyboard:

```
WHEEL OS Booting...
Type 'help' for a list of commands.
wheel> _
```

Optional: the same console is mirrored on the serial port
(`picocom -b 115200 /dev/ttyUSB1`), and you can type there too.

The rest of this file explains each step, how to make the design permanent
in flash, and every shell command. Section 0 is the exact setup this project
is developed on.

---

## 0. My setup

The development machine, and the commands used on it day to day. Everything
below is already installed and working there.

| Item | Version / detail |
|------|------------------|
| OS | Arch Linux |
| Board | Digilent Nexys A7-100T (`xc7a100tcsg324-1`), one USB cable to PROG/UART |
| Vivado | 2026.1 at `/opt/Xilinx/2026.1` (synthesis and bitstream only) |
| Programmer | openFPGALoader 1.2.0 (board name `nexys_a7_100`) |
| RISC-V GCC | `riscv64-elf-gcc` 16.2.0 + `riscv64-elf-binutils` 2.47 |
| Simulator | Icarus Verilog 13.0 |
| Terminal | picocom 3.1 on `/dev/ttyUSB1` |

Install (all packages are in the official Arch repos):

```sh
sudo pacman -S --needed iverilog riscv64-elf-gcc riscv64-elf-binutils openfpgaloader picocom make
```

Edit → build → run loop:

```sh
make test                                                    # simulate (optional, ~12 min)
make bit                                                     # build build/top_wheel.bit (~2 min)
openFPGALoader -b nexys_a7_100 build/top_wheel.bit           # load over JTAG (seconds)
picocom -b 115200 /dev/ttyUSB1                               # shell; press CPU_RESET; quit: Ctrl-A Ctrl-X
```

When the design is final, make it permanent:

```sh
openFPGALoader -b nexys_a7_100 -f --verify -r build/top_wheel.bit   # write flash, verify, reboot from it
```

Quick checks:

```sh
openFPGALoader -b nexys_a7_100 --detect      # is the FPGA visible? (expects idcode 0x3631093)
ls -l /dev/serial/by-id/                     # ...Digilent_USB_Device_...-if01-port0 -> ttyUSB1
```

openFPGALoader is used here instead of `make program` / `make flash`
because it skips Vivado's start-up and writes the `.bit` straight to flash
without the `.mcs` conversion step. Close the Vivado Hardware Manager first
if it is open; only one program can use the JTAG cable at a time.

---

## 1. One-time setup

### Tools

| Tool | Used for | Notes |
|------|----------|-------|
| Vivado (tested 2026.1) | bitstream, programming | `make` finds it on `PATH` or in `/opt/Xilinx/*/Vivado/bin/` |
| openFPGALoader (optional) | faster programming / flashing | an alternative to Vivado's Hardware Manager (sections 3 and 4) |
| RISC-V GCC | firmware | `riscv64-elf-gcc`; falls back to the copy bundled with Vivado |
| Icarus Verilog | simulation | `iverilog`, `vvp` |
| A serial terminal | the shell | `picocom`, `screen`, `minicom` or `tio` |

To put Vivado on your `PATH` for the current shell (optional):

```sh
source /opt/Xilinx/2026.1/Vivado/settings64.sh
```

To point `make` at a specific Vivado or GCC instead:

```sh
make bit VIVADO=/opt/Xilinx/2026.1/Vivado/bin/vivado
make fw  CROSS=/opt/Xilinx/2026.1/gnu/riscv/lin/bin/riscv64-unknown-elf-
```

### USB permissions (Linux)

JTAG cable drivers (once per machine, then unplug/replug the board):

```sh
sudo /opt/Xilinx/2026.1/data/xicom/cable_drivers/lin64/install_script/install_drivers/install_drivers
```

Serial port access. The group is `uucp` on Arch and `dialout` on Debian/Ubuntu;
log out and back in afterwards:

```sh
sudo usermod -aG uucp $USER       # Arch
sudo usermod -aG dialout $USER    # Debian / Ubuntu
```

### Board

- Connect the **PROG/UART** micro-USB port and turn the power switch on.
  That one cable carries both JTAG and the UART.
- Monitor: any VGA monitor (or an HDMI monitor through a VGA-to-HDMI
  adapter) on the **VGA** connector. The signal is 640x480 at 60 Hz.
- Keyboard: a USB keyboard in the **USB HOST** port (J5). The board's PIC24
  converts it to PS/2 for the FPGA. Plain keyboards work best; some
  keyboards with a built-in hub or extra functions are not recognised.
- For booting from flash (section 4), set jumper **JP1** to **QSPI**.
  JTAG programming works with any JP1 setting.

---

## 2. Build the bitstream

```sh
make bit
```

This builds `firmware/firmware.hex` first, then runs `scripts/build.tcl`
(synthesis, place, route and bitstream). It fails if timing is not met.

| Output | Contents |
|--------|----------|
| `build/top_wheel.bit` | the bitstream |
| `build/timing.rpt` | timing summary |
| `build/utilization.rpt` | LUTs, flip-flops, Block RAMs used |
| `build/drc.rpt`, `build/methodology.rpt` | design-rule and methodology checks |
| `build/vivado_build.log` | full Vivado log |

Equivalent manual commands:

```sh
make fw
vivado -mode batch -nojournal -log build/vivado_build.log -source scripts/build.tcl
```

When you change only `firmware/main.c`, run `make bit` again. The firmware
lives in on-chip ROM, so it is part of the bitstream.

### Opening the design in the Vivado GUI

`make bit` uses Vivado's non-project (script) mode, so the repository has no
`.xpr` file. To get one:

```sh
make project                      # builds firmware, writes vivado/wheel.xpr
make gui                          # opens it in Vivado (no PATH setup needed)
```

Or start Vivado yourself and use *File > Open Project*. A plain `vivado`
command only works after `source /opt/Xilinx/2026.1/Vivado/settings64.sh`
(see section 1); otherwise use the full path
`/opt/Xilinx/2026.1/Vivado/bin/vivado`.

The project references the files in `rtl/`, `tb/`, `constraints/` and
`firmware/firmware.hex` in place, so editing in Vivado edits the real files.
`vivado/` is generated (git-ignored); run `make project` again to recreate it.

- **Generate Bitstream** in the GUI writes `vivado/wheel.runs/impl_1/top_wheel.bit`.
- After changing `firmware/main.c`, run `make fw` first, then re-run synthesis.
- **Run Simulation** uses the Vivado simulator. Pick the testbench with
  *Simulation Sources > right-click > Set as Top* (default `tb_gpio`).
  `tb_memory`, `tb_wheel_soc` and `tb_top_wheel` load `.hex` files by paths
  relative to the repository root, so run those three with `make sim` instead.

---

## 3. Program the FPGA over JTAG (temporary)

```sh
make program
```

This loads `build/top_wheel.bit` straight into the FPGA. It takes effect
immediately and is lost at power-off. Use it while developing.

Equivalent manual command (an optional `-tclargs` picks a different `.bit`):

```sh
vivado -mode batch -nojournal -nolog -source scripts/program.tcl -tclargs build/top_wheel.bit
```

Faster alternative with openFPGALoader (no Vivado start-up):

```sh
openFPGALoader -b nexys_a7_100 build/top_wheel.bit
```

---

## 4. Flash the board (permanent)

```sh
make flash
```

This writes the design to the board's 16 MB Quad-SPI flash
(Spansion S25FL128S), so WHEEL starts by itself at every power-up. The script:

1. converts the bitstream to a flash image (`build/top_wheel.mcs` and `.prm`);
2. loads Vivado's flash-programming core over JTAG;
3. erases, programs and verifies the flash;
4. reboots the FPGA from flash.

It typically takes a minute or two. JP1 must be set to **QSPI** for the board to boot
from flash at power-up. Pressing **PROG** also reloads the FPGA from flash.

Equivalent manual command:

```sh
vivado -mode batch -nojournal -nolog -source scripts/flash.tcl -tclargs build/top_wheel.bit
```

Faster alternative with openFPGALoader. It writes the `.bit` directly, with
no `.mcs` step; `-r` reboots the FPGA from flash afterwards:

```sh
openFPGALoader -b nexys_a7_100 -f --verify -r build/top_wheel.bit
```

Either way, the bitstream must be built with the flash settings in
`constraints/wheel.xdc` (any `make bit` build has them).

---

## 5. Use the computer

### On the monitor and keyboard (standalone)

After programming, the monitor shows the boot banner and a `wheel>` prompt
with a blinking cursor. Type commands on the USB keyboard and press Enter.
Press **CPU_RESET** to reboot (the screen is cleared).

The keyboard supports letters, digits, symbols, Shift, Caps Lock, Space,
Backspace, Enter (both), Tab and the numeric keypad. Arrow keys, function
keys and Ctrl/Alt are ignored.

### Over the serial port (optional)

Everything printed on the monitor is also sent to the UART, and characters
typed in a terminal are accepted like keyboard input.

The board's USB chip shows up as two serial devices. **`/dev/ttyUSB1`** is the
UART; `ttyUSB0` is used by JTAG. If you have other USB-serial adapters plugged
in, use the stable name instead:

```sh
ls /dev/serial/by-id/          # look for ...Digilent_USB_Device_...-if01-port0
```

Settings: **115200 baud, 8 data bits, no parity, 1 stop bit, no flow control.**

| Terminal | Connect | Quit |
|----------|---------|------|
| picocom  | `picocom -b 115200 /dev/ttyUSB1` | `Ctrl-A` then `Ctrl-X` |
| screen   | `screen /dev/ttyUSB1 115200` | `Ctrl-A` then `K`, then `y` |
| minicom  | `minicom -D /dev/ttyUSB1 -b 115200` | `Ctrl-A` then `X` |
| tio      | `tio -b 115200 /dev/ttyUSB1` | `Ctrl-T` then `Q` |

After connecting, press **CPU_RESET** (the red button) to see the boot banner.
CPU_RESET restarts the CPU only. **PROG** reloads the whole FPGA.

---

## 6. Shell commands

| Command | What it does | Example |
|---------|--------------|---------|
| `help` | list the available commands | `help` |
| `sw` | read the 16 slide switches and print them in hex | `sw` → `SW = 0x00F3` |
| `btn` | show which of the five push buttons are held | `btn` → `BTN = 0x09 C R` |
| `led <hex>` | set the 16 LEDs to a hex value from `0` to `FFFF` | `led A5A5` → `LED = 0xA5A5` |
| `color <fg> <bg>` | set the text and background colours (12-bit RGB, `0` to `FFF` each) | `color 0F0 000` → green on black |
| `peek <addr>` | read a 32-bit word from any address (hex) | `peek 10000004` → `[0x10000004] = 0x00008001` |
| `poke <addr> <val>` | write a 32-bit word to any address (hex) | `poke 10000000 FF` → LEDs 0-7 on |
| `uptime` | time since the last reset, as h:mm:ss.ms | `uptime` → `Uptime: 0:02:13.457` |
| `clear` | clear the screen | `clear` |

Example session:

```
wheel> help
Commands:
  help                list commands
  sw                  show switch state (hex)
  btn                 show push-button state
  led <hex>           set LEDs, e.g. led A5A5
  color <fg> <bg>     set text colours, e.g. color 0F0 000
  peek <addr>         read a 32-bit word (hex address)
  poke <addr> <val>   write a 32-bit word
  uptime              time since reset
  clear               clear the screen
wheel> sw
SW = 0x8001
wheel> led A5A5
LED = 0xA5A5
wheel> led 0xff
LED = 0x00FF
wheel> led 0
LED = 0x0000
```

`led` argument rules:

- 1 to 4 hex digits; upper or lower case; an optional `0x` prefix
  (`led ff`, `led 0x00FF` and `led FF` are all the same).
- Bit *n* of the value lights LED *n* (LD0 is the rightmost LED).
- Values above `FFFF`, non-hex characters, or a missing value print an
  error, and the LEDs are left unchanged:

```
wheel> led 12345
error: expected a hex value 0 - FFFF
wheel> led
usage: led <hex>   (0 - FFFF)
wheel> blink
unknown command: blink  (type 'help')
```

`sw`: bit *n* is switch SW*n* (SW0 is the rightmost switch); a switch in the
up position reads as 1.

`btn`: bits 0-4 are BTNC, BTNU, BTNL, BTNR, BTND; the names of the buttons
held down are listed after the value (`BTN = 0x09 C R`).

`color <fg> <bg>`: each value is 12-bit RGB, one hex digit per channel
(`F00` red, `0F0` green, `00F` blue, `FFF` white). The colours apply to the
whole screen. Equal colours are refused, because the text would vanish.
With no arguments it prints the current colours.

```
wheel> color 0F0 000
FG = 0x0F0  BG = 0x000
wheel> color fff 0
FG = 0xFFF  BG = 0x000
```

`peek <addr>` / `poke <addr> <val>`: read or write one 32-bit word anywhere
in the memory map (see Reference below); values are hex, up to 8 digits, with
an optional `0x`. The address must be a multiple of 4, because the CPU halts
on a misaligned access. Unmapped addresses read as 0. These are debugging
tools: a `poke` into the first bytes of RAM (the shell's variables) or near
its top (the stack) can crash the shell; `0x0001_8000` is a safe scratch
address. Peeking `RX_DATA` of the UART or PS/2 consumes a byte.
CPU_RESET recovers from anything.

```
wheel> poke 10000000 A5
[0x10000000] <- 0x000000A5
wheel> peek 10000000
[0x10000000] = 0x000000A5
wheel> peek 10000002
error: address must be a multiple of 4
```

`uptime`: hours:minutes:seconds.milliseconds since power-up or CPU_RESET,
from the CPU's 100 MHz cycle counter (wraps after about 49 days).

Line editing:

| Key | Effect |
|-----|--------|
| any printable key | typed and echoed (a line holds up to 63 characters; extra ones are ignored) |
| `Backspace` (keyboard) / `Backspace`, `Delete` (terminal) | erase the last character |
| `Enter` | run the line; on the serial port `CR`, `LF` and `CR LF` all work |
| empty line | prints a new prompt |
| `Tab`, `Esc`, arrow keys | ignored |

The screen holds 30 lines of 80 characters. Long lines wrap, and when the
bottom is reached everything scrolls up by one line.

Commands are case-sensitive (`help`, not `HELP`); spaces before and after are
ignored.

---

## 7. Simulation

```sh
make test                    # every testbench (~12 min; tb_top_wheel ~10.5 min)
make sim TB=tb_uart_rx       # a single testbench; fails unless it prints PASS
make fw                      # firmware only -> firmware/firmware.hex
make clean                   # remove simulation and firmware build outputs
```

Testbenches: `tb_address_decoder`, `tb_memory`, `tb_gpio`, `tb_timer`,
`tb_uart_tx`, `tb_uart_rx`, `tb_uart_peripheral`, `tb_vga_timing`,
`tb_font_rom`, `tb_vga_text` (every pixel of four frames checked against a
model), `tb_ps2_rx`, `tb_ps2_peripheral`, `tb_wheel_soc` (hand-written hex
payload) and `tb_top_wheel` (the real firmware driven through the board pins:
PS/2 keyboard and UART in, VGA text buffer and UART out; every shell command,
line editing, Shift / Caps Lock / extended keys, scrolling and reset).
`tb_top_wheel` is slow because the terminal model runs at the true 115200
baud; the other thirteen take about a minute together.

Every RTL module must have a passing self-checking testbench before it is
integrated (see `CLAUDE.md`).

---

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| `make program` / `make flash`: `no xc7a100t found` | Board off, wrong USB port, or cable drivers missing (section 1). Unplug and replug. |
| openFPGALoader: `unable to open ftdi device` / device busy | Another program holds the JTAG cable. Close the Vivado Hardware Manager (or run `pkill hw_server`) and retry. |
| `Permission denied: /dev/ttyUSB1` | Add yourself to `uucp` / `dialout` (section 1) and log in again. |
| Monitor says "no signal" | Check the VGA cable, then press PROG. The design must be programmed (section 3 or 4). |
| Keyboard does nothing | Plug it into USB HOST (J5) *before* programming or pressing PROG; try a plain keyboard without a hub. |
| Terminal shows nothing | Press CPU_RESET. Check you're on `ttyUSB1` at 115200. |
| Garbage characters | Wrong baud rate; it must be 115200. |
| Board forgets the design at power-off | Use `make flash` and set JP1 to QSPI. |
| `make bit` reports timing not met | See `build/timing.rpt`. |

---

## Reference

### Memory map

| Address                     | Block                                   |
|-----------------------------|-----------------------------------------|
| `0x0000_0000 – 0x0000_3FFF` | Boot ROM (16 KB, from `firmware.hex`)   |
| `0x0001_0000 – 0x0001_FFFF` | RAM (64 KB)                             |
| `0x1000_0000`               | GPIO: `LED` +0x00, `SW` +0x04, `BTN` +0x08 |
| `0x1000_1000`               | Timer: `COUNT`, `COMPARE`, `CTRL`, `STATUS` |
| `0x1000_2000`               | UART: `TXDATA` +0x00, `STATUS` +0x04, `RX_DATA` +0x08 |
| `0x1000_3000 – 0x1000_3FFF` | VGA: text +0x000–0x95F (`row*80+col`), `CTRL` +0xF00, `CURSOR_X` +0xF04, `CURSOR_Y` +0xF08, `FG_COLOR` +0xF0C, `BG_COLOR` +0xF10 |
| `0x1000_4000`               | PS/2: `RX_DATA` +0x00, `STATUS` +0x04 |

Register details are in the header comment of each file in `rtl/` and in
`firmware/wheel.h`.

### Layout

```
rtl/          Verilog-2001 RTL (top_wheel.v = board top, wheel_soc.v = SoC)
tb/           self-checking Icarus testbenches (+ shared .vh helpers)
sim/          hex images used by unit/integration testbenches
firmware/     start.S, linker.ld, wheel.h, main.c (shell), Makefile
constraints/  wheel.xdc (pins + flash config) + Digilent master XDC
scripts/      build.tcl (bitstream), program.tcl (JTAG), flash.tcl (QSPI),
              gen_font_rom.py (regenerates rtl/font_rom.v from a BDF font)
```

The font is Spleen 8x16 (BSD-2-Clause, https://github.com/fcambus/spleen);
its licence is reproduced in the header of `rtl/font_rom.v`.
