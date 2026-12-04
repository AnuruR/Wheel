`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// WHEEL PS/2 receiver (device -> host), e.g. keyboard scancodes.
//
// PS/2 frame, sampled on falling edges of PS2_CLK (10-16.7 kHz):
//   start(0) | d0 .. d7 (LSB first) | odd parity | stop(1)   = 11 bits
//
//  * PS2_CLK and PS2_DATA are asynchronous: two-flop synchronisers.
//  * The synchronised clock is de-glitched: it only changes after holding its
//    new level for FILTER_CYCLES (default 1 us), so short noise spikes on the
//    cable never count as edges.
//  * A falling edge of the filtered clock shifts in PS2_DATA.
//  * After 11 bits: start/stop/parity OK -> `valid` pulse with `data`;
//    otherwise an `error` pulse.
//  * If a frame stalls for TIMEOUT_CYCLES (default 250 us, > 2 bit times) the
//    partial frame is discarded with an `error` pulse, so the receiver can
//    never stay out of step with the keyboard.
// -----------------------------------------------------------------------------
module ps2_rx #(
    parameter FILTER_CYCLES  = 100,       // 1 us @ 100 MHz
    parameter TIMEOUT_CYCLES = 25000      // 250 us @ 100 MHz
) (
    input  wire       clk,
    input  wire       resetn,
    input  wire       ps2_clk,
    input  wire       ps2_data,
    output reg        valid,
    output reg  [7:0] data,
    output reg        error
);

    localparam FW = $clog2(FILTER_CYCLES + 1);
    localparam TW = $clog2(TIMEOUT_CYCLES + 1);

    // ---- synchronisers ----
    reg clk_meta = 1'b1, clk_sync = 1'b1;
    reg dat_meta = 1'b1, dat_sync = 1'b1;
    always @(posedge clk) begin
        clk_meta <= ps2_clk;  clk_sync <= clk_meta;
        dat_meta <= ps2_data; dat_sync <= dat_meta;
    end

    // ---- clock de-glitch filter + falling-edge detect ----
    reg [FW-1:0] filt_cnt;
    reg          clk_filt;
    reg          fall;
    always @(posedge clk) begin
        if (!resetn) begin
            filt_cnt <= {FW{1'b0}};
            clk_filt <= 1'b1;
            fall     <= 1'b0;
        end else begin
            fall <= 1'b0;
            if (clk_sync == clk_filt) begin
                filt_cnt <= {FW{1'b0}};
            end else if (filt_cnt == FILTER_CYCLES - 1) begin
                filt_cnt <= {FW{1'b0}};
                clk_filt <= clk_sync;
                fall     <= clk_filt & ~clk_sync;
            end else begin
                filt_cnt <= filt_cnt + 1'b1;
            end
        end
    end

    // ---- frame assembly ----
    reg [3:0]    bit_cnt;          // bits received so far in this frame
    reg [9:0]    shreg;            // start + data + parity (stop is checked live)
    reg [TW-1:0] idle_cnt;
    wire [10:0]  frame = {dat_sync, shreg};      // complete frame on the 11th edge

    always @(posedge clk) begin
        if (!resetn) begin
            bit_cnt  <= 4'd0;
            shreg    <= 10'd0;
            idle_cnt <= {TW{1'b0}};
            valid    <= 1'b0;
            error    <= 1'b0;
            data     <= 8'd0;
        end else begin
            valid <= 1'b0;
            error <= 1'b0;

            if (fall) begin
                idle_cnt <= {TW{1'b0}};
                if (bit_cnt == 4'd0 && dat_sync) begin
                    // not a start bit: stay idle (resynchronise)
                end else if (bit_cnt == 4'd10) begin
                    bit_cnt <= 4'd0;
                    if (frame[0] == 1'b0 && frame[10] == 1'b1 && (^frame[9:1]) == 1'b1) begin
                        data  <= frame[8:1];
                        valid <= 1'b1;
                    end else begin
                        error <= 1'b1;
                    end
                end else begin
                    shreg   <= {dat_sync, shreg[9:1]};
                    bit_cnt <= bit_cnt + 1'b1;
                end
            end else if (bit_cnt != 4'd0) begin
                if (idle_cnt == TIMEOUT_CYCLES - 1) begin
                    bit_cnt  <= 4'd0;          // stalled mid-frame: drop it
                    idle_cnt <= {TW{1'b0}};
                    error    <= 1'b1;
                end else begin
                    idle_cnt <= idle_cnt + 1'b1;
                end
            end
        end
    end

endmodule
