`timescale 1ns / 1ps
// Self-checking testbench for ps2_rx.
//   1. Typical scancode bytes at 12.5 kHz, then at the 10 kHz / 16.7 kHz
//      limits of the PS/2 spec
//   2. Parity error and bad stop bit -> error pulse, no valid
//   3. Clock glitches (200 ns spikes) while idle and mid-frame are filtered
//   4. A truncated frame followed by silence times out (error) and the next
//      frame is received correctly
module tb_ps2_rx;

    reg clk = 0, resetn = 0;
    always #5 clk = ~clk;

    reg        ps2_clk_line = 1'b1, ps2_data_line = 1'b1;
    wire       valid, error;
    wire [7:0] data;

    integer errors = 0, checks = 0, k;

    ps2_rx dut (
        .clk(clk), .resetn(resetn), .ps2_clk(ps2_clk_line), .ps2_data(ps2_data_line),
        .valid(valid), .data(data), .error(error));

    `include "ps2_device.vh"

    reg [7:0] got [0:255];
    integer   n_got = 0, n_err = 0;
    always @(posedge clk) begin
        if (valid) begin got[n_got] = data; n_got = n_got + 1; end
        if (error) n_err = n_err + 1;
    end

    task expect_counts(input integer nb, input integer ne, input [8*32-1:0] what);
        begin
            checks = checks + 1;
            if (n_got != nb || n_err != ne) begin
                errors = errors + 1;
                $display("FAIL: %0s: bytes=%0d (exp %0d) errors=%0d (exp %0d)",
                         what, n_got, nb, n_err, ne);
            end
        end
    endtask

    task expect_byte(input integer idx, input [7:0] exp);
        begin
            checks = checks + 1;
            if (got[idx] !== exp) begin
                errors = errors + 1;
                $display("FAIL: byte %0d = %h expected %h", idx, got[idx], exp);
            end
        end
    endtask

    reg [7:0] seq [0:7];

    initial begin
        // 'a' press/release, extended right-arrow press/release, 00, FF
        seq[0] = 8'h1C; seq[1] = 8'hF0; seq[2] = 8'h1C; seq[3] = 8'hE0;
        seq[4] = 8'h74; seq[5] = 8'h00; seq[6] = 8'hFF; seq[7] = 8'hAA;

        repeat (10) @(posedge clk);
        resetn = 1;
        #10000;

        // 1. normal traffic and rate limits
        for (k = 0; k < 8; k = k + 1) ps2_send(seq[k]);
        expect_counts(8, 0, "12.5 kHz traffic");
        for (k = 0; k < 8; k = k + 1) expect_byte(k, seq[k]);

        ps2_bit_ns = 100000;  ps2_send(8'h5A);      // 10 kHz
        ps2_bit_ns = 60000;   ps2_send(8'h66);      // 16.7 kHz
        ps2_bit_ns = 80000;
        expect_counts(10, 0, "rate limits");
        expect_byte(8, 8'h5A);
        expect_byte(9, 8'h66);

        // 2. errors
        ps2_send_frame(8'h29, 1'b0, 1'b1);          // bad parity
        expect_counts(10, 1, "parity error");
        ps2_send_frame(8'h29, 1'b1, 1'b0);          // bad stop bit
        ps2_data_line = 1'b1;
        #200000;
        expect_counts(10, 2, "stop-bit error");
        ps2_send(8'h29);
        expect_counts(11, 2, "recovery after errors");
        expect_byte(10, 8'h29);

        // 3. glitches: 200 ns low spikes while idle
        for (k = 0; k < 5; k = k + 1) begin
            ps2_clk_line = 1'b0; #200; ps2_clk_line = 1'b1; #20000;
        end
        // ...and a spike in the middle of a clock-high phase of a frame
        fork
            ps2_send(8'h3C);
            begin
                #(5 * 80000 + 70000);               // inside bit 5's high phase
                ps2_clk_line = 1'b0; #200; ps2_clk_line = 1'b1;
            end
        join
        expect_counts(12, 2, "glitch filtering");
        expect_byte(11, 8'h3C);

        // 4. truncated frame -> timeout -> clean resync
        begin : partial
            reg [10:0] f;
            f = {1'b1, ~^8'h77, 8'h77, 1'b0};
            for (k = 0; k < 5; k = k + 1) begin      // only 5 of 11 bits
                ps2_data_line = f[k];
                #20000 ps2_clk_line = 1'b0;
                #40000 ps2_clk_line = 1'b1;
                #20000;
            end
            ps2_data_line = 1'b1;
        end
        #1000000;                                    // 1 ms of silence
        expect_counts(12, 3, "timeout on truncated frame");
        ps2_send(8'h45);
        expect_counts(13, 3, "frame after timeout");
        expect_byte(12, 8'h45);

        if (errors == 0) $display("PASS: tb_ps2_rx (%0d checks)", checks);
        else             $display("FAIL: tb_ps2_rx (%0d errors / %0d checks)", errors, checks);
        $finish;
    end

endmodule
