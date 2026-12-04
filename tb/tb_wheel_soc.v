`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// SoC integration testbench: runs the hand-assembled payload sim/soc_dummy.hex
// on the real PicoRV32 inside wheel_soc and checks that the CPU
//   1. fetches from boot ROM and executes,
//   2. writes/reads RAM (word + byte store) and drives LED = 0x05A5 then 0x3CA5,
//   3. survives an unmapped load (bus does not hang, reads 0),
//      writes + reads back the VGA text buffer and reads PS/2 STATUS,
//   4. enters the switch->LED mirror loop (LEDs follow SW changes),
//   5. never traps.
// -----------------------------------------------------------------------------
module tb_wheel_soc;

    reg clk = 0, resetn = 0;
    always #5 clk = ~clk;

    reg  [15:0] sw  = 16'h0000;
    reg  [4:0]  btn = 5'h00;
    wire [15:0] led;
    wire        uart_txd, trap;
    reg         uart_rxd = 1'b1;        // RX line idle
    wire [3:0]  vga_r, vga_g, vga_b;
    wire        vga_hs, vga_vs;

    integer errors = 0, checks = 0, cyc = 0, k;

    wheel_soc #(.ROM_INIT("sim/soc_dummy.hex")) dut (
        .clk(clk), .resetn(resetn), .sw(sw), .btn(btn), .led(led),
        .uart_txd(uart_txd), .uart_rxd(uart_rxd),
        .vga_r(vga_r), .vga_g(vga_g), .vga_b(vga_b), .vga_hs(vga_hs), .vga_vs(vga_vs),
        .ps2_clk(1'b1), .ps2_data(1'b1), .trap(trap));

    always @(posedge clk) cyc = cyc + 1;

    // ---- record the first distinct LED values the CPU writes ----
    reg [15:0] led_hist [0:7];
    integer    n_led = 0;
    reg [15:0] led_q = 16'h0000;
    always @(posedge clk) begin
        led_q <= led;
        if (resetn && led !== led_q && n_led < 8) begin
            led_hist[n_led] = led;
            n_led = n_led + 1;
        end
    end

    // ---- bus watchdog: count instruction fetches, catch stalls / traps ----
    integer n_fetch = 0, stall = 0;
    always @(posedge clk) if (resetn) begin
        if (dut.mem_valid && dut.mem_ready && dut.mem_instr) n_fetch = n_fetch + 1;
        if (dut.mem_valid && !dut.mem_ready) stall = stall + 1; else stall = 0;
        if (stall > 50) begin
            $display("FAIL: bus hung at addr %h", dut.mem_addr);
            $finish;
        end
        if (trap) begin
            $display("FAIL: CPU trapped at cycle %0d (addr %h)", cyc, dut.mem_addr);
            $finish;
        end
    end

    task wait_led(input [15:0] v, input integer max_cycles);
        integer n;
        begin
            n = 0;
            while (led !== v && n < max_cycles) begin
                @(posedge clk);
                n = n + 1;
            end
            checks = checks + 1;
            if (led !== v) begin
                errors = errors + 1;
                $display("FAIL: LED = %h, expected %h after %0d cycles", led, v, max_cycles);
            end
        end
    endtask

    reg [15:0] pat [0:4];

    initial begin
        pat[0] = 16'hBEEF; pat[1] = 16'h0001; pat[2] = 16'h8000;
        pat[3] = 16'hFFFF; pat[4] = 16'h1234;

        repeat (10) @(posedge clk);
        resetn = 1;

        // first two LED values written by the program
        wait_led(16'h3CA5, 500);
        checks = checks + 1;
        if (n_led < 2 || led_hist[0] !== 16'h05A5 || led_hist[1] !== 16'h3CA5) begin
            errors = errors + 1;
            $display("FAIL: LED sequence n=%0d [%h %h], expected [05a5 3ca5]",
                     n_led, led_hist[0], led_hist[1]);
        end
        $display("INFO: LED=05A5 -> 3CA5 reached at cycle %0d", cyc);

        // VGA write/readback and PS/2 status read went through the SoC mux
        checks = checks + 2;
        if (dut.u_vga.tram[0] !== 32'h0000_3CA5) begin
            errors = errors + 1;
            $display("FAIL: VGA text word 0 = %h, expected 00003ca5", dut.u_vga.tram[0]);
        end
        if (dut.u_ram.mem[1] !== 32'h0000_3CA5) begin
            errors = errors + 1;
            $display("FAIL: RAM[1] = %h (VGA readback + PS/2 status), expected 00003ca5", dut.u_ram.mem[1]);
        end

        // mirror loop: SW=0 at this point, so LED must go to 0
        wait_led(16'h0000, 200);

        for (k = 0; k < 5; k = k + 1) begin
            sw = pat[k];
            wait_led(pat[k], 200);
        end

        checks = checks + 1;
        if (uart_txd !== 1'b1) begin
            errors = errors + 1;
            $display("FAIL: UART TX not idle");
        end

        $display("INFO: %0d instruction fetches in %0d cycles", n_fetch, cyc);
        if (errors == 0) $display("PASS: tb_wheel_soc (%0d checks)", checks);
        else             $display("FAIL: tb_wheel_soc (%0d errors / %0d checks)", errors, checks);
        $finish;
    end

    initial begin
        #1_000_000;
        $display("FAIL: global timeout");
        $finish;
    end

endmodule
