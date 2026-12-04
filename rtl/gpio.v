`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// WHEEL GPIO peripheral (base 0x1000_0000)
//
//   0x00  LED   R/W  [15:0] drives LED[15:0] (byte strobes honoured)
//   0x04  SW    R    [15:0] slide switches  (2-FF synchronised)
//   0x08  BTN   R    [4:0]  {BTND, BTNR, BTNL, BTNU, BTNC} (2-FF synchronised)
//
// Unused offsets read as 0. One-wait-state PicoRV32 native slave; `valid`
// must be qualified with the decoder select.
// -----------------------------------------------------------------------------
module gpio (
    input  wire        clk,
    input  wire        resetn,
    input  wire        valid,
    input  wire [31:0] addr,
    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,
    output reg         ready,
    output reg  [31:0] rdata,

    input  wire [15:0] sw,
    input  wire [4:0]  btn,
    output reg  [15:0] led
);

    localparam REG_LED = 8'h00, REG_SW = 8'h04, REG_BTN = 8'h08;

    // Asynchronous board inputs -> two-flop synchronisers.
    reg [15:0] sw_meta, sw_sync;
    reg [4:0]  btn_meta, btn_sync;
    always @(posedge clk) begin
        sw_meta  <= sw;   sw_sync  <= sw_meta;
        btn_meta <= btn;  btn_sync <= btn_meta;
    end

    wire [7:0] reg_off = addr[7:0];
    wire       access  = valid && !ready;

    always @(posedge clk) begin
        if (!resetn) begin
            ready <= 1'b0;
            rdata <= 32'd0;
            led   <= 16'd0;
        end else begin
            ready <= access;
            if (access) begin
                // write
                if (reg_off == REG_LED) begin
                    if (wstrb[0]) led[7:0]  <= wdata[7:0];
                    if (wstrb[1]) led[15:8] <= wdata[15:8];
                end
                // read
                case (reg_off)
                    REG_LED: rdata <= {16'd0, led};
                    REG_SW:  rdata <= {16'd0, sw_sync};
                    REG_BTN: rdata <= {27'd0, btn_sync};
                    default: rdata <= 32'd0;
                endcase
            end
        end
    end

endmodule
