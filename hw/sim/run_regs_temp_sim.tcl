# ============================================================================
# QOLink temporary register block testbench (Vivado xsim)
# TEMPORARY: tests hw/rtl/qolink_regs_temp.v on its own (no CPU, no Ada).
#
# Run in the Vivado Tcl Shell (from any folder):
#     source C:/senior-design/repositories/branches/qolink/hw/sim/run_regs_temp_sim.tcl
#
# Prints each test, then PASS or FAIL. Takes a few seconds.
# ============================================================================

set repo   [file normalize [file join [file dirname [info script]] .. ..]]
set simdir "$repo/build/sim_regs_temp"

file mkdir $simdir
cd $simdir
try {
    puts [exec -ignorestderr xvlog "$repo/hw/rtl/qolink_frame_fifo_temp.v" \
                                   "$repo/hw/rtl/qolink_regs_temp.v" \
                                   "$repo/hw/sim/qolink_regs_temp_tb.v"]
    puts [exec -ignorestderr xelab qolink_regs_temp_tb -debug typical -s qolink_regs_temp_sim]
    puts [exec -ignorestderr xsim qolink_regs_temp_sim -R]
} finally {
    cd $repo
}
