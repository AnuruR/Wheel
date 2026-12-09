/*
 * wheel.h - WHEEL SoC memory map and peripheral register definitions
 *
 *   0x0000_0000  Boot ROM  (16 KB)
 *   0x0001_0000  RAM       (64 KB)
 *   0x1000_0000  GPIO
 *   0x1000_1000  Timer
 *   0x1000_2000  UART
 *   0x1000_3000  VGA text console (80 x 30, registers at +0xF00)
 *   0x1000_4000  PS/2 keyboard (receive only)
 */
#ifndef WHEEL_H
#define WHEEL_H

#include <stdint.h>

#define WHEEL_CLK_HZ        100000000u
#define WHEEL_UART_BAUD     115200u

#define REG32(addr)         (*(volatile uint32_t *)(addr))

/* ---- Memory ------------------------------------------------------------- */
#define ROM_BASE            0x00000000u
#define ROM_SIZE            0x00004000u
#define RAM_BASE            0x00010000u
#define RAM_SIZE            0x00010000u

/* ---- GPIO --------------------------------------------------------------- */
#define GPIO_BASE           0x10000000u
#define GPIO_LED            REG32(GPIO_BASE + 0x00)   /* R/W [15:0] */
#define GPIO_SW             REG32(GPIO_BASE + 0x04)   /* R   [15:0] */
#define GPIO_BTN            REG32(GPIO_BASE + 0x08)   /* R   [4:0]  */

#define BTN_C               (1u << 0)
#define BTN_U               (1u << 1)
#define BTN_L               (1u << 2)
#define BTN_R               (1u << 3)
#define BTN_D               (1u << 4)

/* ---- Timer -------------------------------------------------------------- */
#define TIMER_BASE          0x10001000u
#define TIMER_COUNT         REG32(TIMER_BASE + 0x00)  /* R/W */
#define TIMER_COMPARE       REG32(TIMER_BASE + 0x04)  /* R/W */
#define TIMER_CTRL          REG32(TIMER_BASE + 0x08)  /* R/W */
#define TIMER_STATUS        REG32(TIMER_BASE + 0x0C)  /* R/W1C */

#define TIMER_CTRL_EN           (1u << 0)
#define TIMER_CTRL_IRQ_EN       (1u << 1)
#define TIMER_CTRL_AUTO_RELOAD  (1u << 2)
#define TIMER_STATUS_MATCH      (1u << 0)

/* ---- UART --------------------------------------------------------------- */
#define UART_BASE           0x10002000u
#define UART_TXDATA         REG32(UART_BASE + 0x00)   /* W  [7:0]              */
#define UART_STATUS         REG32(UART_BASE + 0x04)   /* R / W1C (error bits)  */
#define UART_RXDATA         REG32(UART_BASE + 0x08)   /* R  [7:0], read pops   */

#define UART_STATUS_TX_BUSY      (1u << 0)  /* transmitter busy                    */
#define UART_STATUS_RX_VALID     (1u << 1)  /* RX_DATA holds a byte (16-deep FIFO) */
#define UART_STATUS_RX_OVERRUN   (1u << 2)  /* W1C: byte lost, RX FIFO was full    */
#define UART_STATUS_RX_FRAME_ERR (1u << 3)  /* W1C: byte lost, bad stop bit        */

/* ---- VGA text console (80 x 30, 8x16 font, 640x480) --------------------- */
#define VGA_BASE            0x10003000u
#define VGA_COLS            80
#define VGA_ROWS            30
#define VGA_TEXT            ((volatile uint8_t  *)VGA_BASE)  /* [row*80+col] */
#define VGA_TEXT32          ((volatile uint32_t *)VGA_BASE)  /* 4 cells/word */
#define VGA_CTRL            REG32(VGA_BASE + 0xF00)   /* R/W */
#define VGA_CURSOR_X        REG32(VGA_BASE + 0xF04)   /* R/W [6:0] column */
#define VGA_CURSOR_Y        REG32(VGA_BASE + 0xF08)   /* R/W [4:0] row    */
#define VGA_FG_COLOR        REG32(VGA_BASE + 0xF0C)   /* R/W [11:0] RGB   */
#define VGA_BG_COLOR        REG32(VGA_BASE + 0xF10)   /* R/W [11:0] RGB   */

#define VGA_CTRL_CURSOR_EN      (1u << 0)
#define VGA_CTRL_CURSOR_BLINK   (1u << 1)
#define VGA_RGB(r, g, b)        ((((r) & 0xFu) << 8) | (((g) & 0xFu) << 4) | ((b) & 0xFu))

/* ---- PS/2 keyboard (receive only, scan code set 2) ---------------------- */
#define PS2_BASE            0x10004000u
#define PS2_RXDATA          REG32(PS2_BASE + 0x00)    /* R [7:0], read pops */
#define PS2_STATUS          REG32(PS2_BASE + 0x04)    /* R / W1C (error bits) */

#define PS2_STATUS_RX_VALID     (1u << 0)   /* RX_DATA holds a byte (16-deep FIFO) */
#define PS2_STATUS_RX_OVERRUN   (1u << 1)   /* W1C: byte lost, FIFO was full      */
#define PS2_STATUS_RX_ERROR     (1u << 2)   /* W1C: frame dropped (parity etc.)   */

#endif /* WHEEL_H */
