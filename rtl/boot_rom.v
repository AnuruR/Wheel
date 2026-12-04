`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// WHEEL boot ROM (16 KB, inferred Block RAM, initialised with $readmemh)
//
// Slave side of the PicoRV32 native memory interface. `valid` must already be
// qualified with the address-decoder select (mem_valid & sel_rom).
// Synchronous read -> one wait state: ready is asserted the cycle after the
// request and drops again on the following edge (when PicoRV32 releases
// mem_valid). Writes are acknowledged but ignored.
//
// The init file holds one 32-bit little-endian word per line, e.g. produced by
// firmware/Makefile.
// -----------------------------------------------------------------------------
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
