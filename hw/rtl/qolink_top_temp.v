`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: Rose-Hulman Institute of Technology QOLink Team
// Engineer: Joshua Doyle
//
// Create Date: 12/13/2026
// Design Name: QOLink top level with the temporary register block
// Module Name: qolink_top_temp
// Project Name: QOLink
// Target Devices: Nexys A7-100T (XC7A100T)
// Tool Versions: Vivado 2024.2
// Description: Same as qolink_top, but with qolink_regs_temp (full driver
//              register map, internal loopback) in place of qolink_regs, and
//              qolink_link_temp driving the link on Pmod header JA, pinned out
//              like the qolink_board PCB (origin/ag/pmod-pcb, 12/12/2026).
//              TEMPORARY: built by hw/boards/nexys_a7_100t/build_temp.tcl with
//              nexys_a7_100t_temp.xdc.
//
// Dependencies: qolink_cpu.vhd, qolink_regs_temp.v, qolink_frame_fifo_temp.v,
//               qolink_link_temp.v and the modules it uses
//
// Revision:
// Revision 0.01 - File Created
// Revision 0.02 - Link on Pmod JA
// Additional Comments:
//   Pmod JA, same pin numbers as the PCB's J1:
//     1 clk+ (out)   2 dat+ (out)   3 X-over        4 ~link_en   5 GND  6 VCC
//     7 clk- (out)   8 dat- (out)   9 dat_in        10 clk_in   11 GND 12 VCC
//   Jumper wires, board A <-> board B:  A1 -> B10,  A2 -> B9,  B1 -> A10,
//   B2 -> A9,  A5 <-> B5 (ground).  One board looped to itself: 1 -> 10, 2 -> 9.
//   clk-/dat- are the inverted outputs for the PCB's line drivers. X-over is
//   held 0 and ~link_en 0 (link enabled): the PCB team should confirm these.
//////////////////////////////////////////////////////////////////////////////////

module qolink_top_temp (
    input  clk,            // 100 MHz board oscillator
    input  cpu_resetn,     // CPU RESET button, low while pressed
    input  uart_rxd,       // USB-UART: PC -> FPGA
    output uart_txd,       // USB-UART: FPGA -> PC
    output led_heartbeat,  // blinks while the design is running

    // Link, Pmod JA
    output pmod_clk_p,     // JA1  forwarded clock out
    output pmod_dat_p,     // JA2  Manchester data out
    output pmod_xover,     // JA3  PCB crossover relay (held 0)
    output pmod_link_en_n, // JA4  PCB link enable, active low (held 0 = enabled)
    output pmod_clk_n,     // JA7  inverted clock out
    output pmod_dat_n,     // JA8  inverted data out
    input  pmod_dat_in,    // JA9  data in
    input  pmod_clk_in     // JA10 clock in
);

    // Reset synchronizer (as in qolink_top)
    reg [1:0] rst_sync = 2'b00;

    always @(posedge clk or negedge cpu_resetn) begin
        if (!cpu_resetn)
            rst_sync <= 2'b00;
        else
            rst_sync <= {rst_sync[0], 1'b1};
    end

    wire rst_n = rst_sync[1];

    // XBUS (Wishbone), names from the CPU's point of view
    wire [31:0] xbus_adr;
    wire [31:0] xbus_wdat;
    wire [31:0] xbus_rdat;
    wire [3:0]  xbus_sel;
    wire        xbus_we;
    wire        xbus_stb;
    wire        xbus_cyc;
    wire        xbus_ack;
    wire        xbus_err;

    qolink_cpu cpu (
        .clk_i       (clk),
        .rstn_i      (rst_n),
        .uart0_txd_o (uart_txd),
        .uart0_rxd_i (uart_rxd),
        .xbus_adr_o  (xbus_adr),
        .xbus_dat_o  (xbus_wdat),
        .xbus_we_o   (xbus_we),
        .xbus_sel_o  (xbus_sel),
        .xbus_stb_o  (xbus_stb),
        .xbus_cyc_o  (xbus_cyc),
        .xbus_dat_i  (xbus_rdat),
        .xbus_ack_i  (xbus_ack),
        .xbus_err_i  (xbus_err)
    );

    // Register block <-> link
    wire         link_reset, link_tx_valid, link_tx_ready, link_rx_valid;
    wire [1:0]   link_tx_class, link_rx_class;
    wire [5:0]   link_rx_seq;
    wire [255:0] link_tx_payload, link_rx_payload;
    wire [31:0]  link_tx_delay, link_rx_delay, link_line_delay;
    wire [17:0]  link_credits;
    wire         link_signal, link_partner, link_ldv, link_cto;
    wire         link_crc_error, link_aborted;
    wire         line_dat, line_clk;

    qolink_regs_temp #(.BASE_ADDR(32'hF000_0000)) regs (
        .clk      (clk),
        .rst_n    (rst_n),
        .wb_adr_i (xbus_adr),
        .wb_dat_i (xbus_wdat),
        .wb_dat_o (xbus_rdat),
        .wb_we_i  (xbus_we),
        .wb_sel_i (xbus_sel),
        .wb_stb_i (xbus_stb),
        .wb_cyc_i (xbus_cyc),
        .wb_ack_o (xbus_ack),
        .wb_err_o (xbus_err),

        .link_reset            (link_reset),
        .link_loopback         (),
        .link_tx_valid         (link_tx_valid),
        .link_tx_ready         (link_tx_ready),
        .link_tx_class         (link_tx_class),
        .link_tx_seq           (),            // the framer numbers frames itself
        .link_tx_payload       (link_tx_payload),
        .link_tx_delay         (link_tx_delay),
        .link_rx_valid         (link_rx_valid),
        .link_rx_class         (link_rx_class),
        .link_rx_seq           (link_rx_seq),
        .link_rx_payload       (link_rx_payload),
        .link_rx_delay         (link_rx_delay),
        .link_rx_free          (),
        .link_credits          (link_credits),
        .link_signal_detected  (link_signal),
        .link_partner_seen     (link_partner),
        .link_line_delay_valid (link_ldv),
        .link_credit_timeout   (link_cto),
        .link_line_delay       (link_line_delay),
        .link_crc_error        (link_crc_error),
        .link_aborted          (link_aborted)
    );

    //--------------------------------------------------------------------------
    // Link: framer -> encoder -> Pmod, Pmod -> decoder -> deframer
    //--------------------------------------------------------------------------
    qolink_link_temp link (
        .clk                   (clk),
        .rst_n                 (rst_n),
        .link_reset            (link_reset),
        .link_tx_valid         (link_tx_valid),
        .link_tx_ready         (link_tx_ready),
        .link_tx_class         (link_tx_class),
        .link_tx_payload       (link_tx_payload),
        .link_tx_delay         (link_tx_delay),
        .link_rx_valid         (link_rx_valid),
        .link_rx_class         (link_rx_class),
        .link_rx_seq           (link_rx_seq),
        .link_rx_payload       (link_rx_payload),
        .link_rx_delay         (link_rx_delay),
        .link_credits          (link_credits),
        .link_signal_detected  (link_signal),
        .link_partner_seen     (link_partner),
        .link_line_delay_valid (link_ldv),
        .link_credit_timeout   (link_cto),
        .link_line_delay       (link_line_delay),
        .link_crc_error        (link_crc_error),
        .link_aborted          (link_aborted),
        .line_data_out         (line_dat),
        .line_clk_out          (line_clk),
        .line_data_in          (pmod_dat_in),
        .line_clk_in           (pmod_clk_in)
    );

    assign pmod_clk_p     =  line_clk;
    assign pmod_clk_n     = ~line_clk;
    assign pmod_dat_p     =  line_dat;
    assign pmod_dat_n     = ~line_dat;
    assign pmod_xover     = 1'b0;
    assign pmod_link_en_n = 1'b0;

    // Heartbeat LED: 0.67 s on, 0.67 s off
    reg [26:0] hb_count = 27'd0;

    always @(posedge clk)
        hb_count <= hb_count + 1'b1;

    assign led_heartbeat = hb_count[26];

endmodule
