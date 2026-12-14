# Person 2: VGA text display

**Your story in one sentence:** *"I built the graphics card: it turns a block
of memory full of character codes into an 80×30 text screen on a 640×480 VGA
monitor."*

## Team split

| # | Area | Doc |
|---|------|-----|
| 1 | CPU, ROM, RAM, address decoder, top level, firmware build | [1-cpu-memory-system.md](1-cpu-memory-system.md) |
| **2** | **VGA text display (monitor output)** | **this file** |
| 3 | UART serial port (PC terminal) | [3-uart-serial.md](3-uart-serial.md) |
| 4 | PS/2 keyboard, GPIO (LEDs/switches/buttons), timer | [4-keyboard-gpio-timer.md](4-keyboard-gpio-timer.md) |

## Remember these 5 things

1. **640×480 at 60 Hz.** A full line is **800** pixel times and a full frame is **525** lines (the extra is blanking and sync).
2. **Pixel clock = 25 MHz** = 100 MHz ÷ 4. We use a *clock enable* (`pixel_tick`, high 1 cycle in 4), **not** a second clock.
3. **80×30 characters**, each **8×16 pixels** (640/8 = 80, 480/16 = 30).
4. **Pipeline:** pixel (x,y) → which cell → **text RAM** gives the character → **font ROM** gives 8 pixels of that row → pick one bit → foreground or background colour.
5. The CPU writes characters to **`0x1000_3000 + row*80 + col`**. Registers (cursor, colours) are at **`+0xF00`**.

---

## Your files

