# Person 3: UART serial port

**Your story in one sentence:** *"I built the serial port: it sends and
receives bytes to the PC over USB at 115200 baud, so everything on the screen
is mirrored in a terminal on the laptop, and you can type commands from
there."*

## Team split

| # | Area | Doc |
|---|------|-----|
| 1 | CPU, ROM, RAM, address decoder, top level, firmware build | [1-cpu-memory-system.md](1-cpu-memory-system.md) |
| 2 | VGA text display (monitor output) | [2-vga-display.md](2-vga-display.md) |
| **3** | **UART serial port (PC terminal)** | **this file** |
| 4 | PS/2 keyboard, GPIO (LEDs/switches/buttons), timer | [4-keyboard-gpio-timer.md](4-keyboard-gpio-timer.md) |

## Remember these 5 things

1. **115200 baud, 8N1:** 8 data bits, **N**o parity, **1** stop bit. LSB first.
2. **868 clocks per bit** (100 MHz ÷ 115200 ≈ 868). One byte = 10 bits = 8680 clocks ≈ **87 µs**.
3. **Frame:** idle high → **start bit 0** → d0..d7 → **stop bit 1**.
4. **Receiver samples in the middle of each bit:** wait half a bit after the start edge, then one full bit for each sample.
5. **Peripheral = TX + RX + a 16-byte FIFO** for received bytes. Status bits are polled by the CPU.

---

## Your files

| File | What it is | Lines |
|------|-----------|------:|
| [rtl/uart_tx.v](../rtl/uart_tx.v) | Transmitter: byte → serial bits | 57 |
| [rtl/uart_rx.v](../rtl/uart_rx.v) | Receiver: serial bits → byte | 112 |
| [rtl/uart_peripheral.v](../rtl/uart_peripheral.v) | Memory-mapped wrapper: registers, RX FIFO, error flags | 121 |

| Testbench | What it proves |
|-----------|----------------|
| [tb/tb_uart_tx.v](../tb/tb_uart_tx.v) | Every byte decoded by an independent receiver; **exact** bit timing (frame = 10 × 868 clocks) |
| [tb/tb_uart_rx.v](../tb/tb_uart_rx.v) | All 256 byte values; ±3 % baud error; glitch rejection; framing error and BREAK recovery |
| [tb/tb_uart_peripheral.v](../tb/tb_uart_peripheral.v) | Register map; polled TX of a string; bus stalls instead of dropping bytes; FIFO order and overflow; error flags |
| [tb/uart_driver.vh](../tb/uart_driver.vh) | Shared helper: a fake PC that *sends* serial bytes into the design |
| [tb/uart_monitor.vh](../tb/uart_monitor.vh) | Shared helper: a fake PC that *receives* serial bytes from the design |

---

## How it works

### 1. The UART frame

```
 line:  ‾‾‾‾‾‾\_____/‾‾‾‾‾\_____ ... _____/‾‾‾‾‾‾‾‾‾
        idle  start  d0    d1          d7  stop  idle
         (1)   (0)                          (1)
              |<-868->|<-868->|   10 bits total = 8680 clocks
```

There is no shared clock. Both sides agree on the speed (baud rate) in
advance. The falling edge of the start bit tells the receiver "a byte begins
now".

### 2. Transmitter ([uart_tx.v](../rtl/uart_tx.v))

```
start pulse + data ──► shreg = {1 (stop), data[7:0]}, tx = 0 (start bit)
every 868 clocks   ──► tx = shreg[0]; shift right; bits_left - 1
after 9 shifts     ──► stop bit done, busy = 0
```

- `clk_cnt` counts down from 867 to 0 for each bit.
- `bits_left` starts at 9 (8 data + 1 stop).
- The shift register refills with 1s from the top, so after the data the line
  naturally becomes the stop bit and then idle.
- `busy` is high for the whole frame. Don't start a new byte until it falls.

