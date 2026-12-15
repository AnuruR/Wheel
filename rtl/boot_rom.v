`timescale 1ns / 1ps
// 16 KB boot ROM in block RAM, loaded with $readmemh.
// Synchronous read, so ready comes one cycle after valid. Writes are ignored.
module boot_rom #(
    parameter INIT_FILE = "firmware/firmware.hex",
    parameter WORDS     = 4096                      // 16 KB
) (
    input  wire        clk,
    input  wire        resetn,
    input  wire        valid,
    input  wire [31:0] addr,
    output reg         ready,
    output reg  [31:0] rdata
);

    localparam AW = $clog2(WORDS);

    reg [31:0] mem [0:WORDS-1];

    initial begin
        $readmemh(INIT_FILE, mem);
    end

    // Read port (no reset on the data path so Vivado maps it into BRAM).
    always @(posedge clk) begin
        rdata <= mem[addr[AW+1:2]];
    end

    always @(posedge clk) begin
        if (!resetn) ready <= 1'b0;
        else         ready <= valid && !ready;
    end

endmodule
