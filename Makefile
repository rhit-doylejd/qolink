# ============================================================================
# QOLink firmware -> NEORV32 IMEM image (build/neorv32_imem_image.vhd)
#
#   make, make hw   hardware image   (Simulation_Build = False)
#   make sim        simulation image (Simulation_Build = True)
#   make clean
#   make prove      prove the SPARK units (all of them, whatever APP is)
#
#   APP selects the program in apps/ (default scratch_test, see qolink.gpr):
#   make hw APP=loopback_test
#
# Run through Alire so the RISC-V tools (and, on Windows, Alire's MSYS2 make,
# sed, grep, gcc) are on PATH:   alr exec -- make
# hw/boards/nexys_a7_100t/build.tcl and hw/sim/run_system_sim.tcl do this.
#
# alr build runs every time; gprbuild knows the Ada dependencies and leaves
# the ELF untouched when nothing changed, so objcopy and image_gen only run
# when the program really changed. Switching between make hw and make sim
# changes the -gnateDTARGET switch, so gprbuild recompiles the program.
# ============================================================================

NEORV32   := hw/third_party/neorv32
APP       ?= scratch_test
ELF       := bin/$(APP)
BIN       := build/$(APP).bin
VHD       := build/neorv32_imem_image.vhd
EXE       := $(if $(filter Windows_NT,$(OS)),.exe)
IMAGE_GEN := $(NEORV32)/sw/image_gen/image_gen$(EXE)
APP_STAMP := build/last_app

.PHONY: hw sim clean prove FORCE
.DEFAULT_GOAL := hw

# The target name is passed to Ada as TARGET (qolink.gpr, default hw)
hw:  TARGET := hw
sim: TARGET := sim
hw sim: $(VHD)

$(ELF): FORCE
	alr -n build -- -XQOLINK_TARGET=$(TARGET) -XAPP=$(APP)

$(BIN): $(ELF)
	@mkdir -p build
	riscv64-elf-objcopy -O binary $< $@

# Holds the APP of the last image. Rewritten only when APP changes, so the
# image is regenerated after switching apps even if the new app's .bin is
# older than the image.
$(APP_STAMP): FORCE
	@mkdir -p build
	@if [ "$$(cat $@ 2>/dev/null)" != "$(APP)" ]; then echo "$(APP)" > $@; fi

# image_gen names the VHDL package after the output file name
$(VHD): $(BIN) $(IMAGE_GEN) $(APP_STAMP)
	$(IMAGE_GEN) -t vhd -i $< -o $@

# NEORV32's own rule for its image generator
$(IMAGE_GEN): $(NEORV32)/sw/image_gen/image_gen.c
	$(MAKE) -C $(NEORV32) -f sw/common/common.mk NEORV32_HOME=. sw/image_gen/image_gen$(EXE)

clean:
	rm -f $(BIN) $(VHD) $(APP_STAMP)

# -U: every unit, not just those the current APP uses (see qolink.gpr)
prove:
	gnatprove -P qolink.gpr -U

FORCE:
