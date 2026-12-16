`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: Rose-Hulman Institute of Technology QOLink Team
// Engineer: Joshua Doyle
//
// Create Date: 12/13/2026
// Design Name: QOLink system testbench for the temporary register block
// Module Name: qolink_top_temp_tb
// Project Name: QOLink
// Target Devices: simulation only
// Tool Versions: Vivado 2024.2 (xsim)
// Description: Copy of qolink_top_tb for qolink_top_temp. Runs the full design
//              (NEORV32 + Ada program in IMEM + qolink_regs_temp). The Ada
//              program prints its own results through UART0 simulation mode.
//              Requires the Ada program built with Simulation_Build = True.
//              Run: hw/sim/run_system_sim_temp.tcl
//
// Dependencies: qolink_top_temp.v and everything below it
//
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
//   SHOW_BUS = 1 prints every XBUS transfer (very long for the message demo).
//   RUN_MS is the simulated time; raise it if the program's output stops early.
//////////////////////////////////////////////////////////////////////////////////

module qolink_top_temp_tb;

    parameter SHOW_BUS = 0;
    parameter RUN_MS   = 40;

    reg  clk        = 1'b0;
    reg  cpu_resetn = 1'b0;     // button "pressed" at start
    wire uart_txd;
    wire led_heartbeat;

    always #5 clk = ~clk;       // 100 MHz

    // Pmod JA looped back to itself, like jumpers 1 -> 10 and 2 -> 9
    wire clk_p, dat_p;

    qolink_top_temp dut (
        .clk            (clk),
        .cpu_resetn     (cpu_resetn),
        .uart_rxd       (1'b1),  // UART line idles high
        .uart_txd       (uart_txd),
        .led_heartbeat  (led_heartbeat),
        .pmod_clk_p     (clk_p),
        .pmod_dat_p     (dat_p),
        .pmod_xover     (),
        .pmod_link_en_n (),
        .pmod_clk_n     (),
        .pmod_dat_n     (),
        .pmod_dat_in    (dat_p),
        .pmod_clk_in    (clk_p)
    );

    // Bus errors are always printed; every transfer only with SHOW_BUS
    always @(posedge clk) begin
        if (SHOW_BUS && dut.xbus_cyc && dut.xbus_stb)
            $display("%10t  XBUS %s addr %h  wdata %h  sel %b",
                     $time, dut.xbus_we ? "write" : "read ",
                     dut.xbus_adr, dut.xbus_wdat, dut.xbus_sel);
        if (SHOW_BUS && dut.xbus_ack)
            $display("%10t  XBUS ack            rdata %h", $time, dut.xbus_rdat);
        if (dut.xbus_err)
            $display("%10t  XBUS ERR  addr %h", $time, dut.xbus_adr);
    end

    initial begin
        #100;                   // hold reset for 100 ns
        cpu_resetn = 1'b1;      // release the button
        repeat (RUN_MS) #1_000_000;
        $display("Simulation finished after %0d ms", RUN_MS);
        $finish;
    end

endmodule
