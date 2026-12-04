`timescale 1ns / 1ps
// Self-checking testbench for address_decoder: probes every region boundary
// plus the gaps between regions and checks the one-hot select vector.
module tb_address_decoder;

    reg  [31:0] addr;
    wire sel_rom, sel_ram, sel_gpio, sel_timer, sel_uart, sel_vga, sel_ps2, sel_none;
    integer errors = 0;
    integer checks = 0;

    address_decoder dut (
        .addr(addr), .sel_rom(sel_rom), .sel_ram(sel_ram), .sel_gpio(sel_gpio),
        .sel_timer(sel_timer), .sel_uart(sel_uart), .sel_vga(sel_vga), .sel_ps2(sel_ps2),
        .sel_none(sel_none)
    );

    // expected = {rom, ram, gpio, timer, uart, vga, ps2, none}
    localparam [7:0] E_ROM = 8'b10000000, E_RAM = 8'b01000000, E_GPIO = 8'b00100000,
                     E_TMR = 8'b00010000, E_UART = 8'b00001000, E_VGA = 8'b00000100,
                     E_PS2 = 8'b00000010, E_NONE = 8'b00000001;

    task check(input [31:0] a, input [7:0] exp);
        reg [7:0] got;
        begin
            addr = a;
            #1;
            got = {sel_rom, sel_ram, sel_gpio, sel_timer, sel_uart, sel_vga, sel_ps2, sel_none};
            checks = checks + 1;
            if (got !== exp) begin
                errors = errors + 1;
                $display("FAIL: addr=%h sel=%b expected=%b", a, got, exp);
            end
        end
    endtask

    initial begin
        // Boot ROM
        check(32'h0000_0000, E_ROM);
        check(32'h0000_0004, E_ROM);
        check(32'h0000_3FFC, E_ROM);
        check(32'h0000_3FFF, E_ROM);
        check(32'h0000_4000, E_NONE);
        check(32'h0000_FFFC, E_NONE);
        // RAM
        check(32'h0001_0000, E_RAM);
        check(32'h0001_8000, E_RAM);
        check(32'h0001_FFFC, E_RAM);
        check(32'h0002_0000, E_NONE);
        // GPIO
        check(32'h0FFF_FFFC, E_NONE);
        check(32'h1000_0000, E_GPIO);
        check(32'h1000_0004, E_GPIO);
        check(32'h1000_0008, E_GPIO);
        check(32'h1000_00FC, E_GPIO);
        check(32'h1000_0100, E_NONE);
        // Timer
        check(32'h1000_0FFC, E_NONE);
        check(32'h1000_1000, E_TMR);
        check(32'h1000_10FC, E_TMR);
        check(32'h1000_1100, E_NONE);
        // UART
        check(32'h1000_1FFC, E_NONE);
        check(32'h1000_2000, E_UART);
        check(32'h1000_2004, E_UART);
        check(32'h1000_20FF, E_UART);
        check(32'h1000_2100, E_NONE);
        check(32'h1000_2FFC, E_NONE);
        // VGA (4 KB window)
        check(32'h1000_3000, E_VGA);
        check(32'h1000_3123, E_VGA);
        check(32'h1000_395F, E_VGA);
        check(32'h1000_3F00, E_VGA);
        check(32'h1000_3FFC, E_VGA);
        // PS/2
        check(32'h1000_4000, E_PS2);
        check(32'h1000_4004, E_PS2);
        check(32'h1000_40FC, E_PS2);
        check(32'h1000_4100, E_NONE);
        check(32'h1000_5000, E_NONE);
        check(32'h1001_3000, E_NONE);
        // Aliasing checks (upper address bits must matter)
        check(32'h8000_0000, E_NONE);
        check(32'h9000_0000, E_NONE);
        check(32'h1100_0000, E_NONE);
        check(32'hFFFF_FFFC, E_NONE);
        check(32'h0101_0000, E_NONE);

        if (errors == 0) $display("PASS: tb_address_decoder (%0d checks)", checks);
        else             $display("FAIL: tb_address_decoder (%0d/%0d errors)", errors, checks);
        $finish;
    end

endmodule
