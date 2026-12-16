# ============================================================================
# QOLink temporary two-board link testbench (Vivado xsim)
# TEMPORARY: two link ends (qolink_regs_temp + qolink_link_temp) wired to each
# other, as with jumper wires. No CPU, no Ada.
#
# Run in the Vivado Tcl Shell (from any folder):
#     source C:/senior-design/repositories/branches/qolink/hw/sim/run_link_temp_sim.tcl
#
# Prints each test, then PASS or FAIL. Takes about a minute.
# ============================================================================

set repo   [file normalize [file join [file dirname [info script]] .. ..]]
set simdir "$repo/build/sim_link_temp"
set rtl    "$repo/hw/rtl"

file mkdir $simdir
cd $simdir
try {
    puts [exec -ignorestderr xvlog "$rtl/qolink_frame_fifo_temp.v" \
                                   "$rtl/qolink_regs_temp.v" \
                                   "$rtl/crc32_byte_new_temp.v" \
                                   "$rtl/framer_new_temp.v" \
                                   "$rtl/deframer_new_temp.v" \
                                   "$rtl/encoder_temp.v" \
                                   "$rtl/decoder_temp.v" \
                                   "$rtl/qolink_link_temp.v" \
                                   "$repo/hw/sim/qolink_link_temp_tb.v"]
    puts [exec -ignorestderr xelab qolink_link_temp_tb -debug typical -s qolink_link_temp_sim]
    puts [exec -ignorestderr xsim qolink_link_temp_sim -R]
} finally {
    cd $repo
}
