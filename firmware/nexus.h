/*
 * nexus.h - NEXUS SoC memory map and peripheral register definitions
 *
 *   0x0000_0000  Boot ROM  (16 KB)
 *   0x0001_0000  RAM       (64 KB)
 *   0x1000_0000  GPIO
 *   0x1000_1000  Timer
 *   0x1000_2000  UART
 */
#ifndef NEXUS_H
#define NEXUS_H

#include <stdint.h>

#define NEXUS_CLK_HZ        100000000u
#define NEXUS_UART_BAUD     115200u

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

#endif /* NEXUS_H */
