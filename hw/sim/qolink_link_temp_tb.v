`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: Rose-Hulman Institute of Technology QOLink Team
// Engineer: Joshua Doyle
//
// Create Date: 12/13/2026
// Design Name: Two-board link testbench (TEMPORARY)
// Module Name: qolink_link_temp_tb
// Project Name: QOLink
// Target Devices: simulation only
// Tool Versions: Vivado 2024.2 (xsim)
// Description: Two link ends (qolink_regs_temp + qolink_link_temp), "board A"
//              and "board B", wired to each other as with jumper wires. The
//              testbench is the CPU of both. Checks frames both ways (payload,
//              class, sequence), several classes at once, line errors, link
//              reset and an unplugged cable. Prints PASS or FAIL.
//              Run: hw/sim/run_link_temp_sim.tcl
//
// Dependencies: qolink_regs_temp.v, qolink_frame_fifo_temp.v, qolink_link_temp.v,
//               framer_new_temp.v, deframer_new_temp.v, crc32_byte_new_temp.v,
//               encoder_temp.v, decoder_temp.v
//
// Revision:
// Revision 0.01 - File Created
//////////////////////////////////////////////////////////////////////////////////

module qolink_link_temp_tb;

    reg clk   = 1'b0;
    reg rst_n = 1'b0;
    always #5 clk = ~clk;

    //--------------------------------------------------------------------------
    // One bus master, routed to board A (side 0) or board B (side 1)
    //--------------------------------------------------------------------------
    reg  [31:0] adr = 0, wdat = 0;
    reg         we = 0, stb = 0, cyc = 0;
    reg  [3:0]  sel = 0;
    reg         side = 0;
    wire [31:0] rdat_a, rdat_b;
    wire        ack_a, ack_b, err_a, err_b;
    wire [31:0] rdat = side ? rdat_b : rdat_a;
    wire        ack  = side ? ack_b  : ack_a;
    wire        err  = side ? err_b  : err_a;

    //--------------------------------------------------------------------------
    // Lines between the boards. corrupt_ab inverts A -> B data while set;
    // unplug_ab holds A -> B clock and data low.
    //--------------------------------------------------------------------------
    wire a_dat_out, a_clk_out, b_dat_out, b_clk_out;
    reg  corrupt_ab = 1'b0;
    reg  unplug_ab  = 1'b0;
    wire b_dat_in = unplug_ab ? 1'b0 : (a_dat_out ^ corrupt_ab);
    wire b_clk_in = unplug_ab ? 1'b0 : a_clk_out;
    wire a_dat_in = b_dat_out;
    wire a_clk_in = b_clk_out;

    board u_a (.clk(clk), .rst_n(rst_n),
               .adr(adr), .wdat(wdat), .we(we), .sel(sel),
               .stb(stb && !side), .cyc(cyc && !side),
               .rdat(rdat_a), .ack(ack_a), .err(err_a),
               .dat_out(a_dat_out), .clk_out(a_clk_out),
               .dat_in(a_dat_in), .clk_in(a_clk_in));

    board u_b (.clk(clk), .rst_n(rst_n),
               .adr(adr), .wdat(wdat), .we(we), .sel(sel),
               .stb(stb && side), .cyc(cyc && side),
               .rdat(rdat_b), .ack(ack_b), .err(err_b),
               .dat_out(b_dat_out), .clk_out(b_clk_out),
               .dat_in(b_dat_in), .clk_in(b_clk_in));

    //--------------------------------------------------------------------------
    // Registers
    //--------------------------------------------------------------------------
    localparam [31:0] BASE         = 32'hF000_0000;
    localparam [31:0] LINK_CTRL    = BASE + 32'h04;
    localparam [31:0] LINK_STATUS  = BASE + 32'h08;
    localparam [31:0] TX_COMMIT    = BASE + 32'h10;
    localparam [31:0] TX_PAYLOAD   = BASE + 32'h14;
    localparam [31:0] RX_STATUS    = BASE + 32'h34;
    localparam [31:0] RX_POP       = BASE + 32'h38;
    localparam [31:0] RX_PAYLOAD   = BASE + 32'h3C;
    localparam [31:0] RX_META      = BASE + 32'h5C;
    localparam [31:0] RX_LATENCY   = BASE + 32'h60;
    localparam [31:0] ERROR_COUNTS = BASE + 32'h64;
    localparam A = 1'b0, B = 1'b1;
    localparam [31:0] LOW = 0, MEDIUM = 1, HIGH = 2;

    reg  [1:0]  resp;          // 0 ack, 1 err, 2 timeout
    reg  [31:0] rd;
    integer     failures = 0;
    integer     i, k;

    task bus(input s, input [31:0] a, input w, input [31:0] d);
        integer cycles;
        begin
            @(posedge clk);
            side <= s; adr <= a; we <= w; wdat <= d; sel <= 4'hF;
            cyc <= 1'b1; stb <= 1'b1;
            @(posedge clk);
            stb <= 1'b0;
            cycles = 0;
            while (!ack && !err && cycles < 16) begin
                @(posedge clk);
                cycles = cycles + 1;
            end
            resp = ack ? 2'd0 : (err ? 2'd1 : 2'd2);
            rd   = rdat;
            cyc <= 1'b0; we <= 1'b0; sel <= 4'h0;
        end
    endtask

    task wr(input s, input [31:0] a, input [31:0] d);
        begin
            bus(s, a, 1'b1, d);
            if (resp != 0) begin
                $display("  %s write %h: response %0d", s ? "B" : "A", a, resp);
                failures = failures + 1;
            end
        end
    endtask

    task rdv(input s, input [31:0] a);
        begin
            bus(s, a, 1'b0, 32'h0);
            if (resp != 0) begin
                $display("  %s read %h: response %0d", s ? "B" : "A", a, resp);
                failures = failures + 1;
            end
        end
    endtask

    task check(input s, input [31:0] a, input [31:0] expected);
        begin
            rdv(s, a);
            if (rd !== expected) begin
                $display("  %s read %h = %h, expected %h", s ? "B" : "A", a, rd, expected);
                failures = failures + 1;
            end
        end
    endtask

    function [31:0] pattern(input [7:0] seed, input integer w);
        reg [7:0] b;
        begin
            b = seed + 4*w;
            pattern = {b, b + 8'd1, b + 8'd2, b + 8'd3};
        end
    endfunction

    task send(input s, input [7:0] seed, input [31:0] cls);
        integer w;
        begin
            for (w = 0; w < 8; w = w + 1)
                wr(s, TX_PAYLOAD + 4*w, pattern(seed, w));
            wr(s, TX_COMMIT, cls);
        end
    endtask

    // Wait up to max_us for a frame of class cls, pop it and check it
    task expect_frame(input s, input [31:0] cls, input [7:0] seed, input [5:0] seq,
                      input integer max_us);
        integer t, w;
        reg got;
        begin
            got = 0;
            for (t = 0; t < max_us && !got; t = t + 1) begin
                rdv(s, RX_STATUS);
                if (rd[cls]) got = 1;
                else repeat (90) @(posedge clk);
            end
            if (!got) begin
                $display("  %s: no %0d frame within %0d us", s ? "B" : "A", cls, max_us);
                failures = failures + 1;
            end else begin
                wr(s, RX_POP, cls);
                for (w = 0; w < 8; w = w + 1)
                    check(s, RX_PAYLOAD + 4*w, pattern(seed, w));
                check(s, RX_META, {18'd0, seq, 6'd0, cls[1:0]});
                rdv(s, RX_LATENCY);
                $display("  %s got class %0d seq %0d, latency %0d x 80 ns",
                         s ? "B" : "A", cls, seq, rd);
            end
        end
    endtask

    task wait_us(input integer n);
        begin
            repeat (n * 100) @(posedge clk);
        end
    endtask

    //--------------------------------------------------------------------------
    // Tests
    //--------------------------------------------------------------------------
    initial begin
        #100 rst_n = 1'b1;
        wait_us(2);

        $display("1. Real link (loopback off) on both boards, reset, link comes up");
        wr(A, LINK_CTRL, 32'h2);
        wr(B, LINK_CTRL, 32'h2);
        wait_us(30);
        check(A, LINK_STATUS, 32'h7);
        check(B, LINK_STATUS, 32'h7);

        $display("2. A -> B, one High frame");
        send(A, 8'h00, HIGH);
        expect_frame(B, HIGH, 8'h00, 6'd0, 500);

        $display("3. B -> A, one Low frame");
        send(B, 8'h80, LOW);
        expect_frame(A, LOW, 8'h80, 6'd0, 500);

        $display("4. A -> B, three Medium frames in order");
        send(A, 8'h10, MEDIUM);
        send(A, 8'h20, MEDIUM);
        send(A, 8'h30, MEDIUM);
        expect_frame(B, MEDIUM, 8'h10, 6'd0, 500);
        expect_frame(B, MEDIUM, 8'h20, 6'd1, 500);
        expect_frame(B, MEDIUM, 8'h30, 6'd2, 500);

        $display("5. Both directions at once, all classes");
        send(A, 8'h41, LOW);  send(A, 8'h42, MEDIUM); send(A, 8'h43, HIGH);
        send(B, 8'h51, LOW);  send(B, 8'h52, MEDIUM); send(B, 8'h53, HIGH);
        expect_frame(B, HIGH,   8'h43, 6'd1, 1000);
        expect_frame(B, MEDIUM, 8'h42, 6'd3, 1000);
        expect_frame(B, LOW,    8'h41, 6'd0, 1000);
        expect_frame(A, HIGH,   8'h53, 6'd0, 1000);
        expect_frame(A, MEDIUM, 8'h52, 6'd0, 1000);
        expect_frame(A, LOW,    8'h51, 6'd1, 1000);

        $display("6. Line error in the middle of a frame: dropped and counted");
        check(B, ERROR_COUNTS, 32'h0);
        send(A, 8'h60, HIGH);
        wait_us(80);                      // well into the payload
        corrupt_ab = 1'b1;
        wait_us(3);
        corrupt_ab = 1'b0;
        wait_us(200);
        check(B, RX_STATUS, 32'h0);
        rdv(B, ERROR_COUNTS);
        if (rd == 0) begin
            $display("  ERROR_COUNTS still 0 after a corrupted frame");
            failures = failures + 1;
        end else
            $display("  B ERROR_COUNTS = %h (aborted / CRC)", rd);
        send(A, 8'h70, HIGH);             // the next frame still gets through
        expect_frame(B, HIGH, 8'h70, 6'd3, 500);

        $display("7. Link reset on A restarts A's sequence numbers");
        wr(A, LINK_CTRL, 32'h2);
        send(A, 8'h90, HIGH);
        expect_frame(B, HIGH, 8'h90, 6'd0, 500);

        $display("8. Cable pulled: B loses the signal; plugged back: it returns");
        unplug_ab = 1'b1;
        wait_us(30);
        check(B, LINK_STATUS, 32'h0);
        check(A, LINK_STATUS, 32'h7);     // B -> A still connected
        unplug_ab = 1'b0;
        wait_us(30);
        check(B, LINK_STATUS, 32'h7);

        $display("");
        if (failures == 0) $display("PASS");
        else               $display("FAIL (%0d failures)", failures);
        $finish;
    end

    initial begin
        #20_000_000;
        $display("FAIL (testbench timeout)");
        $finish;
    end

endmodule

//------------------------------------------------------------------------------
// One board: register block + link, as in qolink_top_temp
//------------------------------------------------------------------------------
module board (
    input         clk, rst_n,
    input  [31:0] adr, wdat,
    input         we,
    input  [3:0]  sel,
    input         stb, cyc,
    output [31:0] rdat,
    output        ack, err,
    output        dat_out, clk_out,
    input         dat_in, clk_in
);
    wire         link_reset, link_tx_valid, link_tx_ready, link_rx_valid;
    wire [1:0]   link_tx_class, link_rx_class;
    wire [5:0]   link_tx_seq, link_rx_seq;
    wire [255:0] link_tx_payload, link_rx_payload;
    wire [31:0]  link_tx_delay, link_rx_delay, link_line_delay;
    wire [17:0]  link_credits;
    wire         sig, partner, ldv, cto, crc_err, aborted;

    qolink_regs_temp regs (
        .clk(clk), .rst_n(rst_n),
        .wb_adr_i(adr), .wb_dat_i(wdat), .wb_dat_o(rdat), .wb_we_i(we),
        .wb_sel_i(sel), .wb_stb_i(stb), .wb_cyc_i(cyc),
        .wb_ack_o(ack), .wb_err_o(err),
        .link_reset(link_reset), .link_loopback(),
        .link_tx_valid(link_tx_valid), .link_tx_ready(link_tx_ready),
        .link_tx_class(link_tx_class), .link_tx_seq(link_tx_seq),
        .link_tx_payload(link_tx_payload), .link_tx_delay(link_tx_delay),
        .link_rx_valid(link_rx_valid), .link_rx_class(link_rx_class),
        .link_rx_seq(link_rx_seq), .link_rx_payload(link_rx_payload),
        .link_rx_delay(link_rx_delay), .link_rx_free(),
        .link_credits(link_credits),
        .link_signal_detected(sig), .link_partner_seen(partner),
        .link_line_delay_valid(ldv), .link_credit_timeout(cto),
        .link_line_delay(link_line_delay),
        .link_crc_error(crc_err), .link_aborted(aborted));

    qolink_link_temp link (
        .clk(clk), .rst_n(rst_n),
        .link_reset(link_reset),
        .link_tx_valid(link_tx_valid), .link_tx_ready(link_tx_ready),
        .link_tx_class(link_tx_class), .link_tx_payload(link_tx_payload),
        .link_tx_delay(link_tx_delay),
        .link_rx_valid(link_rx_valid), .link_rx_class(link_rx_class),
        .link_rx_seq(link_rx_seq), .link_rx_payload(link_rx_payload),
        .link_rx_delay(link_rx_delay), .link_credits(link_credits),
        .link_signal_detected(sig), .link_partner_seen(partner),
        .link_line_delay_valid(ldv), .link_credit_timeout(cto),
        .link_line_delay(link_line_delay),
        .link_crc_error(crc_err), .link_aborted(aborted),
        .line_data_out(dat_out), .line_clk_out(clk_out),
        .line_data_in(dat_in), .line_clk_in(clk_in));
endmodule
