## ============================================================================
## QOLink - Nexys A7-100T pin and timing constraints (TEMPORARY)
## Board : Digilent Nexys A7-100T (FPGA XC7A100T-1CSG324C)
## Top   : hw/rtl/qolink_top_temp.v
## Copy of nexys_a7_100t.xdc plus the link on Pmod header JA, used by
## build_temp.tcl. The JA pin numbers follow the qolink_board PCB's J1
## (origin/ag/pmod-pcb, 12/12/2026). JA package pins as in Digilent's
## Nexys-A7-100T-Master.xdc: check them there before the first build.
## ============================================================================

## ---- Clock: 100 MHz oscillator ---------------------------------------------
set_property -dict { PACKAGE_PIN E3  IOSTANDARD LVCMOS33 } [get_ports { clk }]
create_clock -name sys_clk -period 10.000 -waveform {0.000 5.000} [get_ports { clk }]

## ---- Reset: CPU RESET button (low while pressed) ---------------------------
set_property -dict { PACKAGE_PIN C12 IOSTANDARD LVCMOS33 } [get_ports { cpu_resetn }]

## ---- USB-UART (named from the FPGA's side) ---------------------------------
set_property -dict { PACKAGE_PIN C4  IOSTANDARD LVCMOS33 } [get_ports { uart_rxd }]
set_property -dict { PACKAGE_PIN D4  IOSTANDARD LVCMOS33 } [get_ports { uart_txd }]

## ---- LED 0: heartbeat --------------------------------------------------------
set_property -dict { PACKAGE_PIN H17 IOSTANDARD LVCMOS33 } [get_ports { led_heartbeat }]

## ---- Link on Pmod JA ---------------------------------------------------------
##  JA1 clk+   JA2 dat+   JA3 X-over   JA4 ~link_en   JA5 GND   JA6 VCC
##  JA7 clk-   JA8 dat-   JA9 dat_in   JA10 clk_in    JA11 GND  JA12 VCC
set_property -dict { PACKAGE_PIN C17 IOSTANDARD LVCMOS33 } [get_ports { pmod_clk_p }]      ;# JA1
set_property -dict { PACKAGE_PIN D18 IOSTANDARD LVCMOS33 } [get_ports { pmod_dat_p }]      ;# JA2
set_property -dict { PACKAGE_PIN E18 IOSTANDARD LVCMOS33 } [get_ports { pmod_xover }]      ;# JA3
set_property -dict { PACKAGE_PIN G17 IOSTANDARD LVCMOS33 } [get_ports { pmod_link_en_n }]  ;# JA4
set_property -dict { PACKAGE_PIN D17 IOSTANDARD LVCMOS33 } [get_ports { pmod_clk_n }]      ;# JA7
set_property -dict { PACKAGE_PIN E17 IOSTANDARD LVCMOS33 } [get_ports { pmod_dat_n }]      ;# JA8
set_property -dict { PACKAGE_PIN F18 IOSTANDARD LVCMOS33 PULLDOWN TRUE } [get_ports { pmod_dat_in }]  ;# JA9
set_property -dict { PACKAGE_PIN G18 IOSTANDARD LVCMOS33 PULLDOWN TRUE } [get_ports { pmod_clk_in }]  ;# JA10

## The link inputs come from the other board's clock: they are synchronized in
## decoder_temp / qolink_link_temp, so no timing paths to check on them.
set_false_path -from [get_ports { pmod_dat_in pmod_clk_in }]
## Outputs change every 25 clocks; their exact delay does not matter.
set_false_path -to   [get_ports { pmod_clk_p pmod_clk_n pmod_dat_p pmod_dat_n pmod_xover pmod_link_en_n }]

## ---- Configuration bank voltage ------------------------------------------------
set_property CFGBVS VCCO        [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
