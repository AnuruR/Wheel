// -----------------------------------------------------------------------------
// Shared behavioural 8N1 UART receiver for testbenches.
// `include inside a module that defines:
//   localparam UART_BIT_NS = <bit period in ns>;
//   wire uart_line;      (the serial line to monitor, idle high)
//   integer errors;
// Received bytes are appended to rx_buf[0..rx_count-1]; framing errors are
// counted in `errors`. Samples each bit in its centre.
// -----------------------------------------------------------------------------
localparam RX_BUF_LEN = 16384;
reg [7:0] rx_buf [0:RX_BUF_LEN-1];
integer   rx_count = 0;
reg [7:0] rx_byte;
integer   rx_i;
reg       uart_mon_echo = 0;      // set to 1 to $write each byte as it arrives

initial begin : uart_monitor
    forever begin
        @(negedge uart_line);
        #(UART_BIT_NS / 2);
        if (uart_line !== 1'b0) begin
            errors = errors + 1;
            $display("FAIL: UART glitch / bad start bit at %0t", $time);
        end else begin
            for (rx_i = 0; rx_i < 8; rx_i = rx_i + 1) begin
                #(UART_BIT_NS);
                rx_byte[rx_i] = uart_line;
            end
            #(UART_BIT_NS);
            if (uart_line !== 1'b1) begin
                errors = errors + 1;
                $display("FAIL: UART framing error (stop bit) at %0t", $time);
            end
            if (rx_count < RX_BUF_LEN) begin
                rx_buf[rx_count] = rx_byte;
                rx_count = rx_count + 1;
            end else begin
                errors = errors + 1;
                $display("FAIL: uart_monitor rx_buf full (%0d bytes)", RX_BUF_LEN);
            end
            if (uart_mon_echo) $write("%c", rx_byte);
        end
    end
end
