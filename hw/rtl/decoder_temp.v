`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: Rose-Hulman Institute of Technology QOLink Team
// Engineer: Joshua Doyle (temporary stand-in for Eric Steuber's decoder.v)
//
// Create Date: 12/13/2026
// Design Name: QOLink Manchester decoder (TEMPORARY)
// Module Name: decoder_temp
// Project Name: QOLink
// Target Devices: Nexys A7-100T (XC7A100T)
// Tool Versions: Vivado 2024.2
// Description: Same ports as hw/rtl/decoder.v on origin/jumper-link-demo (plus
//              one parameter), so the real decoder can replace this file.
//              Samples the Manchester data using the forwarded clock, finds the
//              start symbol (J K), and passes each frame's bytes to the
//              deframer, MSB first. Line coding: see encoder_temp.v.
//              TEMPORARY: Eric's decoder.v replaces this file.
//
// Dependencies: none (sits between the Pmod pins and deframer_new_temp.v)
//
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
//   line_clk and line_data come from the other board: they are synchronized
//   with two flip-flops. Each half bit is sampled SAMPLE_DELAY clocks after
//   the line_clk edge that starts it (mid-half at 25 clocks per half).
//   A J or K symbol inside a frame is a code violation: the frame is
//   dropped (code_err and abort pulse) and the decoder hunts for J K again.
//////////////////////////////////////////////////////////////////////////////////

module decoder_temp #(
    parameter FRAME_BYTES  = 40,     // bytes per frame after the start symbol
    parameter SAMPLE_DELAY = 12      // clocks after a line_clk edge to sample data
)(
    input  wire       clk,           // 100 MHz system clock
    input  wire       reset,         // active-high reset, same as deframer

    // From the Pmod pins (not synchronized to clk)
    input  wire       line_data,     // Manchester data
    input  wire       line_clk,      // forwarded clock

    // To the deframer
    output reg  [7:0] rx_byte,       // received byte
    output reg        rx_valid,      // a byte is waiting
    output reg        rx_start,      // this byte is a frame's header
    input  wire       rx_ready,      // deframer takes the byte this cycle

    // Timestamp and status
    output reg        TS_C_strobe,   // pulses when a start symbol is found
    output reg        code_err,      // pulses on a code violation inside a frame
    output reg        abort,         // pulses when a frame is dropped
    output reg        overrun        // pulses when a byte arrives before the last was taken
);

    // Synchronizers (bit 2 of clk_s is one clock older, for edge detection)
    reg [2:0] clk_s;
    reg [1:0] dat_s;

    wire rise = clk_s[1] && !clk_s[2];
    wire fall = !clk_s[1] && clk_s[2];

    reg  [7:0] since_edge;           // clocks since the last line_clk edge
    reg        in_first;             // the last edge was a rise: first half
    reg        half1;                // sampled first half of this bit cell

    localparam S_HUNT = 1'b0, S_RECV = 1'b1;
    reg        state;
    reg        prev_j;               // the last symbol was J
    reg  [6:0] shift;                // bits of the byte so far
    reg  [2:0] bit_n;
    reg  [7:0] byte_n;
    reg        first_byte;

    wire sample   = (since_edge == SAMPLE_DELAY);
    wire sym_done = sample && !in_first;        // second half sampled: symbol complete
    wire half2    = dat_s[1];
    wire is_data  = (half1 != half2);           // 0,1 = 1   1,0 = 0
    wire data_bit = half2;
    wire is_j     = half1 && half2;
    wire is_k     = !half1 && !half2;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            clk_s       <= 3'b000;
            dat_s       <= 2'b00;
            since_edge  <= 8'hFF;
            in_first    <= 1'b0;
            half1       <= 1'b0;
            state       <= S_HUNT;
            prev_j      <= 1'b0;
            shift       <= 7'd0;
            bit_n       <= 3'd0;
            byte_n      <= 8'd0;
            first_byte  <= 1'b0;
            rx_byte     <= 8'd0;
            rx_valid    <= 1'b0;
            rx_start    <= 1'b0;
            TS_C_strobe <= 1'b0;
            code_err    <= 1'b0;
            abort       <= 1'b0;
            overrun     <= 1'b0;
        end else begin
            clk_s <= {clk_s[1:0], line_clk};
            dat_s <= {dat_s[0], line_data};

            TS_C_strobe <= 1'b0;
            code_err    <= 1'b0;
            abort       <= 1'b0;
            overrun     <= 1'b0;

            if (rx_valid && rx_ready)
                rx_valid <= 1'b0;

            // Bit-cell timing from the forwarded clock
            if (rise || fall) begin
                since_edge <= 8'd0;
                in_first   <= rise;
            end else if (since_edge != 8'hFF)
                since_edge <= since_edge + 1'b1;

            if (sample && in_first)
                half1 <= dat_s[1];

            // One symbol per bit cell
            if (sym_done) begin
                prev_j <= is_j;
                case (state)
                    S_HUNT: begin
                        if (prev_j && is_k) begin            // J K: a frame starts
                            state       <= S_RECV;
                            bit_n       <= 3'd0;
                            byte_n      <= 8'd0;
                            first_byte  <= 1'b1;
                            TS_C_strobe <= 1'b1;
                        end
                    end
                    S_RECV: begin
                        if (!is_data) begin                  // J or K inside a frame
                            code_err <= 1'b1;
                            abort    <= 1'b1;
                            state    <= S_HUNT;
                        end else if (bit_n != 3'd7) begin
                            shift <= {shift[5:0], data_bit};
                            bit_n <= bit_n + 1'b1;
                        end else begin                       // byte complete
                            if (rx_valid && !rx_ready)
                                overrun <= 1'b1;
                            rx_byte    <= {shift, data_bit};
                            rx_valid   <= 1'b1;
                            rx_start   <= first_byte;
                            first_byte <= 1'b0;
                            bit_n      <= 3'd0;
                            if (byte_n == FRAME_BYTES - 1)
                                state <= S_HUNT;
                            else
                                byte_n <= byte_n + 1'b1;
                        end
                    end
                endcase
            end
        end
    end

endmodule
