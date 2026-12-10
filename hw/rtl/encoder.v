`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: Rose-Hulman Institute of Technology QOLink Team
// Engineer: Eric Steuber
//
// Create Date: 12/09/2026
// Design Name: QOLink Manchester encoder
// Module Name: encoder
// Project Name: QOLink
// Target Devices: Nexys A7-100T (XC7A100T)
// Tool Versions: Vivado 2024.2
// Description: Takes bytes from the framer and sends them on the line as
//              Manchester bits, with a forwarded clock. Sends idle between
//              frames and a start symbol before each frame.
//
// Dependencies: none (sits between framer_new.v and the PMOD I/O block)
//
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
//
//////////////////////////////////////////////////////////////////////////////////

module encoder #(
    parameter CLKS_PER_HALF = 25     // clocks per half bit cell (25 = 2 Mbps at 100 MHz)
)(
    input  wire       clk,           // 100 MHz system clock
    input  wire       reset,         // active-high reset, same as framer_new

    // From the framer
    input  wire [7:0] tx_byte,       // byte to send
    input  wire       tx_valid,      // framer has a byte ready
    input  wire       tx_start,      // this byte is a frame's header
    output wire       tx_ready,      // encoder takes the byte this cycle

    // Should we trigger timestamp capture here, or in the framer?

    // To the PMOD I/O block
    output wire       line_data,     // Manchester data
    output wire       line_clk       // forwarded clock
);

    // Logic goes here

endmodule