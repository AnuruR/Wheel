`timescale 1ns / 1ps
// UART receiver, 8N1. Samples each bit in the middle; 868 clocks = 115200 baud.
module uart_rx #(
    parameter CLKS_PER_BIT = 868
) (
    input  wire       clk,
    input  wire       resetn,
    input  wire       rx,
    output reg        valid,
    output reg  [7:0] data,
    output reg        frame_err
);

    localparam CW   = $clog2(CLKS_PER_BIT);
    localparam HALF = CLKS_PER_BIT / 2;

    localparam S_IDLE  = 3'd0,
               S_START = 3'd1,
               S_DATA  = 3'd2,
               S_STOP  = 3'd3,
               S_WAIT  = 3'd4;      // wait for line high after a framing error

    reg          rx_meta = 1'b1, rx_sync = 1'b1;
    reg [2:0]    state;
    reg [CW-1:0] clk_cnt;
    reg [2:0]    bit_idx;
    reg [7:0]    shreg;

    always @(posedge clk) begin
        rx_meta <= rx;
        rx_sync <= rx_meta;
    end

    always @(posedge clk) begin
        if (!resetn) begin
            state     <= S_IDLE;
            clk_cnt   <= {CW{1'b0}};
            bit_idx   <= 3'd0;
            shreg     <= 8'd0;
            data      <= 8'd0;
            valid     <= 1'b0;
            frame_err <= 1'b0;
        end else begin
            valid     <= 1'b0;
            frame_err <= 1'b0;

            case (state)
                S_IDLE: begin
                    if (!rx_sync) begin
                        clk_cnt <= HALF - 1;
                        state   <= S_START;
                    end
                end

                S_START: begin
                    if (clk_cnt != 0) begin
                        clk_cnt <= clk_cnt - 1'b1;
                    end else if (!rx_sync) begin        // still low mid-bit
                        clk_cnt <= CLKS_PER_BIT - 1;
                        bit_idx <= 3'd0;
                        state   <= S_DATA;
                    end else begin
                        state   <= S_IDLE;              // glitch
                    end
                end

                S_DATA: begin
                    if (clk_cnt != 0) begin
                        clk_cnt <= clk_cnt - 1'b1;
                    end else begin
                        shreg   <= {rx_sync, shreg[7:1]};
                        clk_cnt <= CLKS_PER_BIT - 1;
                        if (bit_idx == 3'd7) state <= S_STOP;
                        bit_idx <= bit_idx + 1'b1;
                    end
                end

                S_STOP: begin
                    if (clk_cnt != 0) begin
                        clk_cnt <= clk_cnt - 1'b1;
                    end else if (rx_sync) begin
                        data  <= shreg;
                        valid <= 1'b1;
                        state <= S_IDLE;                // re-arm mid stop bit
                    end else begin
                        frame_err <= 1'b1;
                        state     <= S_WAIT;
                    end
                end

                S_WAIT: begin
                    if (rx_sync) state <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