| File | What it is | Lines |
|------|-----------|------:|
| [rtl/vga_timing.v](../rtl/vga_timing.v) | Generates x, y, hsync, vsync, active_video | 64 |
| [rtl/vga_text.v](../rtl/vga_text.v) | Text RAM + registers + pixel pipeline + cursor | 169 |
| [rtl/font_rom.v](../rtl/font_rom.v) | 128 characters × 16 rows of 8 pixels (**generated**, don't edit by hand) | 976 |
| [scripts/gen_font_rom.py](../scripts/gen_font_rom.py) | Python script that made `font_rom.v` from the Spleen 8×16 font | |

| Testbench | What it proves |
|-----------|----------------|
| [tb/tb_vga_timing.v](../tb/tb_vga_timing.v) | Exact counts: tick every 4 clocks, 800×525, sync positions and widths, 640×480 active pixels |
| [tb/tb_font_rom.v](../tb/tb_font_rom.v) | 1-cycle latency, bit order, hand-checked rows of `A _ \| g`, all printable chars non-empty; prints "WHEEL" in ASCII art |
| [tb/tb_vga_text.v](../tb/tb_vga_text.v) | **Every pixel of 4 full frames** compared against a reference model (cursor blink on/off, colours, sync) |

---

## How it works

### 1. VGA timing ([vga_timing.v](../rtl/vga_timing.v))

A VGA monitor draws left to right, top to bottom. After each line it needs a
horizontal sync pulse; after each frame it needs a vertical sync pulse. Around
each pulse there are "porches" where the output must be black.

```
Horizontal (one line), in pixels:
|<────────── 640 visible ──────────>|<16 front>|<96 SYNC>|<48 back>|   = 800
                                     hsync low ^^^^^^^^^

Vertical (one frame), in lines:
|<────────── 480 visible ──────────>|<10 front>|< 2 SYNC>|<33 back>|   = 525
```

**Mnemonic:** *"640 + 16 + 96 + 48 = 800"* and *"480 + 10 + 2 + 33 = 525"*.

- `x` counts 0..799 and `y` counts 0..524. They only move when `pixel_tick` is high.
- `active_video = (x < 640) && (y < 480)`.
- `hsync` is low (active-low) when 656 ≤ x < 752; `vsync` is low when 490 ≤ y < 492.

**Numbers:**
- 1 line = 800 × 4 clocks = **3200 clocks = 32 µs → 31.25 kHz**
- 1 frame = 525 × 3200 = **1,680,000 clocks → 59.5 Hz**. The standard is 25.175 MHz / 60 Hz; 25.000 MHz is close enough that every monitor accepts it.

**Why a clock enable instead of a 25 MHz clock?** Everything stays in one
100 MHz clock domain, so there is no clock-domain crossing between the CPU
writing text and the video reading it. It also needs no PLL/MMCM.

### 2. The text console ([vga_text.v](../rtl/vga_text.v))

**Memory map (base `0x1000_3000`):**

| Offset | Name | Meaning |
|--------|------|---------|
| `0x000`-`0x95F` | TEXT | One byte per character cell, cell = `row*80 + col` (2400 cells) |
| `0xF00` | CTRL | bit0 cursor on, bit1 cursor blink (reset value `11`) |
| `0xF04` | CURSOR_X | column 0-79 |
| `0xF08` | CURSOR_Y | row 0-29 |
| `0xF0C` | FG_COLOR | 12-bit `RGB` text colour (reset `FFF` white) |
| `0xF10` | BG_COLOR | 12-bit `RGB` background (reset `000` black) |

`addr[11:8] == 0xF` means "this is a register", otherwise it's the text RAM.

**Text RAM:** 1024 × 32-bit words (4 KB) of **dual-port** Block RAM. Only 2400
bytes are shown.
- **Port A = CPU** (read/write, with byte enables, so `sb` writes one character).
- **Port B = video** (read only).
- Both ports work at the same time, so the CPU never has to wait for the screen.
- On power-up it is filled with `0x20` (space).

### 3. The pixel pipeline (draw this, it's the core of your talk)

```
   x, y from vga_timing
      │
      │  col = x / 8  = x[9:3]        (0..79)
      │  row = y / 16 = y[8:4]        (0..29)
      │  cell = row*80 + col = row*64 + row*16 + col   ← shifts and adds, no multiplier
      ▼
 ┌──────────┐   1 clock
 │ text RAM │──► 32-bit word; pick byte cell[1:0] ──► chr (ASCII code)
 └──────────┘
      ▼
 ┌──────────┐   1 clock     address = {chr[6:0], y[3:0]}  (which char, which of its 16 rows)
 │ font ROM │──► 8 bits, e.g. 'A' row 5 = 0b01100110
 └──────────┘
      ▼
  pixel_on = font_bits[7 - x[2:0]]   OR cursor
  rgb      = !active ? black : (pixel_on ? FG : BG)
      ▼
  registered on pixel_tick, together with hsync and vsync → VGA pins
```

**Why it fits:** each pixel lasts 4 clocks, and the two lookups take 2 clocks.
So the colour is ready before the next `pixel_tick`.

**Why register hsync/vsync in the same place as RGB?** They must stay lined up
with the pixel they belong to. All three are delayed by exactly 1 pixel, so the
picture isn't shifted sideways.

**Why black outside the active area?** Monitors measure the "black level"
during blanking. Colour there would make the picture look washed out or
unstable.

### 4. Font ROM ([font_rom.v](../rtl/font_rom.v))

- 128 characters × 16 rows × 8 bits = **2 KB**. Address = `{char[6:0], row[3:0]}` (11 bits).
- **Bit 7 = leftmost pixel.** That's why the pipeline uses `7 - x[2:0]`.
- Codes `0x20`-`0x7E` come from the open-source **Spleen** font. Control codes are blank.
- Synchronous read (1 clock) so Vivado puts it in Block RAM.
- Generated with `python3 scripts/gen_font_rom.py spleen-8x16.bdf LICENSE > rtl/font_rom.v`.
  The comments next to each line show the pixels, e.g. `8'h18; // ...##...`

### 5. Cursor

- An underscore on the **bottom 2 scan lines** of its cell (`y[3:1] == 3'b111`, so rows 14 and 15).
- Blink: a frame counter increments once per frame; bit 4 toggles every 16 frames ≈ **0.27 s**.
- `CTRL = 0` hides the cursor, `1` = steady, `3` = blinking.

### 6. Colours

12-bit colour: 4 bits each of R, G, B → **4096 colours**. The Nexys A7 turns
each 4-bit value into a voltage with a resistor ladder (a simple DAC).
Examples: `F00` red, `0F0` green, `00F` blue, `FF0` yellow, `FFF` white.

### 7. Firmware side (in [firmware/main.c](../firmware/main.c))

- `vga_putc()` writes one byte to `VGA_TEXT[row*80 + col]` and moves the cursor.
- `vga_clear()` writes `0x20202020` (4 spaces) to every word.
- `vga_scroll()` copies each row up by one (20 words per row) and blanks the last row. This runs when output reaches row 30.
- `color <fg> <bg>` writes FG_COLOR and BG_COLOR.

---

## Run your tests

```sh
make sim TB=tb_vga_timing
make sim TB=tb_font_rom
make sim TB=tb_vga_text
```

**How the tests work:**
- `tb_vga_timing` runs a bit more than one frame and counts everything:
  `pixel_tick` exactly every 4 clocks, `hsync` low for exactly 96 pixels at
  the right place, exactly 640×480 active pixels, line = 3200 clocks,
  frame = 1,680,000 clocks.
- `tb_font_rom` checks specific rows of `A`, `_`, `|` and `g` against
  hand-drawn values, checks that every printable character has some pixels and
  space is blank, then prints "WHEEL" as ASCII art in the log.
- `tb_vga_text` is the big one. It writes text through the bus, then a
  **reference model** (its own copy of the text and the font) predicts the
  colour, HS and VS of **every single pixel** for 4 full frames:
  - frames A/B: cursor blinking (sped up so it toggles each frame), so the cursor appears in exactly one of them
  - frame C: blink off, so the cursor is always shown
  - frame D: cursor off, with new colours

---

## Demo script (your part)

1. Point at the monitor. *"Every character you see comes from the text RAM,
   drawn live 60 times a second by the hardware. The CPU just writes bytes."*
2. Change the colours:
   ```
   wheel> color 0F0 000      ← green on black (retro terminal)
   wheel> color FFF 00F      ← white on blue
   wheel> color FFF 000      ← back to normal
   ```
3. Write directly into video memory (shows the memory map):
   ```
   wheel> poke 10003000 44434241
   ```
   **ABCD** appears in the top-left corner. Point out that the word is
   little-endian: byte 0 (`41` = 'A') goes to column 0.
4. Cursor control:
   ```
   wheel> poke 10003F00 0    ← cursor disappears
   wheel> poke 10003F00 1    ← steady cursor
   wheel> poke 10003F00 3    ← blinking again
   ```
5. Type `help` a few times to show the screen **scrolling** when it fills 30 lines.
6. `clear` clears the screen.

---

## Questions the lecturer might ask

**Q: Why 640×480?**
It is the simplest standard VGA mode. Its 25 MHz pixel clock is exactly
100 MHz ÷ 4, and every monitor supports it.

**Q: What are the front porch and back porch?**
Blank time before and after the sync pulse. On old CRTs the electron beam
needed this time to move back to the left (or the top). Monitors still expect
the same timing.

**Q: Why not use a 25 MHz clock from a PLL?**
We'd have two clock domains, and the CPU (100 MHz) writing to the text RAM
read by the video (25 MHz) would need careful clock-domain crossing. A clock
enable keeps everything in one domain.

**Q: How do you multiply by 80 with no multiplier?**
80 = 64 + 16, so `row*80 = (row << 6) + (row << 4)`. That's just wiring and an
adder.

**Q: How do you divide x by 8 and y by 16?**
Take the upper bits: `x[9:3]` and `y[8:4]`. The lower bits (`x[2:0]`, `y[3:0]`)
are the position *inside* the character.

**Q: What if the CPU writes while the screen is being drawn?**
The text RAM is true dual-port: the CPU and video have their own ports and
never block each other. At worst a character changes halfway through a frame,
which you can't see.

**Q: Why is there a delay of one pixel?**
The output registers. We delay RGB, HS and VS by the same amount, so they stay
aligned; the monitor doesn't care about a 1-pixel offset.

**Q: How much FPGA memory does the display use?**
Text RAM 4 KB plus font ROM 2 KB, both in Block RAM.

**Q: How did you verify it without a monitor?**
`tb_vga_text` compares the output with a reference model pixel by pixel for 4
frames, over a million pixels. If one pixel is wrong, it fails.
