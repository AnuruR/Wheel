`timescale 1ns / 1ps
// Self-checking testbench for boot_rom + bram_ram.
// A behavioural bus master mimics PicoRV32's native interface (hold valid
// until ready, sample rdata on the ready edge). Checks:
//   * ROM contents match the init file (sim/rom_test.hex: word i = A5A50000+i)
//   * ROM ignores writes
//   * RAM word writes / reads across the whole range
//   * RAM byte and half-word write strobes
//   * ready is a single-cycle pulse, one wait state after the request
module tb_memory;

    reg clk = 0, resetn = 0;
    always #5 clk = ~clk;

    reg         valid = 0;
    reg  [31:0] addr = 0, wdata = 0;
    reg  [3:0]  wstrb = 0;

    wire sel_rom = (addr[31:14] == 0);
    wire sel_ram = (addr[31:16] == 16'h0001);

    wire        rom_ready, ram_ready;
    wire [31:0] rom_rdata, ram_rdata;
    wire        ready = rom_ready | ram_ready;
    wire [31:0] rdata = sel_rom ? rom_rdata : ram_rdata;

    boot_rom #(.INIT_FILE("sim/rom_test.hex")) u_rom (
        .clk(clk), .resetn(resetn), .valid(valid & sel_rom), .addr(addr),
        .ready(rom_ready), .rdata(rom_rdata));

    bram_ram u_ram (
        .clk(clk), .resetn(resetn), .valid(valid & sel_ram), .addr(addr),
        .wdata(wdata), .wstrb(wstrb), .ready(ram_ready), .rdata(ram_rdata));

    integer errors = 0, checks = 0, i, wait_cycles;

    // PicoRV32-style transfer: raise valid, hold until ready is seen on a
    // clock edge, sample rdata on that edge, then drop valid.
    reg [31:0] xfer_q;
    task xfer(input [31:0] a, input [31:0] d, input [3:0] s);
        begin
            #1 valid = 1; addr = a; wdata = d; wstrb = s;
            wait_cycles = 0;
            @(posedge clk);
            while (!ready) begin
                wait_cycles = wait_cycles + 1;
                if (wait_cycles > 20) begin
                    $display("FAIL: bus timeout at %h", a);
                    $finish;
                end
                @(posedge clk);
            end
            xfer_q = rdata;
            #1 valid = 0; wstrb = 0;
        end
    endtask

    task wr(input [31:0] a, input [31:0] d, input [3:0] s);
        xfer(a, d, s);
    endtask

    task rd_check(input [31:0] a, input [31:0] exp);
        begin
            xfer(a, 0, 0);
            checks = checks + 1;
            if (xfer_q !== exp) begin
                errors = errors + 1;
                $display("FAIL: read %h = %h, expected %h", a, xfer_q, exp);
            end
        end
    endtask

    // ready must never be high for two consecutive cycles
    reg ready_q = 0;
    always @(posedge clk) begin
        ready_q <= ready;
        if (ready && ready_q) begin
            errors = errors + 1;
            $display("FAIL: ready held high for >1 cycle at %0t", $time);
        end
    end

    initial begin
        repeat (4) @(posedge clk);
        resetn = 1;
        @(posedge clk);

        // --- ROM ---
        rd_check(32'h0000_0000, 32'hA5A5_0000);
        if (wait_cycles != 1) begin
            errors = errors + 1;
            $display("FAIL: expected 1 wait state, got %0d", wait_cycles);
        end
        rd_check(32'h0000_0004, 32'hA5A5_0001);
        rd_check(32'h0000_0100, 32'hA5A5_0040);
        rd_check(32'h0000_3FFC, 32'hA5A5_0FFF);
        wr      (32'h0000_0008, 32'hDEAD_BEEF, 4'hF);   // must be ignored
        rd_check(32'h0000_0008, 32'hA5A5_0002);

        // --- RAM: word writes over the whole range ---
        for (i = 0; i < 16384; i = i + 1021)
            wr(32'h0001_0000 + i*4, 32'h1234_0000 ^ (i * 32'h0001_0101), 4'hF);
        for (i = 0; i < 16384; i = i + 1021)
            rd_check(32'h0001_0000 + i*4, 32'h1234_0000 ^ (i * 32'h0001_0101));
        wr      (32'h0001_FFFC, 32'hCAFE_F00D, 4'hF);
        rd_check(32'h0001_FFFC, 32'hCAFE_F00D);

        // --- RAM: byte / half-word strobes ---
        wr      (32'h0001_0040, 32'h0000_0000, 4'hF);
        wr      (32'h0001_0040, 32'hxxxx_xx11, 4'b0001);
        rd_check(32'h0001_0040, 32'h0000_0011);
        wr      (32'h0001_0040, 32'hxxxx_22xx, 4'b0010);
        rd_check(32'h0001_0040, 32'h0000_2211);
        wr      (32'h0001_0040, 32'h3333_xxxx, 4'b1100);
        rd_check(32'h0001_0040, 32'h3333_2211);
        wr      (32'h0001_0040, 32'hxx44_xxxx, 4'b0100);
        rd_check(32'h0001_0040, 32'h3344_2211);

        // ROM still intact after RAM traffic
        rd_check(32'h0000_0000, 32'hA5A5_0000);

        if (errors == 0) $display("PASS: tb_memory (%0d checks)", checks);
        else             $display("FAIL: tb_memory (%0d errors / %0d checks)", errors, checks);
        $finish;
    end

endmodule
