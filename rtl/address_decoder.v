`timescale 1ns / 1ps
// Address decoder. Unmapped addresses raise sel_none so the CPU never hangs.
module address_decoder (
    input  wire [31:0] addr,
    output wire        sel_rom,
    output wire        sel_ram,
    output wire        sel_gpio,
    output wire        sel_timer,
    output wire        sel_uart,
    output wire        sel_vga,
    output wire        sel_ps2,
    output wire        sel_none
);

    assign sel_rom   = (addr[31:14] == 18'h0_0000);     // 0x0000_0000 / 16 KB
    assign sel_ram   = (addr[31:16] == 16'h0001);       // 0x0001_0000 / 64 KB
    assign sel_gpio  = (addr[31:8]  == 24'h10_0000);    // 0x1000_0000 / 256 B
    assign sel_timer = (addr[31:8]  == 24'h10_0010);    // 0x1000_1000 / 256 B
    assign sel_uart  = (addr[31:8]  == 24'h10_0020);    // 0x1000_2000 / 256 B
    assign sel_vga   = (addr[31:12] == 20'h1_0003);     // 0x1000_3000 / 4 KB
    assign sel_ps2   = (addr[31:8]  == 24'h10_0040);    // 0x1000_4000 / 256 B

    assign sel_none  = ~(sel_rom | sel_ram | sel_gpio | sel_timer | sel_uart |
                         sel_vga | sel_ps2);

endmodule
