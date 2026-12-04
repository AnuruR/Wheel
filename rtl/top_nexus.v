`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// NEXUS board top - Digilent Nexys A7-100T
// Port names match the Digilent master XDC (see constraints/nexus.xdc).
//
// CPU_RESETN (active-low push button) is synchronised to CLK100MHZ with
// asynchronous assertion and synchronous release, then fed to the SoC as an
// active-low synchronous reset (PicoRV32 convention). Internally the
// "reset asserted" condition is therefore rst = ~resetn (active high).
// -----------------------------------------------------------------------------
module top_nexus #(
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
    input  wire        UART_TXD_IN      // USB-UART bridge -> FPGA (our RX)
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

    nexus_soc #(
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
        .trap    ()
    );

endmodule
