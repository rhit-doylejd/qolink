# qolink
QO Communication Link (Adacore) Senior Design Project

## Setup
Install gnat / gcc-ada, Alire (with sys2 on Windows), Vivado 2024.02
To have Vivado auto compile when opening the project, make sure alr is on your path when launching Vivado, possibly with
- `set ::env(PATH) "$::env(PATH):C:/path-to-alire-dir/bin"` in `%APPDATA%\Roaming\Xilinx\Vivado\Vivado_init.tcl`
- `set ::env(PATH) "$::env(PATH):/path-to-alire-dir/bin"` in `~/.Xilinx/Vivado/Vivado_init.tcl`

## Ada driver
See [docs/driver/README.md](docs/driver/README.md): API, test apps, the two-board round trip,
and what the gateware must provide.

- Build an app: `alr exec -- make hw APP=link_test` (or `make sim`)
- Prove the SPARK code: `alr exec -- make prove`