### 3. Receiver ([uart_rx.v](../rtl/uart_rx.v)): a small state machine

```
   ┌──────┐ rx goes low ┌───────┐ wait 434 clocks ┌──────┐ 8 × (wait 868, sample) ┌──────┐
   │ IDLE │────────────►│ START │────────────────►│ DATA │───────────────────────►│ STOP │
   └──────┘             └───────┘ still low?      └──────┘                        └──────┘
      ▲   ▲                  │ no → glitch                                stop=1 │   │ stop=0
      │   └──────────────────┘                                    valid pulse   │   ▼
      │◄────────────────────────────────────────────────────────────────────────┘ ┌──────┐
      └────────────────────── line back high ─────────────────────────────────────│ WAIT │
                                                                       frame_err  └──────┘
```

1. **2-flop synchroniser:** `rx` comes from outside the FPGA with no
   relationship to our clock, so it passes through two flip-flops first to
   avoid metastability.
2. **IDLE:** wait for the line to go low (a possible start bit).
3. **START:** wait **half a bit** (434 clocks) and look again. Still low → real
   start bit, and we are now in the **middle** of it. High again → it was a
   noise glitch, so go back to IDLE.
4. **DATA:** wait a full bit (868) → now in the middle of d0 → sample. Repeat 8
   times, shifting in from the top (LSB arrives first).
5. **STOP:** wait a full bit, check the line is 1.
   - 1 → `valid` pulses for one clock with the byte on `data`.
   - 0 → `frame_err` pulse, byte dropped, go to **WAIT**.
6. **WAIT:** stay here until the line goes high. This handles a BREAK (line
   held low for a long time) without producing fake bytes.

**Why sample in the middle?** It gives the most margin if the two sides'
clocks are slightly different. Over 10 bits we can be up to about half a bit
off; the testbench shows ±3 % baud error still works.

### 4. Peripheral ([uart_peripheral.v](../rtl/uart_peripheral.v))

**Memory map (base `0x1000_2000`):**

| Offset | Name | Access | Meaning |
|--------|------|--------|---------|
| `0x00` | TXDATA | W | Write a byte → it gets sent |
| `0x04` | STATUS | R / W1C | bit0 TX_BUSY, bit1 RX_VALID, bit2 RX_OVERRUN, bit3 RX_FRAME_ERR |
| `0x08` | RX_DATA | R | Oldest received byte. **Reading it removes it** from the FIFO. |

- **W1C = "write 1 to clear".** Error flags stay set until the CPU writes a 1
  to that bit. Writing 0 changes nothing, so the CPU can clear one flag without
  touching the others.
- **TX stall backstop:** if software writes TXDATA while the transmitter is
  busy, the peripheral simply withholds `ready`, so the CPU waits instead of
  the byte being lost.
- **RX FIFO (16 bytes):** the CPU might be busy (e.g. printing, which takes
  87 µs per character) when bytes arrive. Pasting text into the terminal would
  lose characters with only a single register.

**The FIFO trick (worth remembering):**
The read and write pointers have **one extra bit** (5 bits for 16 entries).
- `wr_ptr == rd_ptr` → **empty**.
- Lower 4 bits equal but the top bit different → **full** (the writer has
  lapped the reader once).

If the FIFO is full, the new byte is dropped and `RX_OVERRUN` is set.

### 5. Board pins: the name trap

| Our signal | Board pin name | Why it looks backwards |
|------------|---------------|------------------------|
| `uart_txd` (we send) | `UART_RXD_OUT` | Named from the **USB chip's** point of view: it *receives* what we send |
| `uart_rxd` (we receive) | `UART_TXD_IN` | The USB chip *transmits* to us |

The board has an FTDI USB-UART chip, so one micro-USB cable carries both JTAG
programming and the serial port. On Linux it appears as `/dev/ttyUSB1`.

### 6. Firmware side (in [firmware/main.c](../firmware/main.c))

