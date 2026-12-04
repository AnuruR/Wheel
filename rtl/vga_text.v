`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// WHEEL VGA text console (base 0x1000_3000, 4 KB window) - 80x30 characters
// of 8x16 pixels on a 640x480 @ 60 Hz display, 12-bit RGB (Nexys A7 VGA DAC).
//
//   0x000-0x95F  TEXT      R/W  character codes, one byte per cell,
//                               cell address = row * 80 + col (byte lanes OK)
//   0xF00        CTRL      R/W  bit0 CURSOR_EN, bit1 CURSOR_BLINK (reset: 11)
//   0xF04        CURSOR_X  R/W  [6:0] cursor column (0-79)
//   0xF08        CURSOR_Y  R/W  [4:0] cursor row    (0-29)
//   0xF0C        FG_COLOR  R/W  [11:0] {R,G,B} foreground (reset 0xFFF)
//   0xF10        BG_COLOR  R/W  [11:0] {R,G,B} background (reset 0x000)
//
// The cursor is an underscore on the bottom two scan lines of its cell; with
// CURSOR_BLINK it toggles every 2^BLINK_BIT frames (~0.27 s at BLINK_BIT=4).
//
// Text buffer: 1024 x 32-bit dual-port Block RAM (port A = CPU with byte
// enables, port B = video read). Only 2400 bytes are displayed.
//
// Video pipeline: everything runs on the 100 MHz clock; a pixel lasts 4 clocks
// (pixel_tick). After the timing counters move to a new pixel, the text RAM
// (1 clk) and font ROM (1 clk) lookups complete well before the next tick,
// where RGB, HS and VS are registered together -> 1 pixel latency, no skew.
// -----------------------------------------------------------------------------
module vga_text #(
    parameter BLINK_BIT = 4
) (
    input  wire        clk,
    input  wire        resetn,
    // PicoRV32 native slave
    input  wire        valid,
    input  wire [31:0] addr,
    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,
    output reg         ready,
    output wire [31:0] rdata,
    // VGA pins
    output reg  [3:0]  vga_r,
    output reg  [3:0]  vga_g,
    output reg  [3:0]  vga_b,
    output reg         vga_hs,
    output reg         vga_vs
);

    localparam REG_CTRL = 8'h00, REG_CURX = 8'h04, REG_CURY = 8'h08,
               REG_FG   = 8'h0C, REG_BG   = 8'h10;

    // ------------------------------------------------------------ timing
    wire       pixel_tick, hsync, vsync, active;
    wire [9:0] x, y;

    vga_timing u_timing (
        .clk(clk), .resetn(resetn), .pixel_tick(pixel_tick), .x(x), .y(y),
        .hsync(hsync), .vsync(vsync), .active_video(active));

    // ------------------------------------------------------- registers
    reg  [1:0]  ctrl;
    reg  [6:0]  cur_x;
    reg  [4:0]  cur_y;
    reg  [11:0] fg, bg;
    reg  [31:0] reg_q;
    reg         rd_is_reg;

    wire        access  = valid && !ready;
    wire        reg_sel = (addr[11:8] == 4'hF);
    wire [7:0]  reg_off = addr[7:0];

    always @(posedge clk) begin
        if (!resetn) begin
            ready     <= 1'b0;
            ctrl      <= 2'b11;
            cur_x     <= 7'd0;
            cur_y     <= 5'd0;
            fg        <= 12'hFFF;
            bg        <= 12'h000;
            reg_q     <= 32'd0;
            rd_is_reg <= 1'b0;
        end else begin
            ready <= access;
            if (access) begin
                rd_is_reg <= reg_sel;
                if (reg_sel && wstrb != 4'b0000) begin
                    case (reg_off)
                        REG_CTRL: if (wstrb[0]) ctrl  <= wdata[1:0];
                        REG_CURX: if (wstrb[0]) cur_x <= wdata[6:0];
                        REG_CURY: if (wstrb[0]) cur_y <= wdata[4:0];
                        REG_FG:   begin
                                      if (wstrb[0]) fg[7:0]  <= wdata[7:0];
                                      if (wstrb[1]) fg[11:8] <= wdata[11:8];
                                  end
                        REG_BG:   begin
                                      if (wstrb[0]) bg[7:0]  <= wdata[7:0];
                                      if (wstrb[1]) bg[11:8] <= wdata[11:8];
                                  end
                        default: ;
                    endcase
                end
                case (reg_off)
                    REG_CTRL: reg_q <= {30'd0, ctrl};
                    REG_CURX: reg_q <= {25'd0, cur_x};
                    REG_CURY: reg_q <= {27'd0, cur_y};
                    REG_FG:   reg_q <= {20'd0, fg};
                    REG_BG:   reg_q <= {20'd0, bg};
                    default:  reg_q <= 32'd0;
                endcase
            end
        end
    end

    // ----------------------------------------------------- text RAM
    reg  [31:0] tram [0:1023];
    reg  [31:0] ram_q, vram_q;
    integer i;

    initial begin
        for (i = 0; i < 1024; i = i + 1) tram[i] = 32'h2020_2020;   // spaces
    end

    // port A: CPU
    always @(posedge clk) begin
        for (i = 0; i < 4; i = i + 1)
            if (valid && !reg_sel && wstrb[i])
                tram[addr[11:2]][8*i +: 8] <= wdata[8*i +: 8];
        ram_q <= tram[addr[11:2]];
    end

    assign rdata = rd_is_reg ? reg_q : ram_q;

    // port B: video
    wire [6:0]  col  = x[9:3];
    wire [4:0]  row  = y[8:4];
    wire [11:0] cell_idx = {row, 6'd0} + {2'd0, row, 4'd0} + {5'd0, col};   // row*80 + col

    always @(posedge clk) vram_q <= tram[cell_idx[11:2]];

    wire [7:0] chr  = vram_q[8*cell_idx[1:0] +: 8];

    // ----------------------------------------------------- font ROM
    wire [7:0] font_q;
    font_rom u_font (.clk(clk), .addr({chr[6:0], y[3:0]}), .data(font_q));

    // ------------------------------------------------------ cursor
    reg [7:0] frame_cnt;
    always @(posedge clk) begin
        if (!resetn)                                  frame_cnt <= 8'd0;
        else if (pixel_tick && x == 10'd0 && y == 10'd0) frame_cnt <= frame_cnt + 1'b1;
    end

    wire blink_on  = !ctrl[1] || frame_cnt[BLINK_BIT];
    wire cursor_px = ctrl[0] && blink_on && (col == cur_x) && (row == cur_y) &&
                     (y[3:1] == 3'b111);                         // scan lines 14-15

    // ------------------------------------------------- output stage
    wire        pixel_on = font_q[3'd7 - x[2:0]] | cursor_px;
    wire [11:0] rgb      = !active ? 12'h000 : (pixel_on ? fg : bg);

    always @(posedge clk) begin
        if (!resetn) begin
            {vga_r, vga_g, vga_b} <= 12'h000;
            vga_hs <= 1'b1;
            vga_vs <= 1'b1;
        end else if (pixel_tick) begin
            {vga_r, vga_g, vga_b} <= rgb;
            vga_hs <= hsync;
            vga_vs <= vsync;
        end
    end

endmodule
