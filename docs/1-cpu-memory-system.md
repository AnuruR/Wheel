# Person 1: CPU, memory and system glue

**Your story in one sentence:** *"I built the computer's skeleton: the RISC-V
CPU, its ROM and RAM, and the address decoder that connects the CPU to every
other part of the system."*

You are the person who explains **how everything is connected**. The other
three people each own a peripheral that plugs into your bus.

## Team split

| # | Area | Doc |
|---|------|-----|
| **1** | **CPU, ROM, RAM, address decoder, top level, firmware build** | **this file** |
| 2 | VGA text display (monitor output) | [2-vga-display.md](2-vga-display.md) |
| 3 | UART serial port (PC terminal) | [3-uart-serial.md](3-uart-serial.md) |
| 4 | PS/2 keyboard, GPIO (LEDs/switches/buttons), timer | [4-keyboard-gpio-timer.md](4-keyboard-gpio-timer.md) |

## Remember these 5 things

1. **CPU = PicoRV32**, a small open-source RISC-V core (RV32I = 32-bit, integers only, no multiply/divide). Runs at **100 MHz**.
2. **Memory map:** ROM at `0x0000_0000` (16 KB), RAM at `0x0001_0000` (64 KB), peripherals at `0x1000_x000`.
3. **Bus handshake:** the CPU raises `valid` and holds it, and the selected slave answers with `ready` for one clock, one clock later.
4. **Address decoder:** compares the top bits of the address, and exactly one `sel_*` line goes high. A bad address goes to a "dummy" slave that returns 0, so the CPU never hangs.
5. **Firmware:** C → `riscv64-elf-gcc` → `firmware.hex` → loaded into the boot ROM with `$readmemh`. It is baked into the bitstream.

---

## Your files

| File | What it is | Lines |
|------|-----------|------:|
| [rtl/top_wheel.v](../rtl/top_wheel.v) | Board top level: pin names, reset synchroniser | 65 |
| [rtl/wheel_soc.v](../rtl/wheel_soc.v) | The SoC: wires CPU + decoder + all 7 slaves together | 135 |
| [rtl/address_decoder.v](../rtl/address_decoder.v) | Address → one-hot select lines | 39 |
| [rtl/boot_rom.v](../rtl/boot_rom.v) | 16 KB ROM holding the program | 44 |
| [rtl/bram_ram.v](../rtl/bram_ram.v) | 64 KB RAM with byte write enables | 43 |
| [rtl/picorv32.v](../rtl/picorv32.v) | The CPU (third-party, by Claire Wolf / YosysHQ, not written by us) | 3049 |

| Testbench | What it proves |
|-----------|----------------|
| [tb/tb_address_decoder.v](../tb/tb_address_decoder.v) | Every region boundary and gap selects the right slave (or `none`) |
| [tb/tb_memory.v](../tb/tb_memory.v) | ROM loads from hex and ignores writes; RAM word/half/byte writes; `ready` timing |
| [tb/tb_wheel_soc.v](../tb/tb_wheel_soc.v) | The real CPU runs a tiny test program: RAM, LEDs, VGA, PS/2, unmapped address, no trap |
| [tb/tb_top_wheel.v](../tb/tb_top_wheel.v) | **The whole board** running the real C shell, driven only through the FPGA pins (slow, takes minutes) |
| [tb/bus_master.vh](../tb/bus_master.vh) | Shared helper: pretends to be the CPU bus (`wr()`, `rd()`, `rd_check()`). The other three people use it too. |

You also own the firmware build: [firmware/start.S](../firmware/start.S), [firmware/linker.ld](../firmware/linker.ld), [firmware/Makefile](../firmware/Makefile), [firmware/wheel.h](../firmware/wheel.h).

---

## Block diagram (draw this on the board)

```
                         Nexys A7 board pins
   CLK100MHZ  CPU_RESETN                                   (top_wheel.v)
       │          │
       │     [reset sync]
       ▼          ▼
  ┌───────────────────────────────────────────────────────────────┐
  │ wheel_soc.v                                                   │
  │                                                               │
  │   ┌──────────┐ mem_addr  ┌─────────────────┐                  │
  │   │ PicoRV32 │──────────►│ address_decoder │── sel_rom ──┐    │
  │   │  (CPU)   │           └─────────────────┘── sel_ram   │    │
  │   │          │ mem_valid, mem_wdata, mem_wstrb ── sel_... │    │
  │   │          │─────────────────────────────────────────┐ │    │
  │   │          │◄── mem_ready (OR of all readys) ───┐    │ │    │
  │   │          │◄── mem_rdata (mux by sel) ─────┐   │    ▼ ▼    │
  │   └──────────┘                                │   │  slaves:  │
  │        boot_rom  bram_ram  gpio  timer  uart  vga  ps2  none  │
  └───────────────────────────────────────────────────────────────┘
                    LEDs/SW/BTN    PC   monitor  keyboard
```

---

## How it works

### 1. The bus (the most important idea in the project)

PicoRV32 has a simple "native" memory interface. Every slave in the system uses
the same handshake, so learn it once:

```
clk        _/‾\_/‾\_/‾\_/‾\_
mem_valid  ___/‾‾‾‾‾‾‾\_____    CPU raises valid with addr / wdata / wstrb
ready      _______/‾‾‾\_____    slave answers ONE cycle later, for ONE cycle
rdata      -------< D >-----    read data is valid while ready is high
```

| Signal | Meaning |
|--------|---------|
| `mem_valid` | CPU wants an access. Stays high until `ready`. |
| `mem_addr` | Byte address. |
| `mem_wstrb[3:0]` | One bit per byte lane. `0000` = **read**; `1111` = word write; `0011` = half-word; `0001` = byte. |
| `mem_wdata` | Data to write. |
| `mem_ready` | Slave says "done". |
| `mem_rdata` | Data being read. |

Every slave contains this one line:

```verilog
ready <= valid && !ready;
```

The `!ready` part stops the slave acknowledging twice: on the cycle when
`ready` is high, the CPU is just dropping `valid`, so we must not answer again.

In `wheel_soc.v` each slave gets `valid = mem_valid & sel_x`, so only the
selected one responds. Then:
- `mem_ready` = OR of every slave's `ready` (only one can be high).
- `mem_rdata` = a mux picking the selected slave's `rdata`.

### 2. Address decoder ([address_decoder.v](../rtl/address_decoder.v))

Purely combinational. It checks the **upper bits** of the address; the lower
bits that are not checked are the offset *inside* that region.

| Region | Address | Check | Size |
|--------|---------|-------|------|
| ROM | `0x0000_0000` | `addr[31:14] == 0` | 2^14 = 16 KB |
| RAM | `0x0001_0000` | `addr[31:16] == 0x0001` | 2^16 = 64 KB |
| GPIO | `0x1000_0000` | `addr[31:8] == 0x10_0000` | 256 B |
| Timer | `0x1000_1000` | `addr[31:8] == 0x10_0010` | 256 B |
| UART | `0x1000_2000` | `addr[31:8] == 0x10_0020` | 256 B |
| VGA | `0x1000_3000` | `addr[31:12] == 0x1_0003` | 4 KB |
| PS/2 | `0x1000_4000` | `addr[31:8] == 0x10_0040` | 256 B |
| none | anything else | none of the above | |

**Rule to remember:** *number of unchecked bits = size of the region.*

`sel_none` drives a tiny dummy slave in `wheel_soc.v` that just returns
`ready` with data 0. Without it, a bad pointer would make the CPU wait for
`ready` forever and the whole computer would freeze.

### 3. Boot ROM ([boot_rom.v](../rtl/boot_rom.v))

- 4096 words × 32 bits = 16 KB, filled by `$readmemh("firmware.hex")` at
  synthesis time. Vivado turns this into Block RAM with the program already
  inside the bitstream.
- Address: `mem[addr[13:2]]`. We drop bits `[1:0]` because they are the byte
  offset inside a 32-bit word.
- **Synchronous read** (data appears after the clock edge), which is why
  `ready` comes one cycle later. This is how BRAM works.
