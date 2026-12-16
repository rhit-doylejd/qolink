`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: Rose-Hulman Institute of Technology QOLink Team
// Engineer: Joshua Doyle
//
// Create Date: 12/13/2026
// Design Name: Testbench for the temporary register block
// Module Name: qolink_regs_temp_tb
// Project Name: QOLink
// Target Devices: simulation only
// Tool Versions: Vivado 2024.2 (xsim)
// Description: Self-checking testbench for qolink_regs_temp. Acts as the
//              NEORV32 XBUS master (stb for one cycle, cyc until ack/err) and
//              as the link. Checks the register map, big-endian payload order,
//              loopback, sequence numbers, priority, back-pressure, link reset,
//              the link port and the error counters. Prints PASS or FAIL.
//              Run: hw/sim/run_regs_temp_sim.tcl
//
// Dependencies: qolink_regs_temp.v, qolink_frame_fifo_temp.v
//
// Revision:
// Revision 0.01 - File Created
//////////////////////////////////////////////////////////////////////////////////

module qolink_regs_temp_tb;

    reg clk   = 1'b0;
    reg rst_n = 1'b0;
    always #5 clk = ~clk;   // 100 MHz

    // Bus master
    reg  [31:0] adr  = 32'h0;
    reg  [31:0] wdat = 32'h0;
    reg         we   = 1'b0;
    reg  [3:0]  sel  = 4'h0;
    reg         stb  = 1'b0;
    reg         cyc  = 1'b0;
    wire [31:0] rdat;
    wire        ack;
    wire        err;

    // Link side
    wire         link_reset;
    wire         link_loopback;
    wire         link_tx_valid;
    reg          link_tx_ready = 1'b0;
    wire [1:0]   link_tx_class;
    wire [5:0]   link_tx_seq;
    wire [255:0] link_tx_payload;
    wire [31:0]  link_tx_delay;
    reg          link_rx_valid = 1'b0;
    reg  [1:0]   link_rx_class = 2'd0;
    reg  [5:0]   link_rx_seq   = 6'd0;
    reg  [255:0] link_rx_payload = 256'd0;
    reg  [31:0]  link_rx_delay = 32'd0;
    wire [17:0]  link_rx_free;
    reg  [17:0]  link_credits = 18'd0;
    reg          link_signal_detected  = 1'b0;
    reg          link_partner_seen     = 1'b0;
    reg          link_line_delay_valid = 1'b0;
    reg          link_credit_timeout   = 1'b0;
    reg  [31:0]  link_line_delay       = 32'd0;
    reg          link_crc_error        = 1'b0;
    reg          link_aborted          = 1'b0;

    qolink_regs_temp #(.BASE_ADDR(32'hF000_0000)) dut (
        .clk(clk), .rst_n(rst_n),
        .wb_adr_i(adr), .wb_dat_i(wdat), .wb_dat_o(rdat), .wb_we_i(we),
        .wb_sel_i(sel), .wb_stb_i(stb), .wb_cyc_i(cyc),
        .wb_ack_o(ack), .wb_err_o(err),
        .link_reset(link_reset), .link_loopback(link_loopback),
        .link_tx_valid(link_tx_valid), .link_tx_ready(link_tx_ready),
        .link_tx_class(link_tx_class), .link_tx_seq(link_tx_seq),
        .link_tx_payload(link_tx_payload), .link_tx_delay(link_tx_delay),
        .link_rx_valid(link_rx_valid), .link_rx_class(link_rx_class),
        .link_rx_seq(link_rx_seq), .link_rx_payload(link_rx_payload),
        .link_rx_delay(link_rx_delay), .link_rx_free(link_rx_free),
        .link_credits(link_credits),
        .link_signal_detected(link_signal_detected),
        .link_partner_seen(link_partner_seen),
        .link_line_delay_valid(link_line_delay_valid),
        .link_credit_timeout(link_credit_timeout),
        .link_line_delay(link_line_delay),
        .link_crc_error(link_crc_error), .link_aborted(link_aborted)
    );

    // Register addresses (qolink-registers.ads)
    localparam [31:0] BASE         = 32'hF000_0000;
    localparam [31:0] SCRATCH      = BASE + 32'h00;
    localparam [31:0] LINK_CTRL    = BASE + 32'h04;
    localparam [31:0] LINK_STATUS  = BASE + 32'h08;
    localparam [31:0] TX_STATUS    = BASE + 32'h0C;
    localparam [31:0] TX_COMMIT    = BASE + 32'h10;
    localparam [31:0] TX_PAYLOAD   = BASE + 32'h14;
    localparam [31:0] RX_STATUS    = BASE + 32'h34;
    localparam [31:0] RX_POP       = BASE + 32'h38;
    localparam [31:0] RX_PAYLOAD   = BASE + 32'h3C;
    localparam [31:0] RX_META      = BASE + 32'h5C;
    localparam [31:0] RX_LATENCY   = BASE + 32'h60;
    localparam [31:0] ERROR_COUNTS = BASE + 32'h64;
    localparam [31:0] LINE_DELAY   = BASE + 32'h68;
    localparam [31:0] RX_DIRECT    = BASE + 32'h6C;

    localparam [31:0] LOW = 0, MEDIUM = 1, HIGH = 2;

    localparam [1:0] RESP_ACK = 2'd0, RESP_ERR = 2'd1, RESP_TIMEOUT = 2'd2;

    reg  [1:0]  resp;
    reg  [31:0] rd;
    integer     failures = 0;
    integer     i, n, accepted;
    reg  [5:0]  seq6;

    //--------------------------------------------------------------------------
    // One XBUS transfer (same as qolink_regs_tb)
    //--------------------------------------------------------------------------
    task bus_transfer(input [31:0] a, input w, input [31:0] d, input [3:0] s);
        integer cycles;
        begin
            @(posedge clk);
            adr <= a;  we <= w;  wdat <= d;  sel <= s;
            cyc <= 1'b1;
            stb <= 1'b1;
            @(posedge clk);
            stb <= 1'b0;
            cycles = 0;
            while (!ack && !err && cycles < 16) begin
                @(posedge clk);
                cycles = cycles + 1;
            end
            if      (ack) resp = RESP_ACK;
            else if (err) resp = RESP_ERR;
            else          resp = RESP_TIMEOUT;
            rd = rdat;
            cyc <= 1'b0;
            we  <= 1'b0;
            sel <= 4'h0;
        end
    endtask

    task fail(input [8*48-1:0] what);
        begin
            $display("  FAIL: %0s", what);
            failures = failures + 1;
        end
    endtask

    task wr(input [31:0] a, input [31:0] d);
        begin
            bus_transfer(a, 1'b1, d, 4'hF);
            if (resp != RESP_ACK) begin
                $display("  write %h <= %h: response %0d, expected ack", a, d, resp);
                failures = failures + 1;
            end
        end
    endtask

    task wr_err(input [31:0] a, input [31:0] d);
        begin
            bus_transfer(a, 1'b1, d, 4'hF);
            if (resp != RESP_ERR) begin
                $display("  write %h <= %h: response %0d, expected bus error", a, d, resp);
                failures = failures + 1;
            end
        end
    endtask

    task rd_err(input [31:0] a);
        begin
            bus_transfer(a, 1'b0, 32'h0, 4'hF);
            if (resp != RESP_ERR) begin
                $display("  read  %h: response %0d, expected bus error", a, resp);
                failures = failures + 1;
            end
        end
    endtask

    task rd_val(input [31:0] a);
        begin
            bus_transfer(a, 1'b0, 32'h0, 4'hF);
            if (resp != RESP_ACK) begin
                $display("  read  %h: response %0d, expected ack", a, resp);
                failures = failures + 1;
            end
        end
    endtask

    task check(input [31:0] a, input [31:0] expected);
        begin
            rd_val(a);
            if (rd !== expected) begin
                $display("  read  %h = %h, expected %h", a, rd, expected);
                failures = failures + 1;
            end
        end
    endtask

    task wait_clocks(input integer k);
        begin
            repeat (k) @(posedge clk);
        end
    endtask

    // Word w of a payload whose byte i is (seed + i), big-endian
    function [31:0] pattern(input [7:0] seed, input integer w);
        reg [7:0] b;
        begin
            b = seed + 4*w;
            pattern = {b, b + 8'd1, b + 8'd2, b + 8'd3};
        end
    endfunction

    // Stage a payload with that pattern
    task stage(input [7:0] seed);
        integer w;
        begin
            for (w = 0; w < 8; w = w + 1)
                wr(TX_PAYLOAD + 4*w, pattern(seed, w));
        end
    endtask

    // Check the popped payload against the same pattern
    task check_payload(input [7:0] seed);
        integer w;
        begin
            for (w = 0; w < 8; w = w + 1)
                check(RX_PAYLOAD + 4*w, pattern(seed, w));
        end
    endtask

    function [31:0] meta(input [1:0] cls, input [5:0] seq);
        meta = {18'd0, seq, 6'd0, cls};
    endfunction

    //--------------------------------------------------------------------------
    // Tests
    //--------------------------------------------------------------------------
    initial begin
        #100 rst_n = 1'b1;
        wait_clocks(5);

        $display("1. Scratch and bus errors");
        wr(SCRATCH, 32'hDEAD_BEEF);
        check(SCRATCH, 32'hDEAD_BEEF);
        bus_transfer(SCRATCH, 1'b1, 32'h0000_0055, 4'b0001);   // byte write
        check(SCRATCH, 32'hDEAD_BE55);
        rd_err(BASE + 32'h70);              // past the map
        wr_err(LINK_STATUS, 32'h1);         // read-only
        rd_err(TX_COMMIT);                  // write-only
        rd_err(TX_PAYLOAD);
        wr_err(RX_POP, LOW);                // nothing waiting

        $display("2. Loopback off, no link: link down, nothing moves");
        check(LINK_STATUS, 32'h0);
        check(TX_STATUS, 32'h0);
        check(RX_STATUS, 32'h0);

        $display("3. Loopback on + reset: link up, credits = free RX slots");
        wr(LINK_CTRL, 32'h3);
        check(LINK_CTRL, 32'h1);            // reset bit reads 0
        check(LINK_STATUS, 32'h7);
        check(TX_STATUS, {5'd0, 3'b000, 2'd0, 6'd32, 2'd0, 6'd16, 2'd0, 6'd16});
        check(LINE_DELAY, 32'h0);

        $display("4. One High frame: big-endian payload, class, sequence 0");
        stage(8'h00);
        wr(TX_COMMIT, HIGH);
        wait_clocks(8);
        check(RX_STATUS, 32'h4);
        check(TX_STATUS, {5'd0, 3'b000, 2'd0, 6'd31, 2'd0, 6'd16, 2'd0, 6'd16});
        wr(RX_POP, HIGH);
        check_payload(8'h00);
        check(RX_META, meta(2'd2, 6'd0));
        rd_val(RX_LATENCY);
        if (rd == 0 || rd > 100) fail("RX_LATENCY not a few 80 ns ticks");
        n = rd;
        check(RX_DIRECT, n);
        check(RX_STATUS, 32'h0);

        $display("5. Second High frame gets sequence 1; class 3 rejected");
        stage(8'h40);
        wr(TX_COMMIT, HIGH);
        wr_err(TX_COMMIT, 32'd3);
        wait_clocks(8);
        wr(RX_POP, HIGH);
        check_payload(8'h40);
        check(RX_META, meta(2'd2, 6'd1));
        wr_err(RX_POP, 32'd3);

        $display("6. One frame per class: all waiting, each pops on its own class");
        stage(8'h10); wr(TX_COMMIT, LOW);
        stage(8'h20); wr(TX_COMMIT, MEDIUM);
        stage(8'h30); wr(TX_COMMIT, HIGH);
        wait_clocks(8);
        check(RX_STATUS, 32'h7);
        wr(RX_POP, MEDIUM); check_payload(8'h20); check(RX_META, meta(2'd1, 6'd0));
        wr(RX_POP, LOW);    check_payload(8'h10); check(RX_META, meta(2'd0, 6'd0));
        wr(RX_POP, HIGH);   check_payload(8'h30); check(RX_META, meta(2'd2, 6'd2));
        check(RX_STATUS, 32'h0);

        $display("7. Back-pressure: Low takes 16 RX + 64 TX frames, then bus error");
        accepted = 0;
        for (i = 0; i < 100; i = i + 1) begin
            wr(TX_PAYLOAD, i);                  // word 0 = frame number
            bus_transfer(TX_COMMIT, 1'b1, LOW, 4'hF);
            if (resp == RESP_ACK) accepted = accepted + 1;
            wait_clocks(4);
        end
        $display("   accepted %0d", accepted);
        if (accepted != 80) fail("Low should accept exactly 80 frames");
        rd_val(TX_STATUS);
        if (rd[24] !== 1'b1)    fail("TX full Low not set");
        if (rd[5:0] !== 6'd0)   fail("Low credits not 0");
        for (i = 0; i < 80; i = i + 1) begin
            wr(RX_POP, LOW);
            check(RX_PAYLOAD, i);
            seq6 = i + 1;                              // Low already sent seq 0
            check(RX_META, meta(2'd0, seq6));
            wait_clocks(4);
        end
        check(RX_STATUS, 32'h0);
        check(TX_STATUS, {5'd0, 3'b000, 2'd0, 6'd32, 2'd0, 6'd16, 2'd0, 6'd16});

        $display("8. Link reset empties the FIFOs and restarts sequences at 0");
        stage(8'h50); wr(TX_COMMIT, MEDIUM); wr(TX_COMMIT, MEDIUM);
        wait_clocks(8);
        check(RX_STATUS, 32'h2);
        wr(LINK_CTRL, 32'h3);
        check(RX_STATUS, 32'h0);
        wr(TX_COMMIT, MEDIUM);
        wait_clocks(8);
        wr(RX_POP, MEDIUM);
        check(RX_META, meta(2'd1, 6'd0));

        $display("9. Loopback off: status and credits from the link inputs");
        wr(LINK_CTRL, 32'h0);
        link_signal_detected = 1; link_partner_seen = 1; link_line_delay_valid = 1;
        link_credits = {6'd7, 6'd5, 6'd3};
        link_line_delay = 32'd12;
        check(LINK_STATUS, 32'h7);
        check(TX_STATUS, {5'd0, 3'b000, 2'd0, 6'd7, 2'd0, 6'd5, 2'd0, 6'd3});
        check(LINE_DELAY, 32'd12);
        if (link_rx_free !== {6'd32, 6'd16, 6'd16}) fail("link_rx_free wrong");

        $display("10. Frame goes out on link_tx_* and waits for ready");
        stage(8'h60);
        wr(TX_COMMIT, MEDIUM);
        wait_clocks(8);
        if (link_tx_valid !== 1'b1)        fail("link_tx_valid not set");
        if (link_tx_class !== 2'd1)        fail("link_tx_class wrong");
        if (link_tx_seq   !== 6'd1)        fail("link_tx_seq wrong");
        if (link_tx_payload[255:224] !== 32'h60616263) fail("link_tx_payload word 0 wrong");
        if (link_tx_payload[31:0]    !== 32'h7C7D7E7F) fail("link_tx_payload word 7 wrong");
        check(RX_STATUS, 32'h0);           // not looped back
        @(posedge clk) link_tx_ready <= 1'b1;
        @(posedge clk) link_tx_ready <= 1'b0;
        wait_clocks(4);
        if (link_tx_valid !== 1'b0)        fail("link_tx_valid still set after ready");

        $display("11. Frame from link_rx_* lands in its class with its sequence");
        link_rx_payload = {8'hA0, 240'd0, 8'hAF};
        @(posedge clk) begin
            link_rx_valid <= 1'b1; link_rx_class <= 2'd0;
            link_rx_seq <= 6'd9;   link_rx_delay <= 32'd20;
        end
        @(posedge clk) link_rx_valid <= 1'b0;
        wait_clocks(2);
        check(RX_STATUS, 32'h1);
        wr(RX_POP, LOW);
        check(RX_PAYLOAD,        32'hA000_0000);
        check(RX_PAYLOAD + 4*7,  32'h0000_00AF);
        check(RX_META, meta(2'd0, 6'd9));
        rd_val(RX_LATENCY);
        if (rd < 20 || rd > 40) fail("RX_LATENCY should be link delay + a little");

        $display("12. Error counters");
        for (i = 0; i < 3; i = i + 1) begin
            @(posedge clk) link_crc_error <= 1'b1;
            @(posedge clk) link_crc_error <= 1'b0;
        end
        for (i = 0; i < 2; i = i + 1) begin
            @(posedge clk) link_aborted <= 1'b1;
            @(posedge clk) link_aborted <= 1'b0;
        end
        check(ERROR_COUNTS, 32'h0002_0003);
        link_signal_detected = 0;
        check(LINK_STATUS, 32'h6);

        $display("");
        if (failures == 0) $display("PASS");
        else               $display("FAIL (%0d failures)", failures);
        $finish;
    end

endmodule
