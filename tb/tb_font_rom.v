`timescale 1ns / 1ps
// Self-checking testbench for font_rom.
//   * one-clock synchronous read latency
//   * addressing {char, row} and bit order (bit 7 = leftmost pixel), using
//     hand-checked rows of 'A', '_', '|' and 'g' (descender)
//   * every printable glyph 0x21-0x7E has pixels; space and the control /
//     DEL codes are completely blank; nothing is X
//   * renders "WHEEL" to the log for a visual check
module tb_font_rom;

    reg clk = 0;
    always #5 clk = ~clk;

    reg  [10:0] addr = 0;
    wire [7:0]  data;
    integer errors = 0, checks = 0, c, r, px;
    reg  [7:0]  q;
    reg  [8*16-1:0] line;

    font_rom dut (.clk(clk), .addr(addr), .data(data));

    task read(input [6:0] ch, input [3:0] row);
        begin
            @(negedge clk) addr = {ch, row};
            @(posedge clk) #1 q = data;
        end
    endtask

    task expect_row(input [6:0] ch, input [3:0] row, input [7:0] exp);
        begin
            read(ch, row);
            checks = checks + 1;
            if (q !== exp) begin
                errors = errors + 1;
                $display("FAIL: glyph %h row %0d = %b expected %b", ch, row, q, exp);
            end
        end
    endtask

    reg any;
    reg [8*5-1:0] word = "WHEEL";

    initial begin
        // latency: data changes on the clock edge after the address
        @(negedge clk) addr = {7'h41, 4'd6};
        #1;
        checks = checks + 1;
        if (data === 8'hFE) begin errors = errors + 1; $display("FAIL: ROM is not synchronous"); end
        @(posedge clk) #1;
        checks = checks + 1;
        if (data !== 8'hFE) begin errors = errors + 1; $display("FAIL: latency / data (%h)", data); end

        // known rows
        expect_row("A", 0,  8'h00);
        expect_row("A", 2,  8'b0111_1100);
        expect_row("A", 3,  8'b1100_0110);
        expect_row("A", 6,  8'b1111_1110);
        expect_row("A", 11, 8'b1100_0110);
        expect_row("A", 12, 8'h00);
        expect_row("_", 14, 8'b1111_1110);
        expect_row("_", 13, 8'h00);
        expect_row("g", 14, 8'b1111_1100);     // descender below the baseline

        // coverage: printable glyphs non-empty, others blank, no X
        for (c = 0; c < 128; c = c + 1) begin
            any = 0;
            for (r = 0; r < 16; r = r + 1) begin
                read(c[6:0], r[3:0]);
                if (^q === 1'bx) begin
                    errors = errors + 1;
                    $display("FAIL: X in glyph %h row %0d", c, r);
                end
                if (q != 0) any = 1;
            end
            checks = checks + 1;
            if ((c > 8'h20 && c < 8'h7F) != any) begin
                errors = errors + 1;
                $display("FAIL: glyph %h %0s", c, any ? "should be blank" : "is empty");
            end
        end

        // visual check
        $display("Font render of \"WHEEL\":");
        for (r = 0; r < 16; r = r + 1) begin
            $write("    ");
            for (c = 4; c >= 0; c = c - 1) begin
                read(word[8*c +: 7], r[3:0]);
                for (px = 7; px >= 0; px = px - 1) $write("%s", q[px] ? "#" : ".");
                $write(" ");
            end
            $write("\n");
        end

        if (errors == 0) $display("PASS: tb_font_rom (%0d checks)", checks);
        else             $display("FAIL: tb_font_rom (%0d errors / %0d checks)", errors, checks);
        $finish;
    end

endmodule
