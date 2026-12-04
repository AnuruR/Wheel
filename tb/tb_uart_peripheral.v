`timescale 1ns / 1ps
// Self-checking testbench for uart_peripheral (full-duplex memory-mapped UART).
//  1. Polled transmit of a string (software-style TX_BUSY polling).
//  2. Back-to-back writes with no polling: the bus must stall, not drop bytes.
//  3. Register map: STATUS bit, TXDATA reads 0, unused offsets read 0.
//  4. RX: RX_VALID set on reception, RX_DATA returns the byte and reading it
//     clears RX_VALID; FIFO preserves order; overflow sets RX_OVERRUN (W1C);
//     bad stop bit sets RX_FRAME_ERR (W1C); RX works while TX is active.
module tb_uart_peripheral;

    localparam CLKS_PER_BIT = 868;
    localparam UART_BIT_NS  = CLKS_PER_BIT * 10;
    localparam BASE = 32'h1000_2000;

    reg clk = 0, resetn = 0;
    always #5 clk = ~clk;

    reg         valid = 0;
    reg  [31:0] addr = 0, wdata = 0;
    reg  [3:0]  wstrb = 0;
    wire        ready;
    wire [31:0] rdata;
    wire        uart_line;
    reg         uart_drv_line = 1'b1;
    localparam  RX_DEPTH = 16;

    integer errors = 0, checks = 0, k;

    uart_peripheral #(.CLKS_PER_BIT(CLKS_PER_BIT)) dut (
        .clk(clk), .resetn(resetn), .valid(valid), .addr(addr), .wdata(wdata),
        .wstrb(wstrb), .ready(ready), .rdata(rdata), .uart_txd(uart_line),
        .uart_rxd(uart_drv_line));

    `include "bus_master.vh"
    `include "uart_monitor.vh"
    `include "uart_driver.vh"

    localparam ST_TX_BUSY = 1, ST_RX_VALID = 2, ST_OVR = 4, ST_FERR = 8;
    integer rx_k;

    reg [8*12-1:0] msg1 = "Hello WHEEL!";
    reg [8*4-1:0]  msg2 = "ABCD";

    task putc_polled(input [7:0] c);
        begin
            rd(BASE + 4);
            while (xfer_q[0]) rd(BASE + 4);
            wr(BASE + 0, {24'd0, c});
        end
    endtask

    initial begin
        bus_timeout = 20 * CLKS_PER_BIT;
        repeat (5) @(posedge clk);
        resetn = 1;
        repeat (2) @(posedge clk);

        rd_check(BASE + 4, 32'h0);              // idle: not busy
        expect32(uart_line, 1'b1, "line idle high");

        // 1. polled string
        for (k = 11; k >= 0; k = k - 1) begin
            putc_polled(msg1[8*k +: 8]);
            if (k == 11) rd_check(BASE + 4, 32'h1);   // busy right after a write
        end

        // 2. back-to-back writes, no polling -> stalls
        for (k = 3; k >= 0; k = k - 1) begin
            wr(BASE + 0, {24'd0, msg2[8*k +: 8]});
            if (k == 2) begin
                checks = checks + 1;
                if (wait_cycles < CLKS_PER_BIT) begin
                    errors = errors + 1;
                    $display("FAIL: write while busy did not stall (%0d)", wait_cycles);
                end
            end
        end

        // 3. register map
        rd_check(BASE + 0, 32'h0);
        rd_check(BASE + 8, 32'h0);      // RX_DATA with nothing received

        // drain
        rd(BASE + 4);
        while (xfer_q[0]) rd(BASE + 4);
        #(2 * UART_BIT_NS);

        checks = checks + 1;
        if (rx_count != 16) begin
            errors = errors + 1;
            $display("FAIL: received %0d bytes, expected 16", rx_count);
        end
        for (k = 0; k < 12; k = k + 1) begin
            checks = checks + 1;
            if (rx_buf[k] !== msg1[8*(11-k) +: 8]) begin
                errors = errors + 1;
                $display("FAIL: byte %0d = %h expected %h", k, rx_buf[k], msg1[8*(11-k) +: 8]);
            end
        end
        for (k = 0; k < 4; k = k + 1) begin
            checks = checks + 1;
            if (rx_buf[12+k] !== msg2[8*(3-k) +: 8]) begin
                errors = errors + 1;
                $display("FAIL: byte %0d = %h expected %h", 12+k, rx_buf[12+k], msg2[8*(3-k) +: 8]);
            end
        end

        // ------------------------------------------------------------ RX
        rd_check(BASE + 4, 32'h0);

        // single byte: RX_VALID sets, read returns byte, RX_VALID clears
        uart_send(8'h5A);
        #20000;
        rd_check(BASE + 4, ST_RX_VALID);
        rd_check(BASE + 8, 32'h5A);
        rd_check(BASE + 4, 32'h0);
        rd_check(BASE + 8, 32'h0);      // empty again reads 0

        // a write to RX_DATA must not consume a byte
        uart_send(8'hC3);
        #20000;
        wr(BASE + 8, 32'hFFFF_FFFF);
        rd_check(BASE + 4, ST_RX_VALID);
        rd_check(BASE + 8, 32'hC3);

        // FIFO order: 5 bytes received while software is not looking
        for (rx_k = 0; rx_k < 5; rx_k = rx_k + 1) uart_send(8'h30 + rx_k);
        #20000;
        for (rx_k = 0; rx_k < 5; rx_k = rx_k + 1) begin
            rd_check(BASE + 4, ST_RX_VALID);
            rd_check(BASE + 8, 8'h30 + rx_k);
        end
        rd_check(BASE + 4, 32'h0);

        // overrun: DEPTH + 2 bytes -> first DEPTH kept, overrun flagged
        for (rx_k = 0; rx_k < RX_DEPTH + 2; rx_k = rx_k + 1) uart_send(8'h40 + rx_k);
        #20000;
        rd_check(BASE + 4, ST_RX_VALID | ST_OVR);
        for (rx_k = 0; rx_k < RX_DEPTH; rx_k = rx_k + 1)
            rd_check(BASE + 8, 8'h40 + rx_k);
        rd_check(BASE + 4, ST_OVR);
        wr(BASE + 4, 32'h0);            // writing 0 does not clear
        rd_check(BASE + 4, ST_OVR);
        wr(BASE + 4, ST_OVR);           // W1C
        rd_check(BASE + 4, 32'h0);

        // framing error flag
        uart_send_frame(8'h99, 1'b0);
        #20000;
        rd_check(BASE + 4, ST_FERR);
        wr(BASE + 4, ST_FERR);
        rd_check(BASE + 4, 32'h0);

        // full duplex: receive while transmitting
        wr(BASE + 0, 32'h21);           // '!'
        uart_send(8'h7A);
        #20000;
        rd_check(BASE + 4, ST_RX_VALID);
        rd_check(BASE + 8, 32'h7A);
        #(UART_BIT_NS * 2);
        checks = checks + 1;
        if (rx_count != 17 || rx_buf[16] !== 8'h21) begin
            errors = errors + 1;
            $display("FAIL: TX during RX: rx_count=%0d last=%h", rx_count, rx_buf[rx_count-1]);
        end

        if (errors == 0) $display("PASS: tb_uart_peripheral (%0d checks)", checks);
        else             $display("FAIL: tb_uart_peripheral (%0d errors / %0d checks)", errors, checks);
        $finish;
    end

endmodule
