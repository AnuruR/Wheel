`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// NEXUS timer (base 0x1000_1000) - 32-bit up-counter clocked at 100 MHz
//
//   0x00  COUNT    R/W  current count (increments every clock while EN=1)
//   0x04  COMPARE  R/W  match value
//   0x08  CTRL     R/W  bit0 EN, bit1 IRQ_EN, bit2 AUTO_RELOAD
//   0x0C  STATUS   R/W1C bit0 MATCH (set when COUNT == COMPARE while enabled;
//                        write 1 to clear)
//
// AUTO_RELOAD: on a match COUNT restarts at 0 -> period = COMPARE + 1 clocks.
// irq = MATCH & IRQ_EN (level). Registers honour byte write strobes.
// -----------------------------------------------------------------------------
module timer (
    input  wire        clk,
    input  wire        resetn,
    input  wire        valid,
    input  wire [31:0] addr,
    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,
    output reg         ready,
    output reg  [31:0] rdata,
    output wire        irq
);

    localparam REG_COUNT = 8'h00, REG_COMPARE = 8'h04,
               REG_CTRL  = 8'h08, REG_STATUS  = 8'h0C;

    reg [31:0] count, compare;
    reg [2:0]  ctrl;
    reg        match;

    wire en          = ctrl[0];
    wire irq_en      = ctrl[1];
    wire auto_reload = ctrl[2];

    assign irq = match & irq_en;

    wire [7:0]  reg_off = addr[7:0];
    wire        access  = valid && !ready;
    wire        wr      = access && (wstrb != 4'b0000);
    wire [31:0] wmask   = {{8{wstrb[3]}}, {8{wstrb[2]}}, {8{wstrb[1]}}, {8{wstrb[0]}}};

    wire hit = en && (count == compare);

    always @(posedge clk) begin
        if (!resetn) begin
            ready   <= 1'b0;
            rdata   <= 32'd0;
            count   <= 32'd0;
            compare <= 32'hFFFF_FFFF;
            ctrl    <= 3'd0;
            match   <= 1'b0;
        end else begin
            ready <= access;

            // counter
            if (hit && auto_reload) count <= 32'd0;
            else if (en)            count <= count + 1'b1;

            // W1C clear first, so a simultaneous new match wins
            if (wr && reg_off == REG_STATUS && wstrb[0] && wdata[0])
                match <= 1'b0;
            if (hit)
                match <= 1'b1;

            // register writes (software write to COUNT overrides the counter)
            if (wr) begin
                case (reg_off)
                    REG_COUNT:   count   <= (count   & ~wmask) | (wdata & wmask);
                    REG_COMPARE: compare <= (compare & ~wmask) | (wdata & wmask);
                    REG_CTRL:    if (wstrb[0]) ctrl <= wdata[2:0];
                    default: ;
                endcase
            end

            if (access) begin
                case (reg_off)
                    REG_COUNT:   rdata <= count;
                    REG_COMPARE: rdata <= compare;
                    REG_CTRL:    rdata <= {29'd0, ctrl};
                    REG_STATUS:  rdata <= {31'd0, match};
                    default:     rdata <= 32'd0;
                endcase
            end
        end
    end

endmodule
