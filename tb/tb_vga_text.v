`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// Self-checking testbench for vga_text (80x30 text console, 640x480 VGA).
//
// A reference model (text array + the font ROM contents) predicts the colour,
// HS and VS of EVERY pixel; the DUT output is compared on every pixel for
// four full frames:
//   frame A/B : cursor enabled + blinking (BLINK_BIT=0 -> toggles each frame)
//               -> the cursor underscore (16 px) shows in exactly one of them
//   frame C   : blink disabled -> cursor steady (16 px)
//   frame D   : cursor disabled -> 0 cursor px; new colours
// Also: CPU byte / word writes, readback of text RAM and registers, blanking
// outside the active area, and sync pulses aligned with the pixel data.
// -----------------------------------------------------------------------------
module tb_vga_text;

    localparam BASE = 32'h1000_3000;
    localparam CTRL = BASE + 32'hF00, CURX = BASE + 32'hF04, CURY = BASE + 32'hF08,
               FG   = BASE + 32'hF0C, BG   = BASE + 32'hF10;

    reg clk = 0, resetn = 0;
    always #5 clk = ~clk;

    reg         valid = 0;
    reg  [31:0] addr = 0, wdata = 0;
    reg  [3:0]  wstrb = 0;
    wire        ready;
    wire [31:0] rdata;
    wire [3:0]  vga_r, vga_g, vga_b;
    wire        vga_hs, vga_vs;

    integer errors = 0, checks = 0;

    vga_text #(.BLINK_BIT(0)) dut (
        .clk(clk), .resetn(resetn), .valid(valid), .addr(addr), .wdata(wdata),
        .wstrb(wstrb), .ready(ready), .rdata(rdata),
        .vga_r(vga_r), .vga_g(vga_g), .vga_b(vga_b), .vga_hs(vga_hs), .vga_vs(vga_vs));

    `include "bus_master.vh"

    // ------------------------------------------------------------ model
    reg [7:0]  model [0:2399];
    reg [11:0] m_fg = 12'hFFF, m_bg = 12'h000;
    reg [1:0]  m_ctrl = 2'b11;
    reg [6:0]  m_cx = 0;
    reg [4:0]  m_cy = 0;
    integer    i;

    task put_char(input integer row, input integer col, input [7:0] ch);
        begin
            xfer(BASE + row * 80 + col, {4{ch}}, 4'b0001 << ((row * 80 + col) % 4));
            model[row * 80 + col] = ch;
        end
    endtask

    task put_str(input integer row, input integer col, input [8*16-1:0] s, input integer len);
        integer k;
        begin
            for (k = 0; k < len; k = k + 1) put_char(row, col + k, s[8*(len-1-k) +: 8]);
        end
    endtask

    // ------------------------------------------------- pixel checker
    reg        checking = 0, have = 0;
    reg  [9:0] px, py;
    reg  [7:0] pf;
    integer    mism = 0, n_cursor = 0, n_checked = 0;

    reg        act, on, cur, exp_hs, exp_vs;
    reg  [7:0] ch, bits;
    reg [11:0] exp_rgb;
    integer    c_col, c_row;

    always @(posedge clk) if (dut.pixel_tick) begin
        if (checking && have) begin
            act    = (px < 640) && (py < 480);
            exp_hs = !(px >= 656 && px < 752);
            exp_vs = !(py >= 490 && py < 492);
            cur    = 0;
            if (!act) exp_rgb = 12'h000;
            else begin
                c_col = px / 8;
                c_row = py / 16;
                ch    = model[c_row * 80 + c_col];
                bits  = dut.u_font.rom[{ch[6:0], py[3:0]}];
                on    = bits[7 - px[2:0]];
                cur   = m_ctrl[0] && (!m_ctrl[1] || pf[0]) && c_col == m_cx &&
                        c_row == m_cy && py[3:0] >= 14;
                exp_rgb = (on || cur) ? m_fg : m_bg;
            end
            if (cur) n_cursor = n_cursor + 1;
            n_checked = n_checked + 1;
            if ({vga_r, vga_g, vga_b} !== exp_rgb || vga_hs !== exp_hs || vga_vs !== exp_vs) begin
                mism = mism + 1;
                if (mism <= 10)
                    $display("FAIL: pixel (%0d,%0d) rgb=%h hs=%b vs=%b, expected rgb=%h hs=%b vs=%b",
                             px, py, {vga_r, vga_g, vga_b}, vga_hs, vga_vs, exp_rgb, exp_hs, exp_vs);
            end
        end
        // pixel whose result the DUT latches on this edge
        px = dut.x; py = dut.y; pf = dut.frame_cnt; have = 1;
    end

    // wait for the start of a frame (counters at 0,0)
    task wait_frame_start;
        begin
            @(posedge clk);
            while (!(dut.x == 0 && dut.y == 0 && dut.pixel_tick)) @(posedge clk);
            @(posedge clk);
        end
    endtask

    // vertical blanking: safe time to change state without racing the scan
    task wait_vblank;
        begin
            while (dut.y != 10'd485) @(posedge clk);
        end
    endtask

    // Check one whole frame. back_to_back = 1 continues straight from the frame
    // start where the previous call ended (consecutive frames).
    task frame(input [8*24-1:0] name, input integer exp_cursor_px, input back_to_back);
        begin
            n_cursor = 0;
            mism = 0;
            if (!back_to_back) wait_frame_start;
            checking = 1;
            wait_frame_start;
            checking = 0;
            checks = checks + 2;
            if (mism != 0) begin
                errors = errors + 1;
                $display("FAIL: %0s: %0d pixel mismatches", name, mism);
            end
            if (exp_cursor_px >= 0 && n_cursor != exp_cursor_px) begin
                errors = errors + 1;
                $display("FAIL: %0s: %0d cursor pixels, expected %0d", name, n_cursor, exp_cursor_px);
            end
            $display("INFO: %0s: %0d pixels checked, %0d cursor px", name, n_checked, n_cursor);
            n_checked = 0;
        end
    endtask

    integer na, nb;

    initial begin
        for (i = 0; i < 2400; i = i + 1) model[i] = 8'h20;
        bus_timeout = 10;
        repeat (5) @(posedge clk);
        resetn = 1;
        repeat (5) @(posedge clk);

        // ---- register reset values ----
        rd_check(CTRL, 32'h3);
        rd_check(FG,   32'hFFF);
        rd_check(BG,   32'h000);
        rd_check(BASE + 0, 32'h2020_2020);       // buffer starts as spaces

        // ---- text: byte writes, word write, readback ----
        put_str(0, 0, "Hello, WHEEL!", 13);
        put_str(12, 33, "0123456789 {}|~", 15);
        put_str(29, 70, "bottom", 6);
        xfer(BASE + 2396, "ZYXW", 4'hF);         // row 29, cols 76..79 = W X Y Z
        model[2396] = "W"; model[2397] = "X"; model[2398] = "Y"; model[2399] = "Z";
        put_char(15, 79, "@");                   // last column
        rd_check(BASE + 0, "lleH");               // little-endian word "Hell"
        rd_check(BASE + 2396, "ZYXW");

        // ---- registers ----
        wr(FG, 32'hF80);   m_fg = 12'hF80;       // orange on dark blue
        wr(BG, 32'h013);   m_bg = 12'h013;
        wr(CURX, 32'd20);  m_cx = 20;            // cursor on a blank cell
        wr(CURY, 32'd5);   m_cy = 5;
        rd_check(FG,   32'hF80);
        rd_check(BG,   32'h013);
        rd_check(CURX, 32'd20);
        rd_check(CURY, 32'd5);
        rd_check(BASE + 32'hF14, 32'h0);         // unused register

        // ---- frames A and B: blinking cursor ----
        frame("frame A (blink)", -1, 0);  na = n_cursor;
        frame("frame B (blink)", -1, 1);  nb = n_cursor;
        checks = checks + 1;
        if (!((na == 16 && nb == 0) || (na == 0 && nb == 16))) begin
            errors = errors + 1;
            $display("FAIL: blinking cursor px per frame = %0d, %0d (expected 16 and 0)", na, nb);
        end

        // ---- frame C: steady cursor ----
        wait_vblank;
        wr(CTRL, 32'b01);  m_ctrl = 2'b01;
        frame("frame C (steady)", 16, 0);

        // ---- frame D: cursor off, new colours, text changed ----
        wait_vblank;
        wr(CTRL, 32'b00);  m_ctrl = 2'b00;
        wr(FG, 32'h0F0);   m_fg = 12'h0F0;
        wr(BG, 32'h000);   m_bg = 12'h000;
        put_str(5, 18, "cursor off", 10);
        frame("frame D (no cursor)", 0, 0);

        if (errors == 0) $display("PASS: tb_vga_text (%0d checks)", checks);
        else             $display("FAIL: tb_vga_text (%0d errors / %0d checks)", errors, checks);
        $finish;
    end

endmodule
