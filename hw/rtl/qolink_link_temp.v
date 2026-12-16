`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: Rose-Hulman Institute of Technology QOLink Team
// Engineer: Joshua Doyle
//
// Create Date: 12/13/2026
// Design Name: QOLink two-board link (TEMPORARY)
// Module Name: qolink_link_temp
// Project Name: QOLink
// Target Devices: Nexys A7-100T (XC7A100T)
// Tool Versions: Vivado 2024.2
// Description: Connects the link port of qolink_regs_temp to the line:
//                TX: link_tx_* -> framer_new_temp -> encoder_temp -> pins
//                RX: pins -> decoder_temp -> deframer_new_temp -> link_rx_*
//              and reports a simple link status. Enough for the two-board
//              message demo over jumper wires.
//              TEMPORARY: the team's credit/control-frame logic replaces it.
//
// Dependencies: framer_new_temp.v, deframer_new_temp.v, crc32_byte_new_temp.v,
//               encoder_temp.v, decoder_temp.v
//
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
//   Simplifications against spec v1 (all for the team to replace):
//   - No credits or control frames. Frames go out as soon as the framer is
//     free. The receiver drops a frame whose RX FIFO is full (counted as
//     aborted). The message demo sends little enough that this never happens.
//   - No slot cycle: one frame at a time, High first (chosen in qolink_regs_temp).
//   - Signal detected = the partner's forwarded clock is toggling. Partner seen
//     and line delay valid follow it. Line delay reads 0.
//   - Credits reported to the driver are the spec v1 receive buffer sizes.
//   - The 3-byte TX delay field carries the time the frame waited in the TX
//     FIFO, in 80 ns ticks; the receiver adds its own RX FIFO wait.
//////////////////////////////////////////////////////////////////////////////////

module qolink_link_temp #(
    parameter CLKS_PER_HALF = 25      // 4 Mbaud at 100 MHz
)(
    input             clk,
    input             rst_n,

    // ---- From / to qolink_regs_temp ----
    input             link_reset,
    input             link_tx_valid,
    output            link_tx_ready,
    input      [1:0]  link_tx_class,
    input      [255:0] link_tx_payload,
    input      [31:0] link_tx_delay,
    output            link_rx_valid,
    output     [1:0]  link_rx_class,
    output     [5:0]  link_rx_seq,
    output     [255:0] link_rx_payload,
    output     [31:0] link_rx_delay,
    output     [17:0] link_credits,
    output            link_signal_detected,
    output            link_partner_seen,
    output            link_line_delay_valid,
    output            link_credit_timeout,
    output     [31:0] link_line_delay,
    output            link_crc_error,
    output            link_aborted,

    // ---- Line ----
    output            line_data_out,
    output            line_clk_out,
    input             line_data_in,
    input             line_clk_in
);

    // Active-high resets, as the team's modules use. A link reset restarts
    // the framer's sequence numbers and drops any half-received frame.
    reg  link_reset_q;
    always @(posedge clk or negedge rst_n)
        if (!rst_n) link_reset_q <= 1'b0;
        else        link_reset_q <= link_reset;

    wire tx_reset = !rst_n || link_reset_q;

    //--------------------------------------------------------------------------
    // TX: one frame at a time
    //--------------------------------------------------------------------------
    wire        framer_busy;
    wire [7:0]  tx_byte;
    wire        tx_valid, tx_start, tx_ready;

    // Start the framer as soon as it is idle and a frame is offered. The
    // framer copies class, payload and timestamps on start, so the frame can
    // leave the TX FIFO in the same clock.
    wire start = link_tx_valid && !framer_busy && !tx_reset;
    assign link_tx_ready = start;

    reg [31:0] tx_delay_q;            // framer reads current_timestamp 2 clocks after start
    always @(posedge clk) if (start) tx_delay_q <= link_tx_delay;

    framer_new_temp u_framer (
        .clk               (clk),
        .reset             (tx_reset),
        .start             (start),
        .busy              (framer_busy),
        .done              (),
        .packet_class      (link_tx_class),
        .timestamp         (48'd0),                   // TX delay = current - 0
        .current_timestamp ({16'd0, start ? link_tx_delay : tx_delay_q}),
        .timestamp_req     (),
        .payload           (link_tx_payload),
        .transmit_data     (tx_byte),
        .transmit_start    (tx_start),
        .transmit_valid    (tx_valid),
        .transmit_ready    (tx_ready)
    );

    encoder_temp #(.CLKS_PER_HALF(CLKS_PER_HALF)) u_encoder (
        .clk       (clk),
        .reset     (!rst_n),          // keep the line clock running through link resets
        .tx_byte   (tx_byte),
        .tx_valid  (tx_valid),
        .tx_start  (tx_start),
        .tx_ready  (tx_ready),
        .line_data (line_data_out),
        .line_clk  (line_clk_out)
    );

    //--------------------------------------------------------------------------
    // RX
    //--------------------------------------------------------------------------
    wire [7:0] rx_byte;
    wire       rx_valid, rx_start, rx_ready;
    wire       dec_abort, dec_code_err;
    wire       deframer_error;
    wire [23:0] rx_delay24;

    decoder_temp #(.FRAME_BYTES(40), .SAMPLE_DELAY(CLKS_PER_HALF / 2)) u_decoder (
        .clk         (clk),
        .reset       (!rst_n),
        .line_data   (line_data_in),
        .line_clk    (line_clk_in),
        .rx_byte     (rx_byte),
        .rx_valid    (rx_valid),
        .rx_start    (rx_start),
        .rx_ready    (rx_ready),
        .TS_C_strobe (),
        .code_err    (dec_code_err),
        .abort       (dec_abort),
        .overrun     ()
    );

    // The deframer has no abort input: reset it when the decoder drops a frame
    reg rx_reset_q;
    always @(posedge clk or negedge rst_n)
        if (!rst_n) rx_reset_q <= 1'b1;
        else        rx_reset_q <= dec_abort || link_reset;

    deframer_new_temp u_deframer (
        .clk           (clk),
        .reset         (rx_reset_q),
        .busy          (),
        .done          (),
        .error         (deframer_error),
        .class         (link_rx_class),
        .sequence      (link_rx_seq),
        .delay         (rx_delay24),
        .payload       (link_rx_payload),
        .packet_valid  (link_rx_valid),
        .packet_ready  (1'b1),        // qolink_regs_temp always takes it (or counts a drop)
        .receive_data  (rx_byte),
        .receive_start (rx_start),
        .receive_valid (rx_valid),
        .receive_ready (rx_ready)
    );

    assign link_rx_delay  = {8'd0, rx_delay24};
    assign link_crc_error = deframer_error;
    assign link_aborted   = dec_abort;

    //--------------------------------------------------------------------------
    // Link status: the partner's clock has toggled within the last 1024 clocks
    // (a bit cell is 2 * CLKS_PER_HALF = 50 clocks)
    //--------------------------------------------------------------------------
    reg [2:0]  clk_in_s;
    reg [10:0] quiet;                 // clocks since the last edge, saturating

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            clk_in_s <= 3'b000;
            quiet    <= 11'h7FF;
        end else begin
            clk_in_s <= {clk_in_s[1:0], line_clk_in};
            if (clk_in_s[2] != clk_in_s[1])
                quiet <= 11'd0;
            else if (quiet != 11'h7FF)
                quiet <= quiet + 1'b1;
        end
    end

    wire signal = (quiet < 11'd1024);

    assign link_signal_detected  = signal;
    assign link_partner_seen     = signal;
    assign link_line_delay_valid = signal;
    assign link_credit_timeout   = 1'b0;
    assign link_line_delay       = 32'd0;
    assign link_credits          = {6'd32, 6'd16, 6'd16};   // {High, Medium, Low}

endmodule
