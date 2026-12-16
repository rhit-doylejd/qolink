`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: Rose-Hulman Institute of Technology QOLink Team
// Engineer: Joshua Doyle (temporary stand-in for Eric Steuber's encoder.v)
//
// Create Date: 12/13/2026
// Design Name: QOLink Manchester encoder (TEMPORARY)
// Module Name: encoder_temp
// Project Name: QOLink
// Target Devices: Nexys A7-100T (XC7A100T)
// Tool Versions: Vivado 2024.2
// Description: Same ports as hw/rtl/encoder.v on origin/jumper-link-demo, so
//              the real encoder can replace this file. Takes bytes from the
//              framer and sends them as Manchester bits, MSB first, with a
//              forwarded clock. Sends idle between frames and a start symbol
//              (J then K) before each frame.
//              TEMPORARY: Eric's encoder.v replaces this file.
//
// Dependencies: none (sits between framer_new_temp.v and the Pmod pins)
//
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
//   Line coding, per bit cell of 2 * CLKS_PER_HALF clocks:
//     line_clk  high in the first half, low in the second half
//     data 1    first half 0, second half 1   (IEEE 802.3: low -> high)
//     data 0    first half 1, second half 0   (high -> low)
//     J         1, 1   (code violation, only in the start symbol)
//     K / idle  0, 0   (code violation)
//   A frame on the line: J K, then every framer byte MSB first, then idle.
//   CLKS_PER_HALF = 25 at 100 MHz: 4 Mbaud, 2 Mbit/s (spec v1 minimum rate).
//   The clock runs all the time after reset, so the receiver can detect
//   the signal even when no frame is being sent.
//////////////////////////////////////////////////////////////////////////////////

module encoder_temp #(
    parameter CLKS_PER_HALF = 25     // clocks per half bit cell (25 = 2 Mbps at 100 MHz)
)(
    input  wire       clk,           // 100 MHz system clock
    input  wire       reset,         // active-high reset, same as framer_new

    // From the framer
    input  wire [7:0] tx_byte,       // byte to send
    input  wire       tx_valid,      // framer has a byte ready
    input  wire       tx_start,      // this byte is a frame's header
    output wire       tx_ready,      // encoder takes the byte this cycle

    // To the Pmod pins
    output reg        line_data,     // Manchester data
    output reg        line_clk       // forwarded clock
);

    localparam [1:0] S_IDLE = 2'd0, S_J = 2'd1, S_K = 2'd2, S_DATA = 2'd3;

    reg [7:0] count;                 // clocks within the current half
    reg       half;                  // 0 = first half, 1 = second half
    reg [1:0] state;
    reg [7:0] shift;                 // bits of the current byte still to send, MSB first
    reg [2:0] bit_n;                 // bit of the current byte being sent, 0..7
    reg       first, second;         // the two halves of the current symbol

    wire half_end = (count == CLKS_PER_HALF - 1);
    wire bit_end  = half_end && half;

    // Take a byte at the end of K (the header) or at the end of a byte's last
    // bit (the next byte of the same frame).
    wire take = bit_end && tx_valid &&
                ((state == S_K) || (state == S_DATA && bit_n == 3'd7 && !tx_start));

    assign tx_ready = take;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            count     <= 8'd0;
            half      <= 1'b0;
            state     <= S_IDLE;
            shift     <= 8'd0;
            bit_n     <= 3'd0;
            first     <= 1'b0;
            second    <= 1'b0;
            line_data <= 1'b0;
            line_clk  <= 1'b0;
        end else begin
            // Registered outputs (one clock behind the symbol, both the same)
            line_clk  <= !half;
            line_data <= half ? second : first;

            if (!half_end)
                count <= count + 1'b1;
            else begin
                count <= 8'd0;
                half  <= !half;
            end

            if (bit_end) begin
                case (state)
                    S_IDLE: begin
                        if (tx_valid && tx_start) begin
                            state <= S_J;  first <= 1'b1; second <= 1'b1;
                        end else begin
                            first <= 1'b0; second <= 1'b0;
                        end
                    end
                    S_J: begin
                        state <= S_K;  first <= 1'b0; second <= 1'b0;
                    end
                    S_K: begin
                        if (take) begin
                            state  <= S_DATA;
                            bit_n  <= 3'd0;
                            shift  <= {tx_byte[6:0], 1'b0};
                            first  <= !tx_byte[7];
                            second <=  tx_byte[7];
                        end else begin
                            state <= S_IDLE; first <= 1'b0; second <= 1'b0;
                        end
                    end
                    S_DATA: begin
                        if (bit_n != 3'd7) begin
                            bit_n  <= bit_n + 1'b1;
                            shift  <= {shift[6:0], 1'b0};
                            first  <= !shift[7];
                            second <=  shift[7];
                        end else if (take) begin                // next byte, same frame
                            bit_n  <= 3'd0;
                            shift  <= {tx_byte[6:0], 1'b0};
                            first  <= !tx_byte[7];
                            second <=  tx_byte[7];
                        end else if (tx_valid && tx_start) begin // next frame right away
                            state <= S_J;  first <= 1'b1; second <= 1'b1;
                        end else begin                          // frame done
                            state <= S_IDLE; first <= 1'b0; second <= 1'b0;
                        end
                    end
                endcase
            end
        end
    end

endmodule
