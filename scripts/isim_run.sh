#!/bin/bash
# Compile and run a Verilog testbench under ISim, in the ISE 14.7 VM.
# usage: [ISIM_ARGS='-testplusarg name'] isim_run.sh <workdir> <tb_top> <src.v>...
# The testbench runs in <workdir> (its relative $fopen paths resolve there) and its output goes to stdout.
# Xilinx primitives come from unisims_ver, with glbl elaborated alongside the testbench.
set -euo pipefail
work=$(readlink -f "$1"); top=$2; shift 2
if ! command -v fuse >/dev/null; then
    ise=${XILINX_DS:-/opt/Xilinx/14.7/ISE_DS}
    set +u; . "$ise/settings64.sh" "$ise" >/dev/null; set -u
fi
srcs=(); for s in "$@"; do srcs+=("$(readlink -f "$s")"); done
cd "$work"
: > "$top.prj"
for s in "${srcs[@]}" "$XILINX/verilog/src/glbl.v"; do echo "verilog work \"$s\"" >> "$top.prj"; done
fuse -intstyle silent -incremental -L unisims_ver -prj "$top.prj" -o "$top.exe" "work.$top" work.glbl > fuse.log 2>&1 || { cat fuse.log; exit 1; }
printf 'run all\nquit\n' > run.tcl
"./$top.exe" -tclbatch run.tcl ${ISIM_ARGS:-}
