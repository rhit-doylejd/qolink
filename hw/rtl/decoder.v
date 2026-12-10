`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: Rose-Hulman Institute of Technology QOLink Team
// Engineer: Eric Steuber
//
// Create Date: 12/09/2026
// Design Name: QOLink Manchester decoder
// Module Name: decoder
// Project Name: QOLink
// Target Devices: Nexys A7-100T (XC7A100T)
// Tool Versions: Vivado 2024.2
// Description: Samples the Manchester data with the forwarded clock, finds the
//              start symbol, and passes each frame's 40 bytes to the deframer.
//
// Dependencies: none (sits between the PMOD I/O block and deframer.v)
//
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
//
//////////////////////////////////////////////////////////////////////////////////

module decoder #(
    parameter FRAME_BYTES = 40       // bytes per frame after the start symbol
)(
    input  wire       clk,           // 100 MHz system clock
    input  wire       reset,         // active-high reset, same as deframer

    // From the PMOD I/O block (not synchronized to clk)
    input  wire       line_data,     // Manchester data
    input  wire       line_clk,      // forwarded clock

    // To the deframer
    output wire [7:0] rx_byte,       // received byte
    output wire       rx_valid,      // a byte is waiting
    output wire       rx_start,      // this byte is a frame's header
    input  wire       rx_ready,      // deframer takes the byte this cycle

    // Timestamp and status
    // (Should we trigger timestamp capture here, or in the deframer?)
    output wire       TS_C_strobe,   // pulses when a start symbol is found 
    output wire       code_err,      // pulses on a code violation inside a frame
    output wire       abort,         // pulses when a frame is dropped
    output wire       overrun        // pulses when a byte arrives before the last was taken
);

    // Logic goes here

endmodule