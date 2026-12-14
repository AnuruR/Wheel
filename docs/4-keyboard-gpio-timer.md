# Person 4: Keyboard, GPIO and timer

**Your story in one sentence:** *"I built the computer's inputs and simple
I/O: the PS/2 keyboard receiver, the LEDs, switches and buttons, and a
hardware timer."*

You have the most modules, but three of them are very small (GPIO 64 lines,
timer 89 lines). The keyboard is the interesting part.

## Team split

| # | Area | Doc |
|---|------|-----|
| 1 | CPU, ROM, RAM, address decoder, top level, firmware build | [1-cpu-memory-system.md](1-cpu-memory-system.md) |
| 2 | VGA text display (monitor output) | [2-vga-display.md](2-vga-display.md) |
| 3 | UART serial port (PC terminal) | [3-uart-serial.md](3-uart-serial.md) |
| **4** | **PS/2 keyboard, GPIO (LEDs/switches/buttons), timer** | **this file** |

## Remember these 5 things

1. **USB keyboard → board's PIC24 chip → PS/2 → FPGA.** The FPGA only sees PS/2 (2 wires: clock and data).
2. **PS/2 frame = 11 bits:** start 0, 8 data (LSB first), **odd parity**, stop 1. The **keyboard** drives the clock (10-16.7 kHz); we read data on its **falling edge**.
3. **Hardware gives scancode bytes, software turns them into letters.** Press A → `1C`; release A → `F0 1C`.
4. **GPIO:** LEDs at `+0x00` (R/W), switches at `+0x04`, buttons at `+0x08`. Inputs go through 2-flop synchronisers.
5. **Timer:** 32-bit counter at 100 MHz with COUNT, COMPARE, CTRL, STATUS. **Period = COMPARE + 1** clocks in auto-reload mode.

---

## Your files

| File | What it is | Lines |
|------|-----------|------:|
| [rtl/ps2_rx.v](../rtl/ps2_rx.v) | PS/2 receiver: 2 wires → bytes (filter, edge detect, frame check, timeout) | 112 |
| [rtl/ps2_peripheral.v](../rtl/ps2_peripheral.v) | Memory-mapped wrapper: 16-byte FIFO + status flags | 97 |
| [rtl/gpio.v](../rtl/gpio.v) | LEDs, switches, buttons | 64 |
| [rtl/timer.v](../rtl/timer.v) | Counter / compare timer | 89 |

| Testbench | What it proves |
|-----------|----------------|
| [tb/tb_ps2_rx.v](../tb/tb_ps2_rx.v) | Bytes at 10 / 12.5 / 16.7 kHz; parity and stop errors; 200 ns glitches ignored; half-frame timeout and recovery |
| [tb/tb_ps2_peripheral.v](../tb/tb_ps2_peripheral.v) | RX_VALID / RX_DATA; key press + release `1C F0 1C` in order; FIFO overflow; parity error flag |
| [tb/tb_gpio.v](../tb/tb_gpio.v) | LED write/readback and byte strobes; switches and buttons read back; read-only registers; reset |
| [tb/tb_timer.v](../tb/tb_timer.v) | Counts only when enabled; write COUNT; compare match; W1C; IRQ gating; auto-reload period |
| [tb/ps2_device.vh](../tb/ps2_device.vh) | Shared helper: a fake keyboard that sends PS/2 frames (can inject parity/stop errors) |

---

## Part A: PS/2 keyboard

### 1. The PS/2 frame

```
PS2_CLK   ‾‾‾‾\_/‾\_/‾\_/‾\_/‾\_/‾\_/‾\_/‾\_/‾\_/‾\_/‾\_/‾‾‾‾   (driven by the keyboard)
PS2_DATA  ‾‾‾\_____X___X___X___X___X___X___X___X___X___/‾‾‾‾‾
              start d0  d1  d2  d3  d4  d5  d6  d7  par stop
               (0)                                  odd (1)
          read data on each FALLING edge of PS2_CLK  →  11 edges per byte
```

**Odd parity:** the parity bit is chosen so that data + parity has an **odd**
number of 1s. In Verilog: `^frame[9:1] == 1` (XOR of all 9 bits).

### 2. Receiver ([ps2_rx.v](../rtl/ps2_rx.v)): four steps

```
PS2_CLK ─► [2-FF sync] ─► [glitch filter: must hold 1 µs] ─► [falling edge?] ─┐
PS2_DATA ─► [2-FF sync] ──────────────────────────────────────────────────────┴─► [shift in bit]
                                                                     after 11 bits → check → valid / error
                                                   no edge for 250 µs mid-frame → error, start over
```

1. **Synchronise** both wires with two flip-flops (they are asynchronous).
2. **Filter the clock:** the filtered clock only changes after the new level has
   held for **100 cycles = 1 µs**. Noise spikes on the cable are ignored. One
   fake edge would shift every following bit, so this matters.
3. **Detect the falling edge** of the filtered clock and shift `PS2_DATA` into
   a register. If the first bit isn't 0, it isn't a start bit, so we ignore it
   (resynchronise).
4. **After 11 bits** check start = 0, stop = 1, odd parity.
   OK → `valid` pulse with the byte. Bad → `error` pulse.

**Timeout:** if a frame stops halfway for **250 µs** (more than 2 bit times),
the partial frame is thrown away with an `error`. This means the receiver can
never get permanently out of step with the keyboard.

**Why not use PS2_CLK as a real clock?** It's slow (about 12 kHz), noisy and
unrelated to our 100 MHz clock. Clocking flip-flops with it would create a
second clock domain. Sampling it with the fast system clock (oversampling) is
simpler and safe.

### 3. Peripheral ([ps2_peripheral.v](../rtl/ps2_peripheral.v))

**Memory map (base `0x1000_4000`):**

| Offset | Name | Access | Meaning |
|--------|------|--------|---------|
| `0x00` | RX_DATA | R | Oldest scancode byte. **Reading removes it.** Reads 0 if empty. |
| `0x04` | STATUS | R / W1C | bit0 RX_VALID, bit1 RX_OVERRUN, bit2 RX_ERROR |

It has a **16-byte FIFO** because one key can send 3 bytes (e.g. `E0 F0 74`),
and the CPU might be busy scrolling the screen.
**It is the same FIFO design as the UART** (pointers with an extra bit:
equal = empty, same low bits but different top bit = full). Person 3 explains it
too.

**W1C** = write 1 to clear: error flags stay set until the CPU writes a 1 to
that bit.

### 4. Scancodes (decoded in software)

| Key action | Bytes sent |
|------------|-----------|
| Press A | `1C` |
| Release A | `F0 1C` (F0 = "break" / released) |
| Press Left Shift | `12` |
| Press keypad Enter | `E0 5A` (E0 = "extended key") |
| Release keypad Enter | `E0 F0 5A` |

This is **scan code set 2**. The hardware doesn't know about letters at all.
`ps2_decode()` in [firmware/main.c](../firmware/main.c) does it:
- remembers if the last byte was `F0` (release) or `E0` (extended);
- tracks Shift (both keys) and Caps Lock;
- looks up the code in `ps2_map[]` or `ps2_map_shift[]`;
- ignores key releases, arrows and other keys we don't use.

---

## Part B: GPIO ([gpio.v](../rtl/gpio.v))

**Memory map (base `0x1000_0000`):**

| Offset | Name | Access | Bits |
|--------|------|--------|------|
| `0x00` | LED | R/W | `[15:0]` → 16 LEDs |
| `0x04` | SW | R | `[15:0]` ← 16 slide switches |
| `0x08` | BTN | R | `[4:0]` = {D, R, L, U, C} (bit 0 = centre) |

- **Switches and buttons** pass through **2-flop synchronisers** (they're
  asynchronous to the clock). This is *not* debouncing. We don't need
  debouncing because the firmware just reads the current state when you type
  `sw` or `btn`, rather than counting presses.
- **LED writes** respect byte strobes: `wstrb[0]` writes LEDs 7..0, `wstrb[1]`
  writes LEDs 15..8. Upper 16 bits of the write are ignored.
- Writes to SW/BTN do nothing. Unused offsets read 0.
- Reset turns all LEDs off.

## Part C: Timer ([timer.v](../rtl/timer.v))

**Memory map (base `0x1000_1000`):**

| Offset | Name | Access | Meaning |
|--------|------|--------|---------|
| `0x00` | COUNT | R/W | Counts up by 1 every clock (100 MHz) while enabled |
| `0x04` | COMPARE | R/W | Match value (reset `FFFFFFFF`) |
| `0x08` | CTRL | R/W | bit0 **EN**, bit1 **IRQ_EN**, bit2 **AUTO_RELOAD** |
| `0x0C` | STATUS | R / W1C | bit0 **MATCH**: set when COUNT == COMPARE |

- `hit = EN && (COUNT == COMPARE)`. On a hit, MATCH becomes 1.
- With AUTO_RELOAD, COUNT goes back to 0 on a hit. It counts 0, 1, …,
  COMPARE: that's **COMPARE + 1** clocks per period.
  Example: 1 second = 100,000,000 clocks → COMPARE = 99,999,999 = `0x05F5E0FF`.
- `irq = MATCH & IRQ_EN`. **However, the CPU has interrupts turned off**
  (`ENABLE_IRQ = 0`), so the timer is used by polling.
