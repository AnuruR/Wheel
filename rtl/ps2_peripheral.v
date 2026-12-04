`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// WHEEL PS/2 keyboard peripheral (base 0x1000_4000) - receive only
//
//   0x00  RX_DATA  R      [7:0] oldest received scancode byte. Reading it
//                         consumes the byte; RX_VALID clears once no bytes
//                         remain. Reads 0 when RX_VALID = 0.
//   0x04  STATUS   R/W1C  bit0 RX_VALID   (R)   a scancode byte is waiting
//                         bit1 RX_OVERRUN (W1C) byte lost: FIFO was full
//                         bit2 RX_ERROR   (W1C) frame dropped (parity /
//                                               start / stop / timeout)
//
// Bytes are queued in an RX_FIFO_DEPTH-entry FIFO, so multi-byte sequences
// (e.g. E0 F0 74) are not lost while the CPU is busy (e.g. scrolling).
// -----------------------------------------------------------------------------
module ps2_peripheral #(
    parameter RX_FIFO_DEPTH  = 16,          // power of two
    parameter FILTER_CYCLES  = 100,
    parameter TIMEOUT_CYCLES = 25000
) (
    input  wire        clk,
    input  wire        resetn,
    input  wire        valid,
    input  wire [31:0] addr,
    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,
    output reg         ready,
    output reg  [31:0] rdata,

    input  wire        ps2_clk,
    input  wire        ps2_data
);

    localparam REG_RXDATA = 8'h00, REG_STATUS = 8'h04;
    localparam FW = $clog2(RX_FIFO_DEPTH);

    wire [7:0] reg_off = addr[7:0];
    wire       access  = valid && !ready;
    wire       is_wr   = (wstrb != 4'b0000);

    // ---- receiver ----
    wire       rx_valid_pulse, rx_error_pulse;
    wire [7:0] rx_byte;

    ps2_rx #(.FILTER_CYCLES(FILTER_CYCLES), .TIMEOUT_CYCLES(TIMEOUT_CYCLES)) u_rx (
        .clk(clk), .resetn(resetn), .ps2_clk(ps2_clk), .ps2_data(ps2_data),
        .valid(rx_valid_pulse), .data(rx_byte), .error(rx_error_pulse));

    // ---- FIFO ----
    reg  [7:0]  fifo [0:RX_FIFO_DEPTH-1];
    reg  [FW:0] wr_ptr, rd_ptr;
    wire        fifo_empty = (wr_ptr == rd_ptr);
    wire        fifo_full  = (wr_ptr[FW-1:0] == rd_ptr[FW-1:0]) &&
                             (wr_ptr[FW] != rd_ptr[FW]);
    wire        rx_valid   = !fifo_empty;

    wire rx_push = rx_valid_pulse && !fifo_full;
    wire rx_pop  = access && !is_wr && (reg_off == REG_RXDATA) && rx_valid;

    always @(posedge clk) begin
        if (rx_push) fifo[wr_ptr[FW-1:0]] <= rx_byte;
    end

    reg rx_overrun, rx_error;

    always @(posedge clk) begin
        if (!resetn) begin
            ready      <= 1'b0;
            rdata      <= 32'd0;
            wr_ptr     <= {(FW+1){1'b0}};
            rd_ptr     <= {(FW+1){1'b0}};
            rx_overrun <= 1'b0;
            rx_error   <= 1'b0;
        end else begin
            ready <= access;
            if (rx_push) wr_ptr <= wr_ptr + 1'b1;
            if (rx_pop)  rd_ptr <= rd_ptr + 1'b1;

            // W1C first, so a simultaneous new event still sets the flag
            if (access && is_wr && reg_off == REG_STATUS && wstrb[0]) begin
                if (wdata[1]) rx_overrun <= 1'b0;
                if (wdata[2]) rx_error   <= 1'b0;
            end
            if (rx_valid_pulse && fifo_full) rx_overrun <= 1'b1;
            if (rx_error_pulse)              rx_error   <= 1'b1;

            if (access) begin
                case (reg_off)
                    REG_RXDATA: rdata <= rx_valid ? {24'd0, fifo[rd_ptr[FW-1:0]]} : 32'd0;
                    REG_STATUS: rdata <= {29'd0, rx_error, rx_overrun, rx_valid};
                    default:    rdata <= 32'd0;
                endcase
            end
        end
    end

endmodule
