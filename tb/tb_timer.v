`timescale 1ns / 1ps
// Self-checking testbench for timer.
module tb_timer;

    localparam BASE = 32'h1000_1000;
    localparam COUNT = BASE + 0, COMPARE = BASE + 4, CTRL = BASE + 8, STATUS = BASE + 12;

    reg clk = 0, resetn = 0;
    always #5 clk = ~clk;

    reg         valid = 0;
    reg  [31:0] addr = 0, wdata = 0;
    reg  [3:0]  wstrb = 0;
    wire        ready;
    wire [31:0] rdata;
    wire        irq;

    integer errors = 0, checks = 0;
    reg [31:0] t0, t1;
    integer cyc = 0, last_match = 0, period = 0, n_matches = 0;

    timer dut (
        .clk(clk), .resetn(resetn), .valid(valid), .addr(addr), .wdata(wdata),
        .wstrb(wstrb), .ready(ready), .rdata(rdata), .irq(irq));

    `include "bus_master.vh"

    // Measure the distance between successive MATCH set events
    always @(posedge clk) begin
        cyc = cyc + 1;
        if (dut.en && dut.count == dut.compare) begin
            if (n_matches > 0) period = cyc - last_match;
            last_match = cyc;
            n_matches  = n_matches + 1;
        end
    end

    initial begin
        repeat (4) @(posedge clk);
        resetn = 1;
        @(posedge clk);

        // reset values
        rd_check(COUNT,   32'h0);
        rd_check(COMPARE, 32'hFFFF_FFFF);
        rd_check(CTRL,    32'h0);
        rd_check(STATUS,  32'h0);

        // disabled: does not count
        repeat (20) @(posedge clk);
        rd_check(COUNT, 32'h0);

        // enabled: counts one per clock. Back-to-back reads in this bus model
        // are sampled exactly 2 clocks apart (2-cycle access, no idle cycle).
        wr(CTRL, 32'h1);
        rd(COUNT); t0 = xfer_q;
        rd(COUNT); t1 = xfer_q;
        expect32(t1 - t0, 32'd2, "count delta between reads");

        // write COUNT, then it continues from there
        wr(COUNT, 32'h1000);
        rd(COUNT);
        expect32(xfer_q, 32'h1001, "count after write");

        // byte strobe write to COUNT (top byte only)
        wr(CTRL, 32'h0);                // stop
        wr(COUNT, 32'h0000_0000);
        xfer(COUNT, 32'hAB00_0000, 4'b1000);
        rd_check(COUNT, 32'hAB00_0000);

        // compare match, no auto-reload
        wr(COUNT,   32'h0);
        wr(COMPARE, 32'd50);
        wr(STATUS,  32'h1);
        wr(CTRL,    32'b011);            // EN | IRQ_EN
        rd_check(STATUS, 32'h0);
        expect32(irq, 1'b0, "irq low before match");
        repeat (60) @(posedge clk);
        rd_check(STATUS, 32'h1);
        expect32(irq, 1'b1, "irq high after match");
        rd(COUNT);
        checks = checks + 1;
        if (xfer_q <= 32'd50) begin
            errors = errors + 1;
            $display("FAIL: count should run past compare w/o auto-reload (%0d)", xfer_q);
        end
        // W1C: writing 0 does nothing, writing 1 clears
        wr(STATUS, 32'h0);
        rd_check(STATUS, 32'h1);
        wr(STATUS, 32'h1);
        rd_check(STATUS, 32'h0);
        expect32(irq, 1'b0, "irq low after W1C");

        // IRQ_EN gates irq but not the flag
        wr(CTRL, 32'h0);
        wr(COUNT, 32'd45);
        wr(CTRL, 32'b001);               // EN only
        repeat (20) @(posedge clk);
        rd_check(STATUS, 32'h1);
        expect32(irq, 1'b0, "irq masked by IRQ_EN=0");
        wr(STATUS, 32'h1);

        // auto-reload: period must be COMPARE + 1 clocks
        wr(CTRL, 32'h0);
        wr(COUNT, 32'h0);
        wr(COMPARE, 32'd99);
        n_matches = 0;
        wr(CTRL, 32'b101);               // EN | AUTO_RELOAD
        repeat (450) @(posedge clk);
        checks = checks + 1;
        if (n_matches < 4 || period != 100) begin
            errors = errors + 1;
            $display("FAIL: auto-reload matches=%0d period=%0d (expected period 100)",
                     n_matches, period);
        end
        rd(COUNT);
        checks = checks + 1;
        if (xfer_q > 32'd99) begin
            errors = errors + 1;
            $display("FAIL: auto-reload count %0d exceeded compare", xfer_q);
        end
        rd_check(CTRL, 32'b101);
        rd_check(BASE + 32'h10, 32'h0);  // unused

        if (errors == 0) $display("PASS: tb_timer (%0d checks)", checks);
        else             $display("FAIL: tb_timer (%0d errors / %0d checks)", errors, checks);
        $finish;
    end

endmodule
