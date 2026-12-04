`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// WHEEL VGA timing generator - 640x480 @ 60 Hz (industry-standard timing)
//
// Runs entirely in the 100 MHz system clock domain: no derived clock.
// `pixel_tick` is a one-cycle clock enable every 4 clocks (25.000 MHz; the
// nominal 25.175 MHz is within monitor tolerance -> 59.5 Hz frame rate).
// The counters advance only on pixel_tick.
//
//   Horizontal (pixels): 640 visible | 16 front | 96 sync | 48 back = 800
//   Vertical   (lines):  480 visible | 10 front |  2 sync | 33 back = 525
//   Both sync pulses are active low.
//
// x, y, hsync, vsync and active_video all describe the same (current) pixel
// and change together on the clock edge where pixel_tick is high.
// -----------------------------------------------------------------------------
module vga_timing (
    input  wire       clk,
    input  wire       resetn,
    output reg        pixel_tick,
    output reg  [9:0] x,
    output reg  [9:0] y,
    output wire       hsync,
    output wire       vsync,
    output wire       active_video
);

    localparam H_VISIBLE = 640, H_FRONT = 16, H_SYNC = 96, H_BACK = 48;
    localparam V_VISIBLE = 480, V_FRONT = 10, V_SYNC = 2,  V_BACK = 33;
    localparam H_TOTAL   = H_VISIBLE + H_FRONT + H_SYNC + H_BACK;   // 800
    localparam V_TOTAL   = V_VISIBLE + V_FRONT + V_SYNC + V_BACK;   // 525

    // ---- 25 MHz clock enable: high one cycle in four ----
    reg [1:0] div;
    always @(posedge clk) begin
        if (!resetn) begin
            div        <= 2'd0;
            pixel_tick <= 1'b0;
        end else begin
            div        <= div + 1'b1;
            pixel_tick <= (div == 2'd3);
        end
    end

    // ---- pixel / line counters ----
    always @(posedge clk) begin
        if (!resetn) begin
            x <= 10'd0;
            y <= 10'd0;
        end else if (pixel_tick) begin
            if (x == H_TOTAL - 1) begin
                x <= 10'd0;
                y <= (y == V_TOTAL - 1) ? 10'd0 : y + 1'b1;
            end else begin
                x <= x + 1'b1;
            end
        end
    end

    assign active_video = (x < H_VISIBLE) && (y < V_VISIBLE);
    assign hsync = ~((x >= H_VISIBLE + H_FRONT) && (x < H_VISIBLE + H_FRONT + H_SYNC));
    assign vsync = ~((y >= V_VISIBLE + V_FRONT) && (y < V_VISIBLE + V_FRONT + V_SYNC));

endmodule
