// -----------------------------------------------------------------------------
// Shared behavioural PicoRV32-native bus master for unit testbenches.
// `include inside a testbench module that declares:
//   reg clk; reg valid; reg [31:0] addr, wdata; reg [3:0] wstrb;
//   wire ready; wire [31:0] rdata; integer errors, checks;
// Provides: xfer(), wr(), rd(), rd_check(); result of the last access in
// xfer_q, number of non-ready edges seen in wait_cycles.
// -----------------------------------------------------------------------------
reg [31:0] xfer_q;
integer    wait_cycles;
integer    bus_timeout = 100;

task xfer(input [31:0] a, input [31:0] d, input [3:0] s);
    begin
        #1 valid = 1; addr = a; wdata = d; wstrb = s;
        wait_cycles = 0;
        @(posedge clk);
        while (!ready) begin
            wait_cycles = wait_cycles + 1;
            if (wait_cycles > bus_timeout) begin
                $display("FAIL: bus timeout at %h", a);
                $finish;
            end
            @(posedge clk);
        end
        xfer_q = rdata;
        #1 valid = 0; wstrb = 0;
    end
endtask

task wr(input [31:0] a, input [31:0] d);
    xfer(a, d, 4'hF);
endtask

task rd(input [31:0] a);
    xfer(a, 32'd0, 4'h0);
endtask

task expect32(input [31:0] got, input [31:0] exp, input [8*40-1:0] what);
    begin
        checks = checks + 1;
        if (got !== exp) begin
            errors = errors + 1;
            $display("FAIL: %0s: got %h expected %h (t=%0t)", what, got, exp, $time);
        end
    end
endtask

task rd_check(input [31:0] a, input [31:0] exp);
    begin
        rd(a);
        checks = checks + 1;
        if (xfer_q !== exp) begin
            errors = errors + 1;
            $display("FAIL: read %h = %h, expected %h (t=%0t)", a, xfer_q, exp, $time);
        end
    end
endtask
