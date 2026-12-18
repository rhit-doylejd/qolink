# qolink
QO Communication Link (Adacore) Senior Design Project

## Setup
Install gnat / gcc-ada, Alire (with sys2 on Windows), Vivado 2024.02
To have Vivado auto compile when opening the project, make sure alr is on your path when launching Vivado, possibly with
- `set ::env(PATH) "$::env(PATH):C:/path-to-alire-dir/bin"` in `%APPDATA%\Roaming\Xilinx\Vivado\Vivado_init.tcl`
- `set ::env(PATH) "$::env(PATH):/path-to-alire-dir/bin"` in `~/.Xilinx/Vivado/Vivado_init.tcl`