- Writes are acknowledged but ignored (it's a ROM).
- The CPU starts executing at address 0 after reset (`PROGADDR_RESET = 0`).

### 4. RAM ([bram_ram.v](../rtl/bram_ram.v))

Same as the ROM, plus writes. 16384 words = 64 KB. The `for` loop writes only
the bytes whose `wstrb` bit is set, which is what the RISC-V `sb` (store byte)
and `sh` (store half) instructions need. This coding style is Vivado's
template for "BRAM with byte write enables".

### 5. CPU configuration (in [wheel_soc.v](../rtl/wheel_soc.v))

You don't need to know PicoRV32's insides, only how we configured it:

| Parameter | Value | Why |
|-----------|-------|-----|
| `PROGADDR_RESET` | `0x0000_0000` | Start running from the boot ROM |
| `STACKADDR` | `0x0002_0000` | Top of RAM; the stack grows down |
| `BARREL_SHIFTER` | 1 | Fast shifts (1 cycle instead of 1 per bit) |
| `ENABLE_COUNTERS` | 1 | `rdcycle` instruction works (used by the `uptime` command) |
| `ENABLE_IRQ` | 0 | No interrupts; all peripherals are **polled** |
| `CATCH_MISALIGN`, `CATCH_ILLINSN` | 1 | A bad access or instruction raises `trap` instead of doing something random |

PicoRV32 is not pipelined; it takes roughly 3 to 5 clock cycles per
instruction. That is plenty for a text shell.

### 6. Top level and reset ([top_wheel.v](../rtl/top_wheel.v))

- Port names match the Digilent constraints file ([constraints/wheel.xdc](../constraints/wheel.xdc)).
- `CPU_RESETN` button is **active low** (pressed = 0). We invert it to
  active-high `rst`.
- **Reset synchroniser:** a 4-flop shift register. Reset *asserts* immediately
  (asynchronous) but *releases* in sync with the clock. This guarantees every
  flip-flop leaves reset on the same clock edge.
- Buttons are packed as `{BTND, BTNR, BTNL, BTNU, BTNC}` → bit 0 is centre.
- UART pin names look swapped: `UART_RXD_OUT` is *our* TX. The names come from
  the USB chip's point of view (Person 3 explains this too).

### 7. Firmware build (C → hardware)

```
main.c + start.S ──riscv64-elf-gcc -march=rv32i──► firmware.elf
   ──objcopy──► firmware.bin ──► firmware.hex (one 32-bit word per line, 4096 lines)
   ──$readmemh in boot_rom.v──► baked into the bitstream by Vivado
```

[start.S](../firmware/start.S) runs first after reset:
1. Set the stack pointer to the top of RAM.
2. Copy initialised global variables (`.data`) from ROM to RAM.
3. Zero the uninitialised globals (`.bss`).
4. Call `main()`.

[wheel.h](../firmware/wheel.h) has the register addresses as C macros, for example
`#define GPIO_LED REG32(0x10000000)`. `REG32` is a `volatile` pointer, so the
compiler really does each read and write.

**Changing the C code means rebuilding the bitstream** (`make bit`), because
the program lives inside the FPGA's Block RAM.

---

## Run your tests

```sh
make sim TB=tb_address_decoder
make sim TB=tb_memory
make sim TB=tb_wheel_soc
make sim TB=tb_top_wheel      # whole system with the real firmware: takes several minutes
make test                     # every testbench in the project
```

Each prints a `PASS` line at the end, and `make` fails if it doesn't.

**How the tests work:**
- `tb_address_decoder` tries addresses at the start and end of every region
  and in the gaps between them. It checks that exactly the expected select
  line is high.
- `tb_memory` loads [sim/rom_test.hex](../sim/rom_test.hex) (word *i* = `A5A50000 + i`),
  reads it back, tries to write the ROM (must not change), then writes and
  reads RAM with full words, halves and single bytes. It also checks that
  `ready` is a one-cycle pulse.
- `tb_wheel_soc` runs a small hand-assembled program
  ([sim/soc_dummy.hex](../sim/soc_dummy.hex)) on the **real CPU** and watches
  the LED pins.
- `tb_top_wheel` is the "final exam". It boots the real shell, types commands
  over a simulated UART and PS/2 keyboard, and reads the VGA text memory to
  check what the screen shows.

---

## Demo script (your part)

1. Show the block diagram above and the memory map.
2. `make bit`, then program the board (`make program` or `openFPGALoader -b nexys_a7_100 build/top_wheel.bit`).
3. The screen shows `WHEEL OS Booting...` and the `wheel>` prompt. *"This is our C program, running from the boot ROM on the RISC-V CPU."*
4. Prove the memory map is real:
   ```
   wheel> peek 0          ← first instruction in the ROM
   wheel> poke 10000 12345678
   wheel> peek 10000      ← reads back 0x12345678 from RAM
   wheel> peek 20000000   ← unmapped: reads 0, and the computer does NOT freeze
   ```
5. Press **CPU_RESET**: the screen clears and it reboots.
6. Hand over to the others: *"The CPU talks to every peripheral through
   the same bus. Person 2 will show the display..."*

**Suggested team order:** 1 (architecture and boot) → 2 (screen) →
4 (keyboard, LEDs, timer) → 3 (UART mirror on the laptop).

---

## Questions the lecturer might ask

**Q: Why RISC-V / PicoRV32?**
Open ISA, free GCC toolchain, and PicoRV32 is small, well tested and has a
simple memory bus. It is ideal for an FPGA.

**Q: What does RV32I mean?**
32-bit RISC-V, base **I**nteger instruction set only, about 40 instructions.
There is no hardware multiply or divide, so GCC uses software routines
(libgcc) for those.

**Q: Why does memory take 2 clock cycles?**
Block RAM has a registered (synchronous) read: you give the address on one
edge and the data comes out after the next. So `ready` is one cycle after
`valid`.

**Q: What happens if the CPU reads an address where nothing exists?**
The decoder raises `sel_none`, a dummy responder returns `ready` with 0, and
the CPU carries on. We test this in `tb_wheel_soc` and you can show it live
with `peek 20000000`.

**Q: Why synchronise the reset?**
If reset is released at a random time relative to the clock, some flip-flops
might leave reset one cycle before others, or go metastable. Asynchronous
assert with synchronous release avoids this.

**Q: How did the program get into the FPGA?**
`$readmemh` in `boot_rom.v` initialises the Block RAM. Vivado stores those
contents in the bitstream, so the program is there the moment the FPGA is
configured.

**Q: Do you use interrupts?**
No. `ENABLE_IRQ = 0`. The firmware polls status registers in a loop. The timer
already produces an `irq` signal, so interrupts could be turned on later.

**Q: Why is `mem_ready` just an OR of all the readys?**
The decoder guarantees only one slave is selected, so only one can ever
answer.

**Q: How do you know it works?**
Every module has a self-checking testbench that prints PASS or FAIL. The top
testbench runs the actual compiled C program on the full design in Icarus
Verilog.