```c
static void uart_putc(char c) {
    while (UART_STATUS & UART_STATUS_TX_BUSY) ;   // wait until free
    UART_TXDATA = c;                              // send
}
static int uart_try_getc(char *c) {
    if (!(UART_STATUS & UART_STATUS_RX_VALID)) return 0;
    *c = UART_RXDATA;                              // read = pop from FIFO
    return 1;
}
```

`console_putc()` sends every character to **both** the VGA screen and the
UART. `console_getchar()` takes input from **either** the PS/2 keyboard or
the UART, whichever has a byte first.

---

## Run your tests

```sh
make sim TB=tb_uart_tx
make sim TB=tb_uart_rx
make sim TB=tb_uart_peripheral
```

**How the tests work:**
- `tb_uart_tx` sends bytes and decodes them with a separate behavioural
  receiver ([uart_monitor.vh](../tb/uart_monitor.vh)). It also measures that
  each frame lasts **exactly** 10 × 868 clocks and that the line only changes
  on bit boundaries.
- `tb_uart_rx` uses [uart_driver.vh](../tb/uart_driver.vh) to send:
  1. all 256 byte values back to back;
  2. bytes at −3 % and +3 % wrong baud rate;
  3. short glitches (1 µs and 3 µs; half a bit is 4.34 µs), which must produce nothing;
  4. a bad stop bit (must give `frame_err`) and a BREAK, then normal bytes again.
- `tb_uart_peripheral` tests through the bus like the CPU would: polled
  string transmit, back-to-back writes that must stall, register readback,
  FIFO order, overflow → `RX_OVERRUN`, bad stop → `RX_FRAME_ERR`, and receiving
  while transmitting (full duplex).

---

## Demo script (your part)

1. Open a terminal on the laptop:
   ```sh
   picocom -b 115200 /dev/ttyUSB1          # quit: Ctrl-A then Ctrl-X
   ```
2. Press **CPU_RESET** on the board. The boot banner appears **on the laptop
   and the monitor at the same time**.
3. Type `help` **on the laptop**. The command runs and the output appears on
   both screens.
4. Paste a long line into the terminal: nothing is lost (thanks to the FIFO).
5. Read your status register:
   ```
   wheel> peek 10002004
   ```
   Explain the bits (usually 0 or 1: TX_BUSY may be set because the CPU is
   printing at that moment).

---

## Questions the lecturer might ask

**Q: What does 8N1 mean?**
8 data bits, No parity, 1 stop bit. Together with the start bit that's 10
bits per byte.

**Q: Why 868?**
100,000,000 / 115,200 = 868.06. Rounding to 868 gives 115,207 baud, only
0.006 % error.

**Q: How fast can you send?**
10 bits per byte → 11,520 bytes per second, about 87 µs per character.

**Q: How do you stay in sync without a clock wire?**
Both sides use the same baud rate. The start bit's falling edge resets the
timing every byte, so errors only add up over 10 bits.

**Q: Why sample in the middle of the bit?**
That's the point furthest from both edges, so it tolerates the most clock
mismatch and noise.

**Q: Why two flip-flops on the input?**
The input is asynchronous. If it changes right at a clock edge, the first
flip-flop can go metastable; the second gives it a whole cycle to settle.

**Q: What is a framing error?**
The stop bit was 0 instead of 1. Either the baud rates don't match or the line
is held low (BREAK). We drop that byte and wait for the line to go high.

**Q: Why a FIFO?**
The CPU only checks for input between other work. Without a buffer, bytes
arriving while it's busy printing would overwrite each other.

**Q: Why does reading RX_DATA remove the byte?**
It's the simplest interface: one read = one byte, like popping a queue. The
firmware reads it exactly once.

**Q: Why are there two ways to type (keyboard and UART)?**
The PS/2 keyboard makes the computer standalone; the UART is useful for
debugging and testing (the full-system testbench types through it).
