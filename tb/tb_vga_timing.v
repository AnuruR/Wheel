`timescale 1ns / 1ps
// Self-checking testbench for vga_timing (640x480 @ 60 Hz, 25 MHz tick).
// Runs a little over one full frame and checks:
//   * pixel_tick is a single-cycle pulse exactly every 4 clocks
//   * x counts 0..799, y counts 0..524, counters move only on pixel_tick
//   * hsync low exactly for x in [656,752)  (96 px), active low
//   * vsync low exactly for y in [490,492)  (2 lines), active low
//   * active_video exactly for x<640 && y<480 -> 640*480 active pixels/frame
//   * line period 3200 clocks (31.25 kHz), frame period 1,680,000 clocks
module tb_vga_timing;

    reg clk = 0, resetn = 0;
    always #5 clk = ~clk;

    wire       pixel_tick, hsync, vsync, active;
    wire [9:0] x, y;

    vga_timing dut (
        .clk(clk), .resetn(resetn), .pixel_tick(pixel_tick), .x(x), .y(y),
        .hsync(hsync), .vsync(vsync), .active_video(active));

    integer errors = 0, checks = 0;
    integer cyc = 0, last_tick = -1, n_active = 0;
    integer hs_fall = -1, hs_prev_fall = -1, vs_fall = -1, vs_prev_fall = -1;
    integer max_x = 0, max_y = 0;
    reg     hs_q = 1, vs_q = 1;
    reg [9:0] x_q = 0, y_q = 0;
    integer frame_no = 0;

    task fail(input [8*60-1:0] msg);
        begin
            errors = errors + 1;
            if (errors < 20) $display("FAIL: %0s (cyc %0d x=%0d y=%0d)", msg, cyc, x, y);
        end
    endtask

    always @(posedge clk) if (resetn) begin
        cyc = cyc + 1;

        // tick spacing
        if (pixel_tick) begin
            if (last_tick >= 0 && cyc - last_tick != 4) fail("pixel_tick spacing != 4");
            last_tick = cyc;
        end

        // counters only change on a tick edge, by the right amount
        if (x !== x_q || y !== y_q) begin
            if (!(cyc == last_tick + 1)) fail("counter moved without pixel_tick");
            if (!((x == x_q + 1 && y == y_q) ||
                  (x_q == 799 && x == 0 && (y == y_q + 1 || (y_q == 524 && y == 0)))))
                fail("bad counter step");
        end
        x_q <= x; y_q <= y;
        if (x > max_x) max_x = x;
        if (y > max_y) max_y = y;

        // sync / active decode
        if (hsync !== !(x >= 656 && x < 752)) fail("hsync window");
        if (vsync !== !(y >= 490 && y < 492)) fail("vsync window");
        if (active !== (x < 640 && y < 480)) fail("active window");

        // count active pixels over exactly one frame (the first full frame)
        if (pixel_tick && x == 0 && y == 0) frame_no = frame_no + 1;
        if (pixel_tick && frame_no == 1 && active) n_active = n_active + 1;

        // periods
        if (hs_q && !hsync) begin hs_prev_fall = hs_fall; hs_fall = cyc; end
        if (vs_q && !vsync) begin vs_prev_fall = vs_fall; vs_fall = cyc; end
        hs_q <= hsync; vs_q <= vsync;
    end

    initial begin
        repeat (5) @(posedge clk);
        resetn = 1;
        // one frame = 800*525*4 = 1,680,000 clocks; run ~2.1 frames
        repeat (3_550_000) @(posedge clk);

        checks = checks + 6;
        if (max_x != 799 || max_y != 524) begin
            errors = errors + 1;
            $display("FAIL: counter range x<=%0d y<=%0d (expected 799/524)", max_x, max_y);
        end
        if (hs_fall - hs_prev_fall != 3200) begin
            errors = errors + 1;
            $display("FAIL: line period %0d clocks, expected 3200", hs_fall - hs_prev_fall);
        end
        if (vs_prev_fall < 0 || vs_fall - vs_prev_fall != 1_680_000) begin
            errors = errors + 1;
            $display("FAIL: frame period %0d clocks, expected 1680000", vs_fall - vs_prev_fall);
        end
        if (n_active != 640 * 480) begin
            errors = errors + 1;
            $display("FAIL: %0d active pixels in a frame, expected %0d", n_active, 640 * 480);
        end

        if (errors == 0) $display("PASS: tb_vga_timing (%0d cycles checked)", cyc);
        else             $display("FAIL: tb_vga_timing (%0d errors)", errors);
        $finish;
    end

endmodule
