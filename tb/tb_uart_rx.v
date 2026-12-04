`timescale 1ns / 1ps
// Self-checking testbench for uart_rx (115200 baud @ 100 MHz).
//   1. All 256 byte values, back-to-back frames (1 stop bit), nominal baud
//   2. Sender baud error of -3 % and +3 % (well inside 8N1 tolerance)
//   3. Glitch rejection: short low pulses on an idle line produce nothing
//   4. Framing error: bad stop bit -> frame_err pulse, no valid, and a held
//      low line (BREAK) does not produce phantom bytes; recovery afterwards
module tb_uart_rx;

    localparam CLKS_PER_BIT = 868;

    reg clk = 0, resetn = 0;
    always #5 clk = ~clk;

    reg        uart_drv_line = 1'b1;
    wire       valid, frame_err;
    wire [7:0] data;

    integer errors = 0, checks = 0, k;

    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) dut (
        .clk(clk), .resetn(resetn), .rx(uart_drv_line),
        .valid(valid), .data(data), .frame_err(frame_err));

    `include "uart_driver.vh"

    // capture everything the receiver reports
    reg [7:0] got [0:1023];
    integer   n_got = 0, n_ferr = 0;
    always @(posedge clk) begin
        if (valid) begin got[n_got] = data; n_got = n_got + 1; end
        if (frame_err) n_ferr = n_ferr + 1;
    end

    task expect_count(input integer exp_bytes, input integer exp_ferr, input [8*32-1:0] what);
        begin
            checks = checks + 1;
            if (n_got != exp_bytes || n_ferr != exp_ferr) begin
                errors = errors + 1;
                $display("FAIL: %0s: bytes=%0d (exp %0d) frame_err=%0d (exp %0d)",
                         what, n_got, exp_bytes, n_ferr, exp_ferr);
            end
        end
    endtask

    task check_byte(input integer idx, input [7:0] exp);
        begin
            checks = checks + 1;
            if (got[idx] !== exp) begin
                errors = errors + 1;
                $display("FAIL: byte %0d = %h expected %h", idx, got[idx], exp);
            end
        end
    endtask

    initial begin
        repeat (5) @(posedge clk);
        resetn = 1;
        #20000;

        // 1. every byte value, back-to-back
        for (k = 0; k < 256; k = k + 1) uart_send(k[7:0]);
        #20000;
        expect_count(256, 0, "nominal baud");
        for (k = 0; k < 256; k = k + 1) check_byte(k, k[7:0]);

        // 2. baud-rate tolerance
        uart_drv_bit_ns = 8420;                 // sender 3 % fast
        uart_send(8'h55); uart_send(8'hAA); uart_send(8'h0F); uart_send(8'hF0);
        uart_drv_bit_ns = 8940;                 // sender 3 % slow
        uart_send(8'h55); uart_send(8'hAA); uart_send(8'h0F); uart_send(8'hF0);
        uart_drv_bit_ns = 8680;
        #20000;
        expect_count(264, 0, "baud tolerance");
        for (k = 0; k < 2; k = k + 1) begin
            check_byte(256 + 4*k + 0, 8'h55);
            check_byte(256 + 4*k + 1, 8'hAA);
            check_byte(256 + 4*k + 2, 8'h0F);
            check_byte(256 + 4*k + 3, 8'hF0);
        end

        // 3. glitches (1 us and 3 us lows; half a bit is 4.34 us)
        uart_drv_line = 0; #1000; uart_drv_line = 1; #20000;
        uart_drv_line = 0; #3000; uart_drv_line = 1; #20000;
        expect_count(264, 0, "glitch rejection");
        uart_send(8'h42);
        #20000;
        expect_count(265, 0, "byte after glitches");
        check_byte(264, 8'h42);

        // 4. framing error, then BREAK (line low for 5 frame times)
        uart_send_frame(8'hC3, 1'b0);
        #20000;
        expect_count(265, 1, "bad stop bit");
        uart_drv_line = 0;
        #(5 * 10 * 8680);
        uart_drv_line = 1;
        #(2 * 8680);
        checks = checks + 1;
        if (n_got != 265) begin
            errors = errors + 1;
            $display("FAIL: BREAK produced %0d phantom byte(s)", n_got - 265);
        end
        uart_send(8'h7E);
        #20000;
        checks = checks + 1;
        if (n_got != 266 || got[265] !== 8'h7E) begin
            errors = errors + 1;
            $display("FAIL: no recovery after BREAK (n=%0d last=%h)", n_got, got[n_got-1]);
        end

        if (errors == 0) $display("PASS: tb_uart_rx (%0d checks)", checks);
        else             $display("FAIL: tb_uart_rx (%0d errors / %0d checks)", errors, checks);
        $finish;
    end

endmodule
