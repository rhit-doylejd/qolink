`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: Rose-Hulman Institute of Technology QOLink Team
// Engineer: Joshua Doyle
//
// Create Date: 12/13/2026
// Design Name: QOLink frame FIFO (TEMPORARY stand-in)
// Module Name: qolink_frame_fifo_temp
// Project Name: QOLink
// Target Devices: Nexys A7-100T (XC7A100T)
// Tool Versions: Vivado 2024.2
// Description: Synchronous FIFO of whole frames (one entry = one frame plus
//              its metadata). Used by qolink_regs_temp for the per-class TX
//              and RX buffers. TEMPORARY: replace with the team's FIFOs when
//              the gateware is final.
//
// Dependencies: none
//
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
//   Depth is 2**ADDR_BITS entries.
//   dout is registered: it shows mem[rd_ptr] one clock after rd_ptr or that
//   entry changed. A user that sees !empty must wait one clock before using
//   dout (qolink_regs_temp waits two).
//   push when full and pop when empty are ignored. clear empties the FIFO and
//   wins over push and pop in the same cycle.
//////////////////////////////////////////////////////////////////////////////////

module qolink_frame_fifo_temp #(
    parameter WIDTH     = 288,
    parameter ADDR_BITS = 4
)(
    input                  clk,
    input                  rst_n,
    input                  clear,      // synchronous flush (link reset)
    input                  push,
    input  [WIDTH-1:0]     din,
    input                  pop,
    output reg [WIDTH-1:0] dout,       // front entry, see timing note above
    output                 empty,
    output                 full,
    output [ADDR_BITS:0]   count       // entries in use, 0 .. 2**ADDR_BITS
);

    localparam DEPTH = 1 << ADDR_BITS;

    reg [WIDTH-1:0]     mem [0:DEPTH-1];
    reg [ADDR_BITS-1:0] wr_ptr;
    reg [ADDR_BITS-1:0] rd_ptr;
    reg [ADDR_BITS:0]   used;

    assign count = used;
    assign empty = (used == 0);
    assign full  = (used == DEPTH);

    wire do_push = push && !full  && !clear;
    wire do_pop  = pop  && !empty && !clear;

    // Memory and registered read port (no reset, so Vivado can map it to RAM)
    always @(posedge clk) begin
        if (do_push)
            mem[wr_ptr] <= din;
        dout <= mem[rd_ptr];
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_ptr <= 0;
            rd_ptr <= 0;
            used   <= 0;
        end else if (clear) begin
            wr_ptr <= 0;
            rd_ptr <= 0;
            used   <= 0;
        end else begin
            if (do_push) wr_ptr <= wr_ptr + 1'b1;
            if (do_pop)  rd_ptr <= rd_ptr + 1'b1;
            case ({do_push, do_pop})
                2'b10:   used <= used + 1'b1;
                2'b01:   used <= used - 1'b1;
                default: used <= used;
            endcase
        end
    end

endmodule
