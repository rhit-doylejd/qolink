# ============================================================================
# QOLink bitstream build - Nexys A7-100T (Vivado non-project mode)
# TEMPORARY: copy of build.tcl that builds qolink_top_temp (qolink_regs_temp:
# full driver register map + internal loopback) instead of qolink_top.
#
# Run in the Vivado Tcl Shell (from any folder):
#     set ::env(APP) message_demo_self
#     source C:/senior-design/repositories/branches/qolink/hw/boards/nexys_a7_100t/build_temp.tcl
#
# Before running:
#   - Set APP (the Ada program in apps/) as above. The firmware Makefile
#     ('alr exec -- make hw', see hw/scripts/make_image.tcl) rebuilds
#     build/neorv32_imem_image.vhd for that app with Simulation_Build = False.
#
# Output: build/nexys_a7_100t_temp/qolink_top.bit and reports
# ============================================================================

if {![info exists ::env(APP)] || $::env(APP) eq ""} {
    error "Set the app first, for example:  set ::env(APP) message_demo_self"
}
puts "Building app: $::env(APP)"

set board_dir [file dirname [file normalize [info script]]]
set repo      [file normalize [file join $board_dir .. .. ..]]
set home      "$repo/hw/third_party/neorv32"
set rtl       "$home/rtl"
set image     "$repo/build/neorv32_imem_image.vhd"
set outdir    "$repo/build/nexys_a7_100t_temp"
set part      xc7a100tcsg324-1

# Build the Ada program and regenerate the IMEM image (hardware build)
source "$repo/hw/scripts/make_image.tcl"
qolink_make_image $repo hw

# Start from an empty in-memory design (safe to re-run in the same shell)
close_project -quiet
file mkdir $outdir

# ---- NEORV32 file list, with our IMEM image swapped in (same as simulation) --
set fh [open "$rtl/file_list_core.f" r]
set lines [split [read $fh] "\n"]
close $fh

set neorv32_files {}
set image_swapped 0
foreach line $lines {
    set line [string trim $line]
    if {$line eq "" || [string match "#*" $line] || [string match "//*" $line]} {
        continue
    }
    set path [string map [list {$NEORV32_HOME} $home \
                               NEORV32_RTL_PATH_PLACEHOLDER $rtl] $line]
    if {[file pathtype $path] eq "relative"} {
        set path "$rtl/$path"
    }
    if {[file tail $path] eq "neorv32_imem_image.vhd"} {
        set path $image
        set image_swapped 1
    }
    lappend neorv32_files $path
}
if {!$image_swapped} {
    error "neorv32_imem_image.vhd not found in file_list_core.f"
}

# ---- Read sources ------------------------------------------------------------
read_vhdl -vhdl2008 -library neorv32 $neorv32_files
read_vhdl -vhdl2008 "$repo/hw/rtl/qolink_cpu.vhd"
read_verilog [list "$repo/hw/rtl/qolink_frame_fifo_temp.v" \
                   "$repo/hw/rtl/qolink_regs_temp.v" \
                   "$repo/hw/rtl/crc32_byte_new_temp.v" \
                   "$repo/hw/rtl/framer_new_temp.v" \
                   "$repo/hw/rtl/deframer_new_temp.v" \
                   "$repo/hw/rtl/encoder_temp.v" \
                   "$repo/hw/rtl/decoder_temp.v" \
                   "$repo/hw/rtl/qolink_link_temp.v" \
                   "$repo/hw/rtl/qolink_top_temp.v"]
read_xdc "$board_dir/nexys_a7_100t_temp.xdc"

# ---- Synthesis -----------------------------------------------------------------
synth_design -top qolink_top_temp -part $part
report_utilization -file "$outdir/utilization_synth.rpt"

# ---- Implementation ------------------------------------------------------------
opt_design
place_design
route_design

# ---- Reports -------------------------------------------------------------------
report_timing_summary -file "$outdir/timing_summary.rpt"
report_utilization    -file "$outdir/utilization.rpt"

set wns [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
puts "=============================================================="
puts " Worst negative slack (WNS): $wns ns"
if {$wns < 0} {
    puts " TIMING FAILED - the design is too slow for 100 MHz."
    puts " Do not program the board; see $outdir/timing_summary.rpt"
    puts "=============================================================="
    error "Timing not met"
}
puts " Timing met at 100 MHz."
puts "=============================================================="

# ---- Bitstream -----------------------------------------------------------------
write_bitstream -force "$outdir/qolink_top.bit"
puts "Bitstream: $outdir/qolink_top.bit"
