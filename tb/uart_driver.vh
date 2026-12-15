// UART sender model (drives the DUT's rx pin).
integer uart_drv_bit_ns = 8680;
integer uart_drv_i;

// Send one frame. stop_ok = 0 forces a bad (low) stop bit.
task uart_send_frame(input [7:0] b, input stop_ok);
    begin
        uart_drv_line = 1'b0;                       // start
        #(uart_drv_bit_ns);
        for (uart_drv_i = 0; uart_drv_i < 8; uart_drv_i = uart_drv_i + 1) begin
            uart_drv_line = b[uart_drv_i];
            #(uart_drv_bit_ns);
        end
        uart_drv_line = stop_ok;                    // stop
        #(uart_drv_bit_ns);
        uart_drv_line = 1'b1;
    end
endtask

task uart_send(input [7:0] b);
    uart_send_frame(b, 1'b1);
endtask
