`timescale 1ns / 1ps
// Self-checking testbench for gpio.
module tb_gpio;

    reg clk = 0, resetn = 0;
    always #5 clk = ~clk;

    reg         valid = 0;
    reg  [31:0] addr = 0, wdata = 0;
    reg  [3:0]  wstrb = 0;
    wire        ready;
    wire [31:0] rdata;

    reg  [15:0] sw  = 16'h0000;
    reg  [4:0]  btn = 5'h00;
    wire [15:0] led;

    integer errors = 0, checks = 0;

    gpio dut (
        .clk(clk), .resetn(resetn), .valid(valid), .addr(addr), .wdata(wdata),
        .wstrb(wstrb), .ready(ready), .rdata(rdata), .sw(sw), .btn(btn), .led(led));

    `include "bus_master.vh"

    localparam BASE = 32'h1000_0000;

    initial begin
        repeat (4) @(posedge clk);
        expect32(led, 16'h0000, "LED reset value");
        resetn = 1;
        @(posedge clk);

        // LED write / readback
        wr(BASE + 0, 32'h0000_A5C3);
        expect32(wait_cycles, 1, "GPIO one wait state");
        expect32(led, 16'hA5C3, "LED pins after write");
        rd_check(BASE + 0, 32'h0000_A5C3);

        // Byte strobes on LED
        xfer(BASE + 0, 32'h0000_FF00, 4'b0010);
        expect32(led, 16'hFFC3, "LED upper-byte strobe");
        xfer(BASE + 0, 32'h0000_0011, 4'b0001);
        expect32(led, 16'hFF11, "LED lower-byte strobe");
        // Upper 16 bits ignored
        wr(BASE + 0, 32'hFFFF_1234);
        rd_check(BASE + 0, 32'h0000_1234);

        // Switches (allow synchroniser latency)
        sw = 16'hBEEF;
        repeat (3) @(posedge clk);
        rd_check(BASE + 4, 32'h0000_BEEF);
        sw = 16'h0001;
        repeat (3) @(posedge clk);
        rd_check(BASE + 4, 32'h0000_0001);

        // Buttons
        btn = 5'b10101;
        repeat (3) @(posedge clk);
        rd_check(BASE + 8, 32'h0000_0015);
        btn = 5'b01010;
        repeat (3) @(posedge clk);
        rd_check(BASE + 8, 32'h0000_000A);

        // Writes to read-only / unused registers do nothing; unused reads 0
        wr(BASE + 4, 32'h0000_FFFF);
        wr(BASE + 8, 32'h0000_FFFF);
        rd_check(BASE + 0, 32'h0000_1234);
        rd_check(BASE + 4, 32'h0000_0001);
        rd_check(BASE + 32'h0C, 32'h0000_0000);
        rd_check(BASE + 32'hFC, 32'h0000_0000);

        // Reset clears LEDs
        resetn = 0;
        @(posedge clk); #1;
        expect32(led, 16'h0000, "LED cleared by reset");

        if (errors == 0) $display("PASS: tb_gpio (%0d checks)", checks);
        else             $display("FAIL: tb_gpio (%0d errors / %0d checks)", errors, checks);
        $finish;
    end

endmodule
