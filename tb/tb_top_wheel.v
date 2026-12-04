`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// Board-level testbench: top_wheel running the real compiled shell firmware
// (firmware/firmware.hex, built by `make fw`), driven only through the
// Nexys A7 pins, with a terminal model at the true 115200 baud:
//   UART_TXD_IN  <- behavioural UART driver   (what the user types)
//   UART_RXD_OUT -> behavioural UART monitor  (what the terminal shows)
//   PS2_CLK/DATA <- behavioural PS/2 keyboard  (standalone input)
//   VGA text RAM -> read back to check what the monitor shows
// Checks: boot banner + prompt (UART and screen), echo, help, sw, led <hex>
// (incl. 0x prefix), backspace / DEL editing, bad arguments, unknown command,
// CR LF handling, PS/2 typing incl. Backspace and Shift, VGA echo + output,
// VGA scrolling (> 30 lines of output), HS pin running at 31.25 kHz,
// button pin order, and CPU_RESETN reboot (screen cleared).
// -----------------------------------------------------------------------------
module tb_top_wheel;

    localparam UART_BIT_NS = 868 * 10;
    localparam CHAR_NS     = 10 * UART_BIT_NS;

    reg CLK100MHZ = 0;
    always #5 CLK100MHZ = ~CLK100MHZ;

    reg         CPU_RESETN = 0;
    reg  [15:0] SW = 16'h0000;
    reg         BTNC = 0, BTNU = 0, BTNL = 0, BTNR = 0, BTND = 0;
    wire [15:0] LED;
    wire        UART_RXD_OUT;
    reg         uart_drv_line = 1'b1;
    wire        uart_line = UART_RXD_OUT;
    wire [3:0]  VGA_R, VGA_G, VGA_B;
    wire        VGA_HS, VGA_VS;
    reg         ps2_clk_line = 1'b1, ps2_data_line = 1'b1;

    integer errors = 0, checks = 0, k, mark;

    top_wheel #(.ROM_INIT("firmware/firmware.hex")) dut (
        .CLK100MHZ(CLK100MHZ), .CPU_RESETN(CPU_RESETN), .SW(SW),
        .BTNC(BTNC), .BTNU(BTNU), .BTNL(BTNL), .BTNR(BTNR), .BTND(BTND),
        .LED(LED), .UART_RXD_OUT(UART_RXD_OUT), .UART_TXD_IN(uart_drv_line),
        .VGA_R(VGA_R), .VGA_G(VGA_G), .VGA_B(VGA_B), .VGA_HS(VGA_HS), .VGA_VS(VGA_VS),
        .PS2_CLK(ps2_clk_line), .PS2_DATA(ps2_data_line));

    `include "uart_monitor.vh"
    `include "uart_driver.vh"
    `include "ps2_device.vh"

    // ---------------------------------------------------- VGA screen model
    function [7:0] vga_char(input integer row, input integer col);
        integer idx;
        reg [31:0] w;
        begin
            idx = row * 80 + col;
            w = dut.u_soc.u_vga.tram[idx / 4];
            vga_char = w[8 * (idx % 4) +: 8];
        end
    endfunction

    // Row number (0-29) whose text contains string s, searching from the
    // bottom; -1 if it is not on screen.
    function integer vga_find(input [8*80-1:0] s, input integer len);
        integer r, c, j;
        reg m;
        begin
            vga_find = -1;
            for (r = 29; r >= 0 && vga_find < 0; r = r - 1)
                for (c = 0; c + len <= 80 && vga_find < 0; c = c + 1) begin
                    m = 1;
                    for (j = 0; j < len; j = j + 1)
                        if (vga_char(r, c + j) !== s[8*(len-1-j) +: 8]) m = 0;
                    if (m) vga_find = r;
                end
        end
    endfunction

    task expect_screen(input [8*80-1:0] s, input integer len);
        begin
            checks = checks + 1;
            if (vga_find(s, len) < 0) begin
                errors = errors + 1;
                $display("\nFAIL: VGA screen missing \"%0s\"", s);
            end
        end
    endtask

    task expect_row_starts(input integer row, input [8*80-1:0] s, input integer len);
        integer j;
        reg m;
        begin
            m = 1;
            for (j = 0; j < len; j = j + 1)
                if (vga_char(row, j) !== s[8*(len-1-j) +: 8]) m = 0;
            checks = checks + 1;
            if (!m) begin
                errors = errors + 1;
                $display("\nFAIL: VGA row %0d does not start with \"%0s\"", row, s);
            end
        end
    endtask

    task dump_screen;
        integer r, c;
        begin
            $display("\n---------------------------- VGA text buffer ----------------------------");
            for (r = 0; r < 30; r = r + 1) begin
                $write("%2d|", r);
                for (c = 0; c < 80; c = c + 1) $write("%c", vga_char(r, c));
                $write("|\n");
            end
            $display("cursor at row %0d col %0d", dut.u_soc.u_vga.cur_y, dut.u_soc.u_vga.cur_x);
        end
    endtask

    // ------------------------------------------------- PS/2 keyboard model
    localparam K_ENTER = 8'h5A, K_BKSP = 8'h66, K_LSHIFT = 8'h12, K_SPACE = 8'h29;

    // Type a key sequence (scan codes, make+break each) then Enter, and wait
    // for the shell's next prompt (seen on the UART mirror).
    task ps2_command(input [8*16-1:0] codes, input integer n);
        integer i;
        begin
            mark = rx_count;
            for (i = 0; i < n; i = i + 1) ps2_tap(codes[8*(n-1-i) +: 8]);
            ps2_tap(K_ENTER);
            wait_prompt(mark);
        end
    endtask

    always @(posedge CLK100MHZ) if (dut.u_soc.trap) begin
        $display("FAIL: CPU trapped (addr %h)", dut.u_soc.mem_addr);
        $finish;
    end

    // ------------------------------------------------------------ helpers
    // Strings are passed as a 640-bit vector plus length; char i (0-based,
    // left to right) is s[8*(len-1-i) +: 8].
    localparam SW_ = 8*80;

    function prompt_at_end(input integer dummy);
        begin
            prompt_at_end = (rx_count >= 7) &&
                rx_buf[rx_count-7] == "w" && rx_buf[rx_count-6] == "h" &&
                rx_buf[rx_count-5] == "e" && rx_buf[rx_count-4] == "e" &&
                rx_buf[rx_count-3] == "l" && rx_buf[rx_count-2] == ">" &&
                rx_buf[rx_count-1] == " ";
        end
    endfunction

    // Wait until the shell prints a fresh prompt after index `from`.
    task wait_prompt(input integer from);
        integer t;
        begin
            t = 0;
            while (!(rx_count >= from + 7 && prompt_at_end(0)) && t < 400 * CHAR_NS) begin
                #1000;
                t = t + 1000;
            end
            if (t >= 400 * CHAR_NS) begin
                $display("\nFAIL: timeout waiting for prompt");
                errors = errors + 1;
            end
        end
    endtask

    // Does rx_buf[from .. rx_count) contain string s?
    function contains(input integer from, input [SW_-1:0] s, input integer len);
        integer i, j;
        reg     m;
        begin
            contains = 0;
            for (i = from; i + len <= rx_count && !contains; i = i + 1) begin
                m = 1;
                for (j = 0; j < len; j = j + 1)
                    if (rx_buf[i+j] !== s[8*(len-1-j) +: 8]) m = 0;
                if (m) contains = 1;
            end
        end
    endfunction

    task expect_text(input integer from, input [SW_-1:0] s, input integer len);
        begin
            checks = checks + 1;
            if (!contains(from, s, len)) begin
                errors = errors + 1;
                $display("\nFAIL: output missing \"%0s\"", s);
            end
        end
    endtask

    // Type a string (no line ending) at full line rate, like a paste.
    task type_str(input [SW_-1:0] s, input integer len);
        integer i;
        begin
            for (i = 0; i < len; i = i + 1) uart_send(s[8*(len-1-i) +: 8]);
        end
    endtask

    // Type a command + CR and wait for the next prompt.
    task command(input [SW_-1:0] s, input integer len);
        begin
            mark = rx_count;
            type_str(s, len);
            uart_send(8'h0D);
            wait_prompt(mark);
        end
    endtask

    task expect_led(input [15:0] v);
        begin
            checks = checks + 1;
            if (LED !== v) begin
                errors = errors + 1;
                $display("\nFAIL: LED = %h, expected %h", LED, v);
            end
        end
    endtask

    integer n_prompts, p;

    initial begin
        uart_mon_echo = 1;

        // ---- boot: banner, hint, prompt ----
        #200 CPU_RESETN = 1;
        wait_prompt(0);
        expect_text(0, {"WHEEL OS Booting...", 8'h0D, 8'h0A}, 21);
        checks = checks + 1;
        if (!contains(0, "WHEEL OS", 8) || rx_buf[0] !== "W") begin
            errors = errors + 1;
            $display("\nFAIL: banner is not the first output");
        end
        expect_text(0, "Type 'help'", 11);
        expect_row_starts(0, "WHEEL OS Booting...", 19);
        expect_row_starts(1, "Type 'help'", 11);
        expect_row_starts(2, "wheel> ", 7);
        checks = checks + 1;
        if (dut.u_soc.u_vga.cur_y !== 5'd2 || dut.u_soc.u_vga.cur_x !== 7'd7) begin
            errors = errors + 1;
            $display("\nFAIL: VGA cursor at (%0d,%0d), expected row 2 col 7",
                     dut.u_soc.u_vga.cur_y, dut.u_soc.u_vga.cur_x);
        end

        // ---- help (also checks the echo) ----
        command("help", 4);
        expect_text(mark, {"help", 8'h0D, 8'h0A}, 6);   // echoed input + newline
        expect_text(mark, "Commands:", 9);
        expect_text(mark, "  help", 6);
        expect_text(mark, "  sw", 4);
        expect_text(mark, "  led <hex>", 11);
        expect_text(mark, "  clear", 7);
        expect_screen("  led <hex>   set LEDs", 22);

        // ---- sw ----
        SW = 16'hBEEF;
        command("sw", 2);
        expect_text(mark, "SW = 0xBEEF", 11);
        SW = 16'h0042;
        command("  sw  ", 6);                          // surrounding spaces
        expect_text(mark, "SW = 0x0042", 11);

        // ---- led <hex> ----
        command("led A5A5", 8);
        expect_text(mark, "LED = 0xA5A5", 12);
        expect_led(16'hA5A5);
        command("led 0x00ff", 10);
        expect_text(mark, "LED = 0x00FF", 12);
        expect_led(16'h00FF);

        // ---- line editing: BS and DEL ----
        command({"lex", 8'h08, "d 1234"}, 10);          // "lex<BS>d 1234" -> led 1234
        expect_led(16'h1234);
        expect_text(mark, {8'h08, " ", 8'h08}, 3);     // erase sequence echoed
        command({"led 9", 8'h7F, "8765"}, 10);          // DEL -> led 8765
        expect_led(16'h8765);

        // ---- bad input ----
        command("led zz", 6);
        expect_text(mark, "error", 5);
        command("led 12345", 9);                       // > 16 bits
        expect_text(mark, "error", 5);
        command("led", 3);
        expect_text(mark, "usage", 5);
        expect_led(16'h8765);                          // unchanged
        command("foo", 3);
        expect_text(mark, "unknown command: foo", 20);

        // ---- CR LF counts as one line ending (only one new prompt) ----
        mark = rx_count;
        type_str({"sw", 8'h0D, 8'h0A}, 4);
        wait_prompt(mark);
        #(20 * CHAR_NS);
        n_prompts = 0;
        for (p = mark; p + 7 <= rx_count; p = p + 1)
            if (rx_buf[p] == "w" && rx_buf[p+1] == "h" && rx_buf[p+2] == "e" &&
                rx_buf[p+5] == ">") n_prompts = n_prompts + 1;
        checks = checks + 1;
        if (n_prompts != 1) begin
            errors = errors + 1;
            $display("\nFAIL: CR LF produced %0d prompts, expected 1", n_prompts);
        end
        expect_text(mark, "SW = 0x0042", 11);

        // ---- PS/2 keyboard: "led 43x<BS>21" Enter -> led 4321 ----
        ps2_bit_ns = 20000;            // 50 kHz: faster than real keyboards, saves sim time
        ps2_command({8'h4B, 8'h24, 8'h23, K_SPACE, 8'h25, 8'h26, 8'h22, K_BKSP,
                     8'h1E, 8'h16}, 10);
        expect_led(16'h4321);
        expect_text(mark, "LED = 0x4321", 12);
        expect_screen("wheel> led 4321", 15);
        expect_screen("LED = 0x4321", 12);

        // ---- PS/2 Shift: Shift+l, e, d -> "LED" (unknown, case-sensitive) ----
        mark = rx_count;
        ps2_send(K_LSHIFT);
        ps2_tap(8'h4B); ps2_tap(8'h24); ps2_tap(8'h23);
        ps2_send(8'hF0); ps2_send(K_LSHIFT);
        ps2_tap(K_ENTER);
        wait_prompt(mark);
        expect_text(mark, "unknown command: LED", 20);
        expect_screen("unknown command: LED", 20);

        checks = checks + 1;
        if (dut.u_soc.u_ps2.rx_overrun || dut.u_soc.u_ps2.rx_error) begin
            errors = errors + 1;
            $display("\nFAIL: PS/2 overrun/error flagged");
        end

        // ---- VGA scrolling: > 30 lines printed, banner scrolled away ----
        dump_screen;
        checks = checks + 1;
        if (vga_find("WHEEL OS", 8) >= 0) begin
            errors = errors + 1;
            $display("FAIL: banner still on screen - no scrolling happened");
        end
        expect_row_starts(29, "wheel> ", 7);
        expect_row_starts(28, "unknown command: LED", 20);
        checks = checks + 1;
        if (dut.u_soc.u_vga.cur_y !== 5'd29 || dut.u_soc.u_vga.cur_x !== 7'd7) begin
            errors = errors + 1;
            $display("FAIL: VGA cursor at (%0d,%0d), expected row 29 col 7",
                     dut.u_soc.u_vga.cur_y, dut.u_soc.u_vga.cur_x);
        end

        // ---- VGA_HS pin: 31.25 kHz -> 31 or 32 falling edges in 1 ms ----
        begin : hs_rate
            integer n_hs, t;
            reg hs_q;
            n_hs = 0; hs_q = VGA_HS;
            for (t = 0; t < 100000; t = t + 1) begin
                @(posedge CLK100MHZ);
                if (hs_q && !VGA_HS) n_hs = n_hs + 1;
                hs_q = VGA_HS;
            end
            checks = checks + 1;
            if (n_hs < 31 || n_hs > 32) begin
                errors = errors + 1;
                $display("FAIL: %0d VGA_HS pulses in 1 ms, expected 31-32", n_hs);
            end
        end

        // ---- no UART errors were flagged by the hardware ----
        checks = checks + 1;
        if (dut.u_soc.u_uart.rx_overrun || dut.u_soc.u_uart.rx_ferr) begin
            errors = errors + 1;
            $display("\nFAIL: UART overrun/framing error flagged");
        end

        // ---- button pin order {BTND,BTNR,BTNL,BTNU,BTNC} ----
        BTNU = 1; BTND = 1;
        repeat (4) @(posedge CLK100MHZ);
        checks = checks + 1;
        if (dut.u_soc.u_gpio.btn_sync !== 5'b10010) begin
            errors = errors + 1;
            $display("\nFAIL: btn_sync = %b, expected 10010", dut.u_soc.u_gpio.btn_sync);
        end
        BTNU = 0; BTND = 0;

        // ---- reset button: LEDs clear, shell reboots ----
        CPU_RESETN = 0;
        repeat (10) @(posedge CLK100MHZ);
        expect_led(16'h0000);
        mark = rx_count;
        CPU_RESETN = 1;
        wait_prompt(mark);
        expect_text(mark, "WHEEL OS Booting...", 19);
        expect_row_starts(0, "WHEEL OS Booting...", 19);   // screen cleared on boot
        expect_row_starts(2, "wheel> ", 7);
        checks = checks + 1;
        if (vga_find("unknown command", 15) >= 0) begin
            errors = errors + 1;
            $display("\nFAIL: screen not cleared after reset");
        end
        command("led C0DE", 8);
        expect_led(16'hC0DE);

        $display("");
        if (errors == 0) $display("PASS: tb_top_wheel (%0d checks)", checks);
        else             $display("FAIL: tb_top_wheel (%0d errors / %0d checks)", errors, checks);
        $finish;
    end

endmodule
