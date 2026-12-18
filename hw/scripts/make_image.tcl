# ============================================================================
# Run the firmware Makefile (repo root) from Vivado:
#     source .../hw/scripts/make_image.tcl
#     qolink_make_image $repo hw    ;# or sim: the Makefile target
# build.tcl and run_system_sim.tcl already do this.
#
# Runs 'alr exec -- make <target>', so on Windows Alire's MSYS2 tools are on PATH.
# If make is missing on Windows, it is installed into Alire's MSYS2 with
# pacman first. If alr or make cannot be found, the existing
# build/neorv32_imem_image.vhd is used with a warning; a failing build stops.
#
#   set qolink_use_existing_image 1   skip the firmware build
# ============================================================================

proc qolink_alr {args} {
    return [list {*}[auto_execok alr] -n exec -- {*}$args]
}

# True if 'alr exec -- <args>' runs
proc qolink_alr_has {args} {
    return [expr {![catch {exec {*}[qolink_alr {*}$args] 2>@1}]}]
}

proc qolink_make_image {repo target} {
    set repo [file normalize $repo]
    set vhd  "$repo/build/neorv32_imem_image.vhd"

    set missing ""
    if {[info exists ::qolink_use_existing_image] && $::qolink_use_existing_image} {
        set missing "qolink_use_existing_image is set"
    } elseif {[auto_execok alr] eq ""} {
        set missing "alr not found"
    }

    set old_pwd [pwd]
    cd $repo
    try {
        if {$missing eq "" && ![qolink_alr_has make --version]} {
            if {$::tcl_platform(platform) eq "windows" && [qolink_alr_has pacman --version]} {
                puts "Installing make into Alire's MSYS2"
                catch {exec {*}[qolink_alr pacman -S --needed --noconfirm make] 2>@1} out
                puts $out
            }
            if {![qolink_alr_has make --version]} { set missing "make not found" }
        }
        if {$missing eq ""} {
            puts "> alr exec -- make $target"
            if {[catch {exec {*}[qolink_alr make $target] 2>@1} out]} {
                puts $out
                error "Firmware build failed (make $target)"
            }
            puts $out
        }
    } finally {
        cd $old_pwd
    }

    if {$missing ne ""} {
        if {![file exists $vhd]} { error "No $vhd and $missing" }
        puts "WARNING: $missing - using existing $vhd as-is"
    }
    return $vhd
}
