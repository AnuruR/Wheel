`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// WHEEL board top - Digilent Nexys A7-100T
// Port names match the Digilent master XDC (see constraints/wheel.xdc).
//
// CPU_RESETN (active-low push button) is synchronised to CLK100MHZ with
// asynchronous assertion and synchronous release, then fed to the SoC as an
// active-low synchronous reset (PicoRV32 convention). Internally the
// "reset asserted" condition is therefore rst = ~resetn (active high).
// -----------------------------------------------------------------------------
module top_wheel #(
    parameter ROM_INIT = "firmware.hex"
) (
    input  wire        CLK100MHZ,
    input  wire        CPU_RESETN,
    input  wire [15:0] SW,
    input  wire        BTNC,
    input  wire        BTNU,
    input  wire        BTNL,
    input  wire        BTNR,
    input  wire        BTND,
    output wire [15:0] LED,
    output wire        UART_RXD_OUT,    // FPGA -> USB-UART bridge (our TX)
    input  wire        UART_TXD_IN,     // USB-UART bridge -> FPGA (our RX)
    output wire [3:0]  VGA_R,
    output wire [3:0]  VGA_G,
    output wire [3:0]  VGA_B,
    output wire        VGA_HS,
    output wire        VGA_VS,
    input  wire        PS2_CLK,         // USB HID host (PIC24) -> PS/2 keyboard
    input  wire        PS2_DATA
);

    // ---- reset: active-low pin -> active-high internal -> synchronised ----
    wire rst_async = ~CPU_RESETN;
    reg  [3:0] rst_sync = 4'hF;
    always @(posedge CLK100MHZ or posedge rst_async) begin
        if (rst_async) rst_sync <= 4'hF;
        else           rst_sync <= {rst_sync[2:0], 1'b0};
    end
    wire rst    = rst_sync[3];          // active high, synchronous release
    wire resetn = ~rst;

    wheel_soc #(
        .ROM_INIT         (ROM_INIT),
        .UART_CLKS_PER_BIT(868)
    ) u_soc (
        .clk     (CLK100MHZ),
        .resetn  (resetn),
        .sw      (SW),
        .btn     ({BTND, BTNR, BTNL, BTNU, BTNC}),
        .led     (LED),
        .uart_txd(UART_RXD_OUT),
        .uart_rxd(UART_TXD_IN),
        .vga_r   (VGA_R),
        .vga_g   (VGA_G),
        .vga_b   (VGA_B),
        .vga_hs  (VGA_HS),
        .vga_vs  (VGA_VS),
        .ps2_clk (PS2_CLK),
        .ps2_data(PS2_DATA),
        .trap    ()
    );

endmodule
