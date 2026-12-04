`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// NEXUS UART transmitter - 8N1, LSB first.
// Default CLKS_PER_BIT = 868  ->  100 MHz / 868 = 115207 baud (+0.006 %).
//
// Pulse `start` for one cycle while `busy` is low to send `data`.
// `busy` is high from the cycle after `start` until the stop bit has finished.
// -----------------------------------------------------------------------------
module uart_tx #(
    parameter CLKS_PER_BIT = 868
) (
    input  wire       clk,
    input  wire       resetn,
    input  wire       start,
    input  wire [7:0] data,
    output reg        tx,
    output wire       busy
);

    localparam CW = $clog2(CLKS_PER_BIT);

    reg [CW-1:0] clk_cnt;
    reg [3:0]    bits_left;     // bits still to shift out after the current one
    reg [8:0]    shreg;         // {stop, data[7:0]}
    reg          active;

    assign busy = active;

    always @(posedge clk) begin
        if (!resetn) begin
            tx        <= 1'b1;
            active    <= 1'b0;
            clk_cnt   <= {CW{1'b0}};
            bits_left <= 4'd0;
            shreg     <= 9'h1FF;
        end else if (!active) begin
            tx <= 1'b1;
            if (start) begin
                tx        <= 1'b0;                  // start bit
                shreg     <= {1'b1, data};
                bits_left <= 4'd9;                  // 8 data + stop
                clk_cnt   <= CLKS_PER_BIT - 1;
                active    <= 1'b1;
            end
        end else if (clk_cnt != 0) begin
            clk_cnt <= clk_cnt - 1'b1;
        end else if (bits_left != 0) begin
            tx        <= shreg[0];
            shreg     <= {1'b1, shreg[8:1]};
            bits_left <= bits_left - 1'b1;
            clk_cnt   <= CLKS_PER_BIT - 1;
        end else begin
            active <= 1'b0;                         // stop bit complete
        end
    end

endmodule