- In the code, the W1C clear comes *before* the match check, so if a new match
  happens in the same cycle as the clear, the new match wins and isn't lost.
- Byte write strobes are honoured on COUNT and COMPARE.

> **Honest note in case you're asked:** the shell's `uptime` command does
> **not** use this timer. It reads the CPU's built-in cycle counter
> (`rdcycle`). The timer works and is fully tested; you can demo it with
> `peek`/`poke` (below).

---

## Run your tests

```sh
make sim TB=tb_ps2_rx
make sim TB=tb_ps2_peripheral
make sim TB=tb_gpio
make sim TB=tb_timer
```

**How the tests work:**
- `tb_ps2_rx` uses the fake keyboard in [ps2_device.vh](../tb/ps2_device.vh):
  1. normal bytes at 12.5 kHz, then at the PS/2 limits 10 kHz and 16.7 kHz;
  2. a wrong parity bit and a wrong stop bit → `error`, no byte;
  3. 200 ns clock spikes while idle and in the middle of a frame → ignored;
  4. a frame cut off halfway → timeout `error`, then the next frame is still received correctly.
- `tb_ps2_peripheral` sends a whole key press/release (`1C F0 1C`) and reads
  it back in order, overflows the FIFO with 18 bytes (16 kept, overrun flag
  set), and checks that a parity error sets RX_ERROR.
- `tb_gpio` writes `A5C3` to the LEDs and reads it back, tests byte strobes,
  sets switches to `BEEF` and checks the read value, presses buttons, and
  checks that reset turns the LEDs off.
- `tb_timer` checks the counter doesn't count while disabled, counts 1 per
  clock when enabled, MATCH sets at the right time, W1C works, IRQ_EN gates
  `irq`, and the auto-reload period is exactly COMPARE + 1.

---

## Demo script (your part)

**Keyboard:** type on the USB keyboard. Show Shift, Caps Lock and Backspace
working. *"The hardware delivers raw scancodes; the C code turns them into
characters."*

**GPIO:**
```
wheel> led A5A5        ← LEDs show 1010 0101 1010 0101
wheel> led FFFF        ← all on
wheel> sw              ← flip some switches first; shows them in hex
wheel> btn             ← hold a button (e.g. centre) while pressing Enter
wheel> led 0
```

**Timer** (with peek/poke):
```
wheel> poke 10001008 1          ← CTRL = EN: start counting
wheel> peek 10001000            ← COUNT
wheel> peek 10001000            ← bigger: it counts 100 million per second
wheel> poke 10001004 5F5E0FF    ← COMPARE = 99,999,999 (1 second)
wheel> poke 10001008 5          ← EN + AUTO_RELOAD
wheel> peek 1000100C            ← STATUS = 1: a match happened
wheel> poke 1000100C 1          ← write 1 to clear
wheel> peek 1000100C            ← 0, then 1 again a second later
wheel> poke 10001008 0          ← stop
```

---

## Questions the lecturer might ask

**Q: How does a USB keyboard work with PS/2 hardware?**
The Nexys A7 has a PIC24 microcontroller that acts as a USB host and converts
the keyboard into PS/2 signals for the FPGA.

**Q: Who generates the PS/2 clock?**
The keyboard (device), at 10-16.7 kHz. The host only reads it.

**Q: Why do you filter the PS/2 clock?**
Noise on the cable could look like an extra falling edge. Then every bit after
it would be shifted and the byte would be wrong. The filter requires the level
to be stable for 1 µs; real clock phases are about 30-50 µs long.

**Q: What happens if a frame is corrupted?**
Wrong parity, start or stop bit → `error` pulse and RX_ERROR flag; the byte is
not queued. If a frame stops halfway, the 250 µs timeout resets the receiver.

**Q: Why decode scancodes in software instead of hardware?**
Shift, Caps Lock, release codes and extended codes are a lot of state. It's
much easier to write and change in C, and the hardware stays small.

**Q: Do you debounce the buttons?**
No. We synchronise them (2 flip-flops) to avoid metastability. Debouncing only
matters if you count presses; our firmware reads the current level.

**Q: What's the difference between a synchroniser and a debouncer?**
A synchroniser fixes *timing* (metastability) and takes 2 clocks. A debouncer
fixes *mechanical bounce* and needs milliseconds of filtering.

**Q: Why is the auto-reload period COMPARE + 1?**
The counter goes 0, 1, 2, … COMPARE, which is COMPARE + 1 values, and each lasts
one clock.

**Q: Why write-1-to-clear?**
The CPU can clear exactly the flag it handled without a read-modify-write, so
it can't accidentally clear a flag that was set in between.

**Q: Does the timer use interrupts?**
It produces an `irq` output, but the CPU's interrupts are disabled, so
software polls STATUS instead.
