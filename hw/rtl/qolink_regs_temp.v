`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: Rose-Hulman Institute of Technology QOLink Team
// Engineer: Joshua Doyle
//
// Create Date: 12/13/2026
// Design Name: QOLink register block, ADR-0008 map (TEMPORARY stand-in)
// Module Name: qolink_regs_temp
// Project Name: QOLink
// Target Devices: Nexys A7-100T (XC7A100T)
// Tool Versions: Vivado 2024.2
// Description: Wishbone slave on the NEORV32 XBUS with the full driver register
//              map (ADR-0008 + 0x6C, spec v1), per-class TX and RX frame FIFOs
//              at the spec v1 depths, and internal loopback. Lets the Ada
//              driver, link_test, round_trip_self and message_demo_self run on
//              one board before the real framer/encoder/credits exist.
//              TEMPORARY: the real qolink_regs.v replaces this file.
//              Register map must match src/qolink/qolink-registers.ads.
//
// Dependencies: qolink_frame_fifo_temp.v
//
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
//   Offset       Register           Access
//   0x00         SCRATCH            R/W  bus sanity check
//   0x04         LINK_CTRL          R/W  [0] internal loopback, [1] link reset (self-clearing, reads 0)
//   0x08         LINK_STATUS        R    [0] signal detected, [1] partner seen,
//                                        [2] line delay valid, [3] credit timeout
//   0x0C         TX_STATUS          R    [5:0]/[13:8]/[21:16] credits Low/Medium/High,
//                                        [24]/[25]/[26] TX FIFO full Low/Medium/High
//   0x10         TX_COMMIT          W    [1:0] class: staged payload -> that TX FIFO.
//                                        Bus error if full or class = 3
//   0x14..0x30   TX_PAYLOAD[0..7]   W    staging, big-endian: word w = bytes 4w..4w+3,
//                                        byte 4w in bits [31:24]; word 0 = payload[255:224]
//   0x34         RX_STATUS          R    [0]/[1]/[2] frame waiting Low/Medium/High
//   0x38         RX_POP             W    [1:0] class: front frame -> view registers.
//                                        Bus error if empty or class = 3. Ack after 3 clocks
//   0x3C..0x58   RX_PAYLOAD[0..7]   R    payload of the last popped frame, same order
//   0x5C         RX_META            R    [1:0] class, [13:8] sequence
//   0x60         RX_LATENCY         R    TX delay + line delay + RX delay, 80 ns ticks
//   0x64         ERROR_COUNTS       R    [15:0] CRC errors, [31:16] aborted frames
//   0x68         LINE_DELAY         R    80 ns ticks (0 in loopback)
//   0x6C         RX_DIRECT_LATENCY  R    pop time - origin time, 80 ns ticks
//   Writes to read-only and reads of write-only registers answer with a bus error,
//   as does any other offset in the 4 KB window.
//
//   Class codes: 0 = Low, 1 = Medium, 2 = High, 3 = control (not allowed here).
//
//   Loopback (LINK_CTRL[0] = 1): every frame moves straight from its TX FIFO to
//   the same class's RX FIFO, High first, getting the class's next sequence
//   number. LINK_STATUS reads 0b0111, credits are this board's free RX slots.
//
//   Not loopback: frames go out on the link_tx_* port and come in on the
//   link_rx_* port, and the link status, credits and errors come from the
//   link_* inputs. qolink_top_temp ties those off (no link yet), so the link
//   reads as down.
//
//   One timestamp counter in 80 ns ticks (every 8 clocks at 100 MHz). Each RX
//   entry keeps an "origin" time: the commit time in loopback, or the arrival
//   time minus link_rx_delay from the link. RX_LATENCY = RX_DIRECT_LATENCY =
//   pop time - origin. They differ only once a real link supplies both.
//////////////////////////////////////////////////////////////////////////////////

module qolink_regs_temp #(
    parameter [31:0] BASE_ADDR = 32'hF000_0000  // must match Base_Address in Ada; 4 KB aligned
)(
    input             clk,
    input             rst_n,       // active-low reset, same reset as the NEORV32

    // Wishbone slave port, connected to the NEORV32 XBUS
    input      [31:0] wb_adr_i,
    input      [31:0] wb_dat_i,
    output reg [31:0] wb_dat_o,
    input             wb_we_i,
    input      [3:0]  wb_sel_i,
    input             wb_stb_i,
    input             wb_cyc_i,
    output reg        wb_ack_o,
    output reg        wb_err_o,

    // ---- Link port (used when loopback is off; tie off if there is no link) ----
    output reg        link_reset,             // one-clock pulse after LINK_CTRL[1]
    output            link_loopback,          // LINK_CTRL[0]
    // frame to send: held until link_tx_ready
    output            link_tx_valid,
    input             link_tx_ready,
    output     [1:0]  link_tx_class,
    output     [5:0]  link_tx_seq,
    output     [255:0] link_tx_payload,       // byte 0 in [255:248], send first
    output     [31:0] link_tx_delay,          // time spent in the TX FIFO, 80 ns ticks
    // frame received: one-clock pulse per frame, no back-pressure
    input             link_rx_valid,
    input      [1:0]  link_rx_class,
    input      [5:0]  link_rx_seq,
    input      [255:0] link_rx_payload,
    input      [31:0] link_rx_delay,          // TX delay + line delay, 80 ns ticks
    // free RX slots to advertise to the partner, {High, Medium, Low}
    output     [17:0] link_rx_free,
    // partner's credits, {High, Medium, Low}
    input      [17:0] link_credits,
    input             link_signal_detected,
    input             link_partner_seen,
    input             link_line_delay_valid,
    input             link_credit_timeout,
    input      [31:0] link_line_delay,        // 80 ns ticks
    input             link_crc_error,         // one-clock pulse per bad frame
    input             link_aborted            // one-clock pulse per aborted frame
);

    //--------------------------------------------------------------------------
    // Register word numbers (offset / 4)
    //--------------------------------------------------------------------------
    localparam [9:0] W_SCRATCH      = 10'd0;    // 0x00
    localparam [9:0] W_LINK_CTRL    = 10'd1;    // 0x04
    localparam [9:0] W_LINK_STATUS  = 10'd2;    // 0x08
    localparam [9:0] W_TX_STATUS    = 10'd3;    // 0x0C
    localparam [9:0] W_TX_COMMIT    = 10'd4;    // 0x10
    localparam [9:0] W_TX_PAY_FIRST = 10'd5;    // 0x14
    localparam [9:0] W_TX_PAY_LAST  = 10'd12;   // 0x30
    localparam [9:0] W_RX_STATUS    = 10'd13;   // 0x34
    localparam [9:0] W_RX_POP       = 10'd14;   // 0x38
    localparam [9:0] W_RX_PAY_FIRST = 10'd15;   // 0x3C
    localparam [9:0] W_RX_PAY_LAST  = 10'd22;   // 0x58
    localparam [9:0] W_RX_META      = 10'd23;   // 0x5C
    localparam [9:0] W_RX_LATENCY   = 10'd24;   // 0x60
    localparam [9:0] W_ERROR_COUNTS = 10'd25;   // 0x64
    localparam [9:0] W_LINE_DELAY   = 10'd26;   // 0x68
    localparam [9:0] W_RX_DIRECT    = 10'd27;   // 0x6C

    localparam [1:0] C_LOW = 2'd0, C_MEDIUM = 2'd1, C_HIGH = 2'd2;

    // FIFO entry layouts
    localparam TX_W = 256 + 32;            // {commit time, payload}
    localparam RX_W = 256 + 6 + 32;        // {origin time, sequence, payload}

    //--------------------------------------------------------------------------
    // Request decode
    //--------------------------------------------------------------------------
    wire       request   = wb_cyc_i & wb_stb_i;
    wire       in_window = (wb_adr_i[31:12] == BASE_ADDR[31:12]);
    wire [9:0] word      = wb_adr_i[11:2];
    wire       req       = request & in_window;
    wire       req_wr    = req &  wb_we_i;
    wire [1:0] req_class = wb_dat_i[1:0];

    //--------------------------------------------------------------------------
    // Timestamp: 80 ns ticks
    //--------------------------------------------------------------------------
    reg [2:0]  tick_div;
    reg [31:0] now;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tick_div <= 3'd0;
            now      <= 32'd0;
        end else begin
            tick_div <= tick_div + 1'b1;
            if (tick_div == 3'd7)
                now <= now + 1'b1;
        end
    end

    //--------------------------------------------------------------------------
    // Control state
    //--------------------------------------------------------------------------
    reg         loopback_en;
    reg [255:0] tx_stage;                  // TX_PAYLOAD staging, big-endian

    // Link reset acts in the same cycle as the LINK_CTRL write, so no commit
    // can slip in between the write and the flush.
    wire do_link_reset = req_wr && (word == W_LINK_CTRL) && wb_sel_i[0] && wb_dat_i[1];

    assign link_loopback = loopback_en;

    //--------------------------------------------------------------------------
    // Per-class FIFOs. Index 0 = Low, 1 = Medium, 2 = High.
    // Spec v1 depths: TX Low 64 / Medium 16 / High 16, RX Low 16 / Medium 16 / High 32.
    //--------------------------------------------------------------------------
    wire [2:0]      tx_push, tx_pop, tx_empty, tx_full;
    wire [2:0]      rx_push, rx_pop, rx_empty, rx_full;
    wire [TX_W-1:0] tx_dout_l, tx_dout_m, tx_dout_h;
    wire [RX_W-1:0] rx_dout_l, rx_dout_m, rx_dout_h;
    wire [6:0]      tx_cnt_l;
    wire [4:0]      tx_cnt_m, tx_cnt_h;
    wire [4:0]      rx_cnt_l, rx_cnt_m;
    wire [5:0]      rx_cnt_h;
    wire [TX_W-1:0] tx_din;
    wire [RX_W-1:0] rx_din;

    qolink_frame_fifo_temp #(.WIDTH(TX_W), .ADDR_BITS(6)) u_tx_low (
        .clk(clk), .rst_n(rst_n), .clear(do_link_reset),
        .push(tx_push[0]), .din(tx_din), .pop(tx_pop[0]), .dout(tx_dout_l),
        .empty(tx_empty[0]), .full(tx_full[0]), .count(tx_cnt_l));
    qolink_frame_fifo_temp #(.WIDTH(TX_W), .ADDR_BITS(4)) u_tx_medium (
        .clk(clk), .rst_n(rst_n), .clear(do_link_reset),
        .push(tx_push[1]), .din(tx_din), .pop(tx_pop[1]), .dout(tx_dout_m),
        .empty(tx_empty[1]), .full(tx_full[1]), .count(tx_cnt_m));
    qolink_frame_fifo_temp #(.WIDTH(TX_W), .ADDR_BITS(4)) u_tx_high (
        .clk(clk), .rst_n(rst_n), .clear(do_link_reset),
        .push(tx_push[2]), .din(tx_din), .pop(tx_pop[2]), .dout(tx_dout_h),
        .empty(tx_empty[2]), .full(tx_full[2]), .count(tx_cnt_h));

    qolink_frame_fifo_temp #(.WIDTH(RX_W), .ADDR_BITS(4)) u_rx_low (
        .clk(clk), .rst_n(rst_n), .clear(do_link_reset),
        .push(rx_push[0]), .din(rx_din), .pop(rx_pop[0]), .dout(rx_dout_l),
        .empty(rx_empty[0]), .full(rx_full[0]), .count(rx_cnt_l));
    qolink_frame_fifo_temp #(.WIDTH(RX_W), .ADDR_BITS(4)) u_rx_medium (
        .clk(clk), .rst_n(rst_n), .clear(do_link_reset),
        .push(rx_push[1]), .din(rx_din), .pop(rx_pop[1]), .dout(rx_dout_m),
        .empty(rx_empty[1]), .full(rx_full[1]), .count(rx_cnt_m));
    qolink_frame_fifo_temp #(.WIDTH(RX_W), .ADDR_BITS(5)) u_rx_high (
        .clk(clk), .rst_n(rst_n), .clear(do_link_reset),
        .push(rx_push[2]), .din(rx_din), .pop(rx_pop[2]), .dout(rx_dout_h),
        .empty(rx_empty[2]), .full(rx_full[2]), .count(rx_cnt_h));

    // Free RX slots per class (all fit in 6 bits: at most 32)
    wire [5:0] rx_free_l = 6'd16 - rx_cnt_l;
    wire [5:0] rx_free_m = 6'd16 - rx_cnt_m;
    wire [5:0] rx_free_h = 6'd32 - rx_cnt_h;
    assign link_rx_free = {rx_free_h, rx_free_m, rx_free_l};

    //--------------------------------------------------------------------------
    // TX side: commit from the bus
    //--------------------------------------------------------------------------
    wire commit_ok = req_wr && (word == W_TX_COMMIT) && (req_class != 2'd3)
                     && !tx_full[req_class];

    assign tx_push = commit_ok ? (3'b001 << req_class) : 3'b000;
    assign tx_din  = {now, tx_stage};

    //--------------------------------------------------------------------------
    // Mover: takes the front TX frame of the highest class that can go, waits
    // two clocks for the FIFO output, then either puts it in the same class's
    // RX FIFO (loopback) or offers it on link_tx_* until link_tx_ready.
    //--------------------------------------------------------------------------
    localparam [1:0] M_IDLE = 2'd0, M_WAIT1 = 2'd1, M_WAIT2 = 2'd2, M_SEND = 2'd3;

    reg [1:0] m_state;
    reg [1:0] m_class;
    reg       m_loop;                      // loopback when this frame was chosen
    reg [5:0] seq_l, seq_m, seq_h;         // next sequence number per class

    wire [2:0] can_loop = ~tx_empty & ~rx_full;
    wire [2:0] can_link = ~tx_empty;
    wire [2:0] can_go   = loopback_en ? can_loop : can_link;

    reg [TX_W-1:0] m_entry;
    reg [5:0]      m_seq;
    always @(*) begin
        case (m_class)
            C_LOW:    begin m_entry = tx_dout_l; m_seq = seq_l; end
            C_MEDIUM: begin m_entry = tx_dout_m; m_seq = seq_m; end
            default:  begin m_entry = tx_dout_h; m_seq = seq_h; end
        endcase
    end

    wire [255:0] m_payload = m_entry[255:0];
    wire [31:0]  m_commit  = m_entry[287:256];

    wire m_mode_ok   = (m_loop == loopback_en);
    wire m_loop_done = (m_state == M_SEND) && m_mode_ok &&  m_loop && !rx_full[m_class];
    wire m_link_done = (m_state == M_SEND) && m_mode_ok && !m_loop && link_tx_ready;
    wire m_done      = !do_link_reset && (m_loop_done || m_link_done);

    assign tx_pop = m_done ? (3'b001 << m_class) : 3'b000;

    assign link_tx_valid   = (m_state == M_SEND) && m_mode_ok && !m_loop;
    assign link_tx_class   = m_class;
    assign link_tx_seq     = m_seq;
    assign link_tx_payload = m_payload;
    assign link_tx_delay   = now - m_commit;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_state <= M_IDLE;
            m_class <= C_LOW;
            m_loop  <= 1'b0;
            seq_l   <= 6'd0;
            seq_m   <= 6'd0;
            seq_h   <= 6'd0;
        end else if (do_link_reset) begin
            m_state <= M_IDLE;             // sequence numbers restart at 0
            seq_l   <= 6'd0;
            seq_m   <= 6'd0;
            seq_h   <= 6'd0;
        end else begin
            case (m_state)
                M_IDLE: begin
                    if (can_go != 3'b000) begin
                        m_class <= can_go[2] ? C_HIGH : (can_go[1] ? C_MEDIUM : C_LOW);
                        m_loop  <= loopback_en;
                        m_state <= M_WAIT1;
                    end
                end
                M_WAIT1: m_state <= M_WAIT2;
                M_WAIT2: m_state <= M_SEND;
                M_SEND: begin
                    if (!m_mode_ok)
                        m_state <= M_IDLE;     // loopback changed: choose again
                    else if (m_done) begin
                        case (m_class)
                            C_LOW:    seq_l <= seq_l + 1'b1;
                            C_MEDIUM: seq_m <= seq_m + 1'b1;
                            default:  seq_h <= seq_h + 1'b1;
                        endcase
                        m_state <= M_IDLE;
                    end
                end
            endcase
        end
    end

    //--------------------------------------------------------------------------
    // RX side: loopback frames from the mover, or frames from the link
    //--------------------------------------------------------------------------
    wire link_rx_take = link_rx_valid && !loopback_en && (link_rx_class != 2'd3)
                        && !rx_full[link_rx_class] && !do_link_reset;
    wire link_rx_drop = link_rx_valid && !loopback_en && !link_rx_take;

    assign rx_push = m_loop_done && !do_link_reset ? (3'b001 << m_class) :
                     link_rx_take                  ? (3'b001 << link_rx_class) :
                                                     3'b000;
    assign rx_din  = m_loop_done ? {m_commit, m_seq, m_payload}
                                 : {now - link_rx_delay, link_rx_seq, link_rx_payload};

    //--------------------------------------------------------------------------
    // Error counters: free-running, never cleared (the driver keeps a window)
    //--------------------------------------------------------------------------
    reg [15:0] crc_errors;
    reg [15:0] aborted;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            crc_errors <= 16'd0;
            aborted    <= 16'd0;
        end else begin
            if (link_crc_error && !loopback_en)              crc_errors <= crc_errors + 1'b1;
            if ((link_aborted && !loopback_en) || link_rx_drop) aborted  <= aborted + 1'b1;
        end
    end

    //--------------------------------------------------------------------------
    // Status words
    //--------------------------------------------------------------------------
    wire [3:0] link_status = loopback_en ? 4'b0111
                           : {link_credit_timeout, link_line_delay_valid,
                              link_partner_seen, link_signal_detected};

    wire [17:0] credits = loopback_en ? {rx_free_h, rx_free_m, rx_free_l} : link_credits;

    wire [31:0] tx_status_word = {5'd0, tx_full[2], tx_full[1], tx_full[0],
                                  2'd0, credits[17:12],
                                  2'd0, credits[11:6],
                                  2'd0, credits[5:0]};

    wire [31:0] rx_status_word = {29'd0, ~rx_empty[2], ~rx_empty[1], ~rx_empty[0]};

    //--------------------------------------------------------------------------
    // Pop: wait two clocks for the FIFO output, then latch the view registers,
    // free the slot and ack.
    //--------------------------------------------------------------------------
    reg [1:0]   pop_wait;                  // 2, 1 = waiting; 0 = idle
    reg [1:0]   pop_class;
    reg [255:0] rx_view;
    reg [1:0]   view_class;
    reg [5:0]   view_seq;
    reg [31:0]  view_latency;

    reg [RX_W-1:0] pop_entry;
    always @(*) begin
        case (pop_class)
            C_LOW:    pop_entry = rx_dout_l;
            C_MEDIUM: pop_entry = rx_dout_m;
            default:  pop_entry = rx_dout_h;
        endcase
    end

    wire pop_now = (pop_wait == 2'd1);
    assign rx_pop = pop_now ? (3'b001 << pop_class) : 3'b000;

    //--------------------------------------------------------------------------
    // Bus responses
    //--------------------------------------------------------------------------
    reg [31:0] scratch;

    wire [2:0] tx_word = word[2:0] - W_TX_PAY_FIRST[2:0];   // 0..7 within TX_PAYLOAD
    wire [2:0] rx_word = word[2:0] - W_RX_PAY_FIRST[2:0];   // 0..7 within RX_PAYLOAD

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            scratch      <= 32'd0;
            loopback_en  <= 1'b0;
            tx_stage     <= 256'd0;
            wb_dat_o     <= 32'd0;
            wb_ack_o     <= 1'b0;
            wb_err_o     <= 1'b0;
            link_reset   <= 1'b0;
            pop_wait     <= 2'd0;
            pop_class    <= C_LOW;
            rx_view      <= 256'd0;
            view_class   <= 2'd0;
            view_seq     <= 6'd0;
            view_latency <= 32'd0;
        end else begin
            wb_ack_o   <= 1'b0;
            wb_err_o   <= 1'b0;
            link_reset <= do_link_reset;

            // Pop in progress
            if (pop_wait == 2'd2)
                pop_wait <= 2'd1;
            else if (pop_now) begin
                rx_view      <= pop_entry[255:0];
                view_seq     <= pop_entry[261:256];
                view_latency <= now - pop_entry[293:262];
                view_class   <= pop_class;
                wb_dat_o     <= 32'd0;
                wb_ack_o     <= 1'b1;
                pop_wait     <= 2'd0;
            end

            if (req && pop_wait == 2'd0) begin
                case (word)
                    W_SCRATCH: begin
                        if (wb_we_i) begin
                            if (wb_sel_i[0]) scratch[ 7: 0] <= wb_dat_i[ 7: 0];
                            if (wb_sel_i[1]) scratch[15: 8] <= wb_dat_i[15: 8];
                            if (wb_sel_i[2]) scratch[23:16] <= wb_dat_i[23:16];
                            if (wb_sel_i[3]) scratch[31:24] <= wb_dat_i[31:24];
                        end
                        wb_dat_o <= scratch;
                        wb_ack_o <= 1'b1;
                    end
                    W_LINK_CTRL: begin
                        if (wb_we_i && wb_sel_i[0])
                            loopback_en <= wb_dat_i[0];     // bit 1 acts through do_link_reset
                        wb_dat_o <= {31'd0, loopback_en};
                        wb_ack_o <= 1'b1;
                    end
                    W_LINK_STATUS: ro({28'd0, link_status});
                    W_TX_STATUS:   ro(tx_status_word);
                    W_TX_COMMIT: begin
                        if (commit_ok) wb_ack_o <= 1'b1;
                        else           wb_err_o <= 1'b1;   // read, full, or class 3
                    end
                    W_RX_STATUS:   ro(rx_status_word);
                    W_RX_POP: begin
                        if (wb_we_i && req_class != 2'd3 && !rx_empty[req_class]) begin
                            pop_class <= req_class;
                            pop_wait  <= 2'd2;           // ack comes from the pop
                        end else
                            wb_err_o <= 1'b1;            // read, empty, or class 3
                    end
                    W_RX_META:      ro({18'd0, view_seq, 6'd0, view_class});
                    W_RX_LATENCY:   ro(view_latency);
                    W_ERROR_COUNTS: ro({aborted, crc_errors});
                    W_LINE_DELAY:   ro(loopback_en ? 32'd0 : link_line_delay);
                    W_RX_DIRECT:    ro(view_latency);
                    default: begin
                        if (word >= W_TX_PAY_FIRST && word <= W_TX_PAY_LAST) begin
                            if (wb_we_i) begin
                                if (wb_sel_i[3]) tx_stage[255 - 32*tx_word      -: 8] <= wb_dat_i[31:24];
                                if (wb_sel_i[2]) tx_stage[255 - 32*tx_word -  8 -: 8] <= wb_dat_i[23:16];
                                if (wb_sel_i[1]) tx_stage[255 - 32*tx_word - 16 -: 8] <= wb_dat_i[15: 8];
                                if (wb_sel_i[0]) tx_stage[255 - 32*tx_word - 24 -: 8] <= wb_dat_i[ 7: 0];
                                wb_ack_o <= 1'b1;
                            end else
                                wb_err_o <= 1'b1;        // write-only
                        end else if (word >= W_RX_PAY_FIRST && word <= W_RX_PAY_LAST)
                            ro(rx_view[255 - 32*rx_word -: 32]);
                        else
                            wb_err_o <= 1'b1;            // no register here
                    end
                endcase
            end
        end
    end

    // Read-only register: ack a read with its value, reject a write
    task ro(input [31:0] value);
        begin
            if (wb_we_i)
                wb_err_o <= 1'b1;
            else begin
                wb_dat_o <= value;
                wb_ack_o <= 1'b1;
            end
        end
    endtask

endmodule
