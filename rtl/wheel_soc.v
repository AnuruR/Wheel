`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// WHEEL SoC - PicoRV32 (RV32I) + boot ROM + RAM + GPIO + timer + UART
//             + VGA text console + PS/2 keyboard
//
// The PicoRV32 native bus is decoded by address_decoder; every slave gets
// valid = mem_valid & sel_x and returns a registered single-cycle ready.
// Exactly one slave is selected per address, so mem_ready is the OR of all
// ready lines and mem_rdata is muxed by the (stable during the access) select.
// Accesses to unmapped addresses are completed by a dummy responder that
// returns 0, so a stray pointer cannot hang the bus.
// -----------------------------------------------------------------------------
module wheel_soc #(
    parameter ROM_INIT          = "firmware/firmware.hex",
    parameter UART_CLKS_PER_BIT = 868                   // 115200 @ 100 MHz
) (
    input  wire        clk,
    input  wire        resetn,          // synchronous, active low

    input  wire [15:0] sw,
    input  wire [4:0]  btn,
    output wire [15:0] led,
    output wire        uart_txd,
    input  wire        uart_rxd,        // asynchronous; synchronised in uart_rx

    output wire [3:0]  vga_r,
    output wire [3:0]  vga_g,
    output wire [3:0]  vga_b,
    output wire        vga_hs,
    output wire        vga_vs,
    input  wire        ps2_clk,         // asynchronous; synchronised in ps2_rx
    input  wire        ps2_data,

    output wire        trap             // CPU halted on an exception
);

    // ------------------------------------------------------------------ CPU
    wire        mem_valid, mem_instr, mem_ready;
    wire [31:0] mem_addr, mem_wdata, mem_rdata;
    wire [3:0]  mem_wstrb;
    wire        timer_irq;

    picorv32 #(
        .PROGADDR_RESET (32'h0000_0000),
        .STACKADDR      (32'h0002_0000),    // top of RAM (start.S sets sp too)
        .BARREL_SHIFTER (1),
        .ENABLE_COUNTERS(1),
        .ENABLE_IRQ     (0),                // timer is polled for now
        .CATCH_MISALIGN (1),
        .CATCH_ILLINSN  (1)
    ) u_cpu (
        .clk        (clk),
        .resetn     (resetn),
        .trap       (trap),
        .mem_valid  (mem_valid),
        .mem_instr  (mem_instr),
        .mem_ready  (mem_ready),
        .mem_addr   (mem_addr),
        .mem_wdata  (mem_wdata),
        .mem_wstrb  (mem_wstrb),
        .mem_rdata  (mem_rdata),
        .mem_la_read(), .mem_la_write(), .mem_la_addr(),
        .mem_la_wdata(), .mem_la_wstrb(),
        .pcpi_valid (), .pcpi_insn(), .pcpi_rs1(), .pcpi_rs2(),
        .pcpi_wr    (1'b0), .pcpi_rd(32'd0), .pcpi_wait(1'b0), .pcpi_ready(1'b0),
        .irq        ({28'd0, timer_irq, 3'd0}),   // irq[3]; ignored while ENABLE_IRQ=0
        .eoi        (),
        .trace_valid(), .trace_data()
    );

    // -------------------------------------------------------------- decoder
    wire sel_rom, sel_ram, sel_gpio, sel_timer, sel_uart, sel_vga, sel_ps2, sel_none;

    address_decoder u_dec (
        .addr(mem_addr), .sel_rom(sel_rom), .sel_ram(sel_ram), .sel_gpio(sel_gpio),
        .sel_timer(sel_timer), .sel_uart(sel_uart), .sel_vga(sel_vga), .sel_ps2(sel_ps2),
        .sel_none(sel_none));

    // --------------------------------------------------------------- slaves
    wire        rom_ready, ram_ready, gpio_ready, timer_ready, uart_ready, vga_ready, ps2_ready;
    wire [31:0] rom_rdata, ram_rdata, gpio_rdata, timer_rdata, uart_rdata, vga_rdata, ps2_rdata;
    reg         none_ready;

    boot_rom #(.INIT_FILE(ROM_INIT)) u_rom (
        .clk(clk), .resetn(resetn), .valid(mem_valid & sel_rom), .addr(mem_addr),
        .ready(rom_ready), .rdata(rom_rdata));

    bram_ram u_ram (
        .clk(clk), .resetn(resetn), .valid(mem_valid & sel_ram), .addr(mem_addr),
        .wdata(mem_wdata), .wstrb(mem_wstrb), .ready(ram_ready), .rdata(ram_rdata));

    gpio u_gpio (
        .clk(clk), .resetn(resetn), .valid(mem_valid & sel_gpio), .addr(mem_addr),
        .wdata(mem_wdata), .wstrb(mem_wstrb), .ready(gpio_ready), .rdata(gpio_rdata),
        .sw(sw), .btn(btn), .led(led));

    timer u_timer (
        .clk(clk), .resetn(resetn), .valid(mem_valid & sel_timer), .addr(mem_addr),
        .wdata(mem_wdata), .wstrb(mem_wstrb), .ready(timer_ready), .rdata(timer_rdata),
        .irq(timer_irq));

    uart_peripheral #(.CLKS_PER_BIT(UART_CLKS_PER_BIT)) u_uart (
        .clk(clk), .resetn(resetn), .valid(mem_valid & sel_uart), .addr(mem_addr),
        .wdata(mem_wdata), .wstrb(mem_wstrb), .ready(uart_ready), .rdata(uart_rdata),
        .uart_txd(uart_txd), .uart_rxd(uart_rxd));

    vga_text u_vga (
        .clk(clk), .resetn(resetn), .valid(mem_valid & sel_vga), .addr(mem_addr),
        .wdata(mem_wdata), .wstrb(mem_wstrb), .ready(vga_ready), .rdata(vga_rdata),
        .vga_r(vga_r), .vga_g(vga_g), .vga_b(vga_b), .vga_hs(vga_hs), .vga_vs(vga_vs));

    ps2_peripheral u_ps2 (
        .clk(clk), .resetn(resetn), .valid(mem_valid & sel_ps2), .addr(mem_addr),
        .wdata(mem_wdata), .wstrb(mem_wstrb), .ready(ps2_ready), .rdata(ps2_rdata),
        .ps2_clk(ps2_clk), .ps2_data(ps2_data));

    // Unmapped-address responder: complete the access, read back 0.
    always @(posedge clk) begin
        if (!resetn) none_ready <= 1'b0;
        else         none_ready <= mem_valid && sel_none && !none_ready;
    end

    // ------------------------------------------------------ response mux
    assign mem_ready = rom_ready | ram_ready | gpio_ready | timer_ready |
                       uart_ready | vga_ready | ps2_ready | none_ready;

    assign mem_rdata = sel_rom   ? rom_rdata   :
                       sel_ram   ? ram_rdata   :
                       sel_gpio  ? gpio_rdata  :
                       sel_timer ? timer_rdata :
                       sel_uart  ? uart_rdata  :
                       sel_vga   ? vga_rdata   :
                       sel_ps2   ? ps2_rdata   : 32'd0;

endmodule
