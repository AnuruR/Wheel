`timescale 1ns / 1ps
// 64 KB RAM in block RAM with byte write strobes.
module bram_ram #(
    parameter WORDS = 16384                         // 64 KB
) (
    input  wire        clk,
    input  wire        resetn,
    input  wire        valid,
    input  wire [31:0] addr,
    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,
    output reg         ready,
    output reg  [31:0] rdata
);

    localparam AW = $clog2(WORDS);

    reg [31:0] mem [0:WORDS-1];
    wire [AW-1:0] waddr = addr[AW+1:2];
    integer i;

    always @(posedge clk) begin
        for (i = 0; i < 4; i = i + 1) begin
            if (valid && wstrb[i])
                mem[waddr][8*i +: 8] <= wdata[8*i +: 8];
        end
        rdata <= mem[waddr];
    end

    always @(posedge clk) begin
        if (!resetn) ready <= 1'b0;
        else         ready <= valid && !ready;
    end

endmodule
