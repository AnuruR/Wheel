// -----------------------------------------------------------------------------
// Shared behavioural PS/2 device (keyboard side) for testbenches.
// `include inside a module that defines:
//   reg ps2_clk_line, ps2_data_line;   (initialise both to 1'b1 = idle)
// Drives device->host frames: data changes while the clock is high, the host
// samples on the falling edge. ps2_bit_ns sets the bit period (default 80 us
// = 12.5 kHz, inside the 10-16.7 kHz PS/2 range).
// -----------------------------------------------------------------------------
integer ps2_bit_ns = 80000;
integer ps2_k;

// Send one frame. Set parity_ok / stop_ok to 0 to inject errors.
task ps2_send_frame(input [7:0] b, input parity_ok, input stop_ok);
    reg [10:0] f;
    begin
        f = {stop_ok, (~^b) ^ ~parity_ok, b, 1'b0};   // odd parity when parity_ok
        for (ps2_k = 0; ps2_k < 11; ps2_k = ps2_k + 1) begin
            ps2_data_line = f[ps2_k];
            #(ps2_bit_ns / 4);
            ps2_clk_line = 1'b0;
            #(ps2_bit_ns / 2);
            ps2_clk_line = 1'b1;
            #(ps2_bit_ns / 4);
        end
        ps2_data_line = 1'b1;
        #(ps2_bit_ns);                                 // inter-frame gap
    end
endtask

task ps2_send(input [7:0] b);
    ps2_send_frame(b, 1'b1, 1'b1);
endtask

// A full key press + release in scan code set 2 (make, F0, make).
task ps2_tap(input [7:0] make);
    begin
        ps2_send(make);
        ps2_send(8'hF0);
        ps2_send(make);
    end
endtask
