`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// WHEEL UART peripheral (base 0x1000_2000) - full-duplex, 115200 8N1
//
//   0x00  TXDATA   W     [7:0] byte to transmit (reads as 0)
//   0x04  STATUS   R/W1C bit0 TX_BUSY       (R)   transmitter busy
//                        bit1 RX_VALID      (R)   RX_DATA holds a received byte
//                        bit2 RX_OVERRUN    (W1C) byte lost: RX FIFO was full
//                        bit3 RX_FRAME_ERR  (W1C) byte lost: bad stop bit
//   0x08  RX_DATA  R     [7:0] oldest received byte. Reading it consumes the
//                        byte; RX_VALID clears once no bytes remain.
//                        Reads 0 when RX_VALID = 0.
//
// Received bytes are queued in an RX_FIFO_DEPTH-entry FIFO so that typing or
// pasting into the terminal while the CPU is busy printing is not lost.
//
// TX: software should poll TX_BUSY before writing TXDATA. As a backstop, a
// write to TXDATA while the transmitter is busy is stalled (mem_ready
// withheld) until it can be accepted, so no character is ever dropped.
// -----------------------------------------------------------------------------
module uart_peripheral #(
    parameter CLKS_PER_BIT  = 868,
    parameter RX_FIFO_DEPTH = 16            // power of two
) (
    input  wire        clk,
    input  wire        resetn,
    input  wire        valid,
    input  wire [31:0] addr,
    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,
    output reg         ready,
    output reg  [31:0] rdata,

    output wire        uart_txd,
    input  wire        uart_rxd
);

    localparam REG_TXDATA = 8'h00, REG_STATUS = 8'h04, REG_RXDATA = 8'h08;
    localparam FW = $clog2(RX_FIFO_DEPTH);

    wire [7:0] reg_off = addr[7:0];
    wire       access  = valid && !ready;
    wire       is_wr   = (wstrb != 4'b0000);

    // ------------------------------------------------------------------ TX
    reg        tx_start;
    reg  [7:0] tx_data;
    wire       tx_busy_core;
    wire       tx_busy  = tx_busy_core | tx_start;
    wire       tx_write = (reg_off == REG_TXDATA) && wstrb[0];

    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_tx (
        .clk(clk), .resetn(resetn), .start(tx_start), .data(tx_data),
        .tx(uart_txd), .busy(tx_busy_core));

    // ------------------------------------------------------------------ RX
    wire       rx_byte_valid, rx_frame_err;
    wire [7:0] rx_byte;

    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_rx (
        .clk(clk), .resetn(resetn), .rx(uart_rxd),
        .valid(rx_byte_valid), .data(rx_byte), .frame_err(rx_frame_err));

    reg  [7:0]  fifo [0:RX_FIFO_DEPTH-1];
    reg  [FW:0] wr_ptr, rd_ptr;                 // extra bit = wrap flag
    wire        fifo_empty = (wr_ptr == rd_ptr);
    wire        fifo_full  = (wr_ptr[FW-1:0] == rd_ptr[FW-1:0]) &&
                             (wr_ptr[FW] != rd_ptr[FW]);
    wire        rx_valid   = !fifo_empty;

    reg         rx_overrun, rx_ferr;

    wire        rx_pop  = access && !is_wr && (reg_off == REG_RXDATA) && rx_valid;
    wire        rx_push = rx_byte_valid && !fifo_full;

    always @(posedge clk) begin
        if (rx_push) fifo[wr_ptr[FW-1:0]] <= rx_byte;
    end

    // ------------------------------------------------------------ registers
    always @(posedge clk) begin
        if (!resetn) begin
            ready      <= 1'b0;
            rdata      <= 32'd0;
            tx_start   <= 1'b0;
            tx_data    <= 8'd0;
            wr_ptr     <= {(FW+1){1'b0}};
            rd_ptr     <= {(FW+1){1'b0}};
            rx_overrun <= 1'b0;
            rx_ferr    <= 1'b0;
        end else begin
            ready    <= 1'b0;
            tx_start <= 1'b0;

            if (rx_push) wr_ptr <= wr_ptr + 1'b1;
            if (rx_pop)  rd_ptr <= rd_ptr + 1'b1;

            // W1C clears first so a simultaneous new error event still sets
            if (access && is_wr && reg_off == REG_STATUS && wstrb[0]) begin
                if (wdata[2]) rx_overrun <= 1'b0;
                if (wdata[3]) rx_ferr    <= 1'b0;
            end
            if (rx_byte_valid && fifo_full) rx_overrun <= 1'b1;
            if (rx_frame_err)               rx_ferr    <= 1'b1;

            if (access && !(tx_write && tx_busy)) begin
                ready <= 1'b1;
                if (tx_write) begin
                    tx_data  <= wdata[7:0];
                    tx_start <= 1'b1;
                end
                case (reg_off)
                    REG_STATUS: rdata <= {28'd0, rx_ferr, rx_overrun, rx_valid, tx_busy};
                    REG_RXDATA: rdata <= rx_valid ? {24'd0, fifo[rd_ptr[FW-1:0]]} : 32'd0;
                    default:    rdata <= 32'd0;
                endcase
            end
        end
    end

endmodule
