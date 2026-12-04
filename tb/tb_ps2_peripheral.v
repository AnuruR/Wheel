`timescale 1ns / 1ps
// Self-checking testbench for ps2_peripheral (memory-mapped PS/2 receiver).
//   * RX_VALID sets on a scancode, RX_DATA returns it, reading clears RX_VALID
//   * a write to RX_DATA does not consume a byte; empty RX_DATA reads 0
//   * a full key press/release sequence (1C F0 1C) is queued in order
//   * overflow: FIFO depth + 2 bytes -> first 16 kept, RX_OVERRUN (W1C)
//   * a parity error sets RX_ERROR (W1C) and queues nothing
module tb_ps2_peripheral;

    localparam BASE = 32'h1000_4000;
    localparam RXDATA = BASE + 0, STATUS = BASE + 4;
    localparam ST_VALID = 1, ST_OVR = 2, ST_ERR = 4;

    reg clk = 0, resetn = 0;
    always #5 clk = ~clk;

    reg         valid = 0;
    reg  [31:0] addr = 0, wdata = 0;
    reg  [3:0]  wstrb = 0;
    wire        ready;
    wire [31:0] rdata;
    reg         ps2_clk_line = 1'b1, ps2_data_line = 1'b1;

    integer errors = 0, checks = 0, k;

    ps2_peripheral dut (
        .clk(clk), .resetn(resetn), .valid(valid), .addr(addr), .wdata(wdata),
        .wstrb(wstrb), .ready(ready), .rdata(rdata),
        .ps2_clk(ps2_clk_line), .ps2_data(ps2_data_line));

    `include "bus_master.vh"
    `include "ps2_device.vh"

    initial begin
        repeat (10) @(posedge clk);
        resetn = 1;
        repeat (5) @(posedge clk);

        rd_check(STATUS, 32'h0);
        rd_check(RXDATA, 32'h0);

        // single byte
        ps2_send(8'h1C);
        rd_check(STATUS, ST_VALID);
        wr(RXDATA, 32'hFFFF_FFFF);              // must not pop
        rd_check(STATUS, ST_VALID);
        rd_check(RXDATA, 32'h1C);
        rd_check(STATUS, 32'h0);
        rd_check(RXDATA, 32'h0);

        // key press + release sequence, read afterwards
        ps2_tap(8'h32);                         // 'b'
        rd_check(RXDATA, 32'h32);
        rd_check(RXDATA, 32'hF0);
        rd_check(STATUS, ST_VALID);
        rd_check(RXDATA, 32'h32);
        rd_check(STATUS, 32'h0);

        // overrun
        ps2_bit_ns = 60000;                     // fastest legal rate
        for (k = 0; k < 18; k = k + 1) ps2_send(8'h10 + k);
        ps2_bit_ns = 80000;
        rd_check(STATUS, ST_VALID | ST_OVR);
        for (k = 0; k < 16; k = k + 1) rd_check(RXDATA, 8'h10 + k);
        rd_check(STATUS, ST_OVR);
        wr(STATUS, 32'h0);
        rd_check(STATUS, ST_OVR);
        wr(STATUS, ST_OVR);
        rd_check(STATUS, 32'h0);

        // parity error
        ps2_send_frame(8'h55, 1'b0, 1'b1);
        rd_check(STATUS, ST_ERR);
        wr(STATUS, ST_ERR);
        rd_check(STATUS, 32'h0);
        ps2_send(8'h5A);
        rd_check(STATUS, ST_VALID);
        rd_check(RXDATA, 32'h5A);

        rd_check(BASE + 8, 32'h0);              // unused offset

        if (errors == 0) $display("PASS: tb_ps2_peripheral (%0d checks)", checks);
        else             $display("FAIL: tb_ps2_peripheral (%0d errors / %0d checks)", errors, checks);
        $finish;
    end

endmodule
