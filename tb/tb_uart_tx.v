`timescale 1ns / 1ps
// Self-checking testbench for uart_tx at the real 115200-baud setting.
// Checks every transmitted byte with an independent receiver model, and checks
// exact bit timing: each frame's start-bit falling edge to busy deassertion
// must be exactly 10 * CLKS_PER_BIT clocks, and every line transition must
// land on a bit boundary.
module tb_uart_tx;

    localparam CLKS_PER_BIT = 868;
    localparam UART_BIT_NS  = CLKS_PER_BIT * 10;

    reg clk = 0, resetn = 0;
    always #5 clk = ~clk;

    reg        start = 0;
    reg  [7:0] data = 0;
    wire       tx, busy;
    wire       uart_line = tx;

    integer errors = 0, checks = 0;

    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) dut (
        .clk(clk), .resetn(resetn), .start(start), .data(data), .tx(tx), .busy(busy));

    `include "uart_monitor.vh"

    // --- timing checker -----------------------------------------------------
    integer cyc = 0, frame_start = 0, k;
    reg tx_q = 1, busy_q = 0;
    always @(posedge clk) begin
        cyc = cyc + 1;
        tx_q   <= tx;
        busy_q <= busy;
        if (busy && !busy_q) frame_start = cyc;       // start bit driven this edge
        if (busy_q && tx !== tx_q && ((cyc - frame_start) % CLKS_PER_BIT) != 0) begin
            errors = errors + 1;
            $display("FAIL: tx edge off bit boundary (offset %0d)", cyc - frame_start);
        end
        if (!busy && busy_q) begin
            checks = checks + 1;
            if (cyc - frame_start != 10 * CLKS_PER_BIT) begin
                errors = errors + 1;
                $display("FAIL: frame length %0d clocks, expected %0d",
                         cyc - frame_start, 10 * CLKS_PER_BIT);
            end
        end
    end

    reg [7:0] pattern [0:5];

    task send(input [7:0] b);
        begin
            while (busy) @(posedge clk);
            #1 start = 1; data = b;
            @(posedge clk);
            #1 start = 0; data = 8'hxx;
            // busy must assert right after the start pulse
            checks = checks + 1;
            if (!busy) begin
                errors = errors + 1;
                $display("FAIL: busy not asserted after start");
            end
        end
    endtask

    initial begin
        pattern[0] = 8'h55; pattern[1] = 8'h00; pattern[2] = 8'hFF;
        pattern[3] = 8'hA5; pattern[4] = 8'h4E; pattern[5] = 8'h80;

        repeat (5) @(posedge clk);
        checks = checks + 1;
        if (tx !== 1'b1) begin errors = errors + 1; $display("FAIL: tx not idle-high"); end
        resetn = 1;
        repeat (5) @(posedge clk);

        for (k = 0; k < 6; k = k + 1) send(pattern[k]);
        while (busy) @(posedge clk);
        #(UART_BIT_NS);

        // start pulse while busy must be ignored
        send(8'h3C);
        repeat (100) @(posedge clk);
        #1 start = 1; data = 8'hC3;
        @(posedge clk);
        #1 start = 0;
        while (busy) @(posedge clk);
        #(2 * UART_BIT_NS);

        checks = checks + 1;
        if (rx_count != 7) begin
            errors = errors + 1;
            $display("FAIL: received %0d bytes, expected 7", rx_count);
        end
        for (k = 0; k < 6; k = k + 1) begin
            checks = checks + 1;
            if (rx_buf[k] !== pattern[k]) begin
                errors = errors + 1;
                $display("FAIL: byte %0d = %h expected %h", k, rx_buf[k], pattern[k]);
            end
        end
        checks = checks + 1;
        if (rx_buf[6] !== 8'h3C) begin
            errors = errors + 1;
            $display("FAIL: byte 6 = %h expected 3c", rx_buf[6]);
        end

        if (errors == 0) $display("PASS: tb_uart_tx (%0d checks)", checks);
        else             $display("FAIL: tb_uart_tx (%0d errors / %0d checks)", errors, checks);
        $finish;
    end

endmodule
