#!/bin/bash
# Command-line ISE 14.7 build: Verilog sources + UCF -> .bit and raw .bin (for panog2_ldr's `flash`).
# Runs where ISE 14.7 is installed; sources its settings64.sh (XILINX_DS) when xst is not on PATH.
#
#   ise_build.sh <top_module> <ucf>[:<ucf>...] <outdir> <src.v>...
#
# Several UCFs are concatenated in order (the board pins, then a design's own constraints).
#
# Part: the G2 Rev C's XC6SLX100-2FGG484. Override with PART=... for a Rev B (xc6slx150-2fgg484).
# DEFINES: Verilog macros for xst, separated by spaces. BITGEN_OPTS: further bitgen options.
set -euo pipefail

PART=${PART:-xc6slx100-2-fgg484}
top=$1; ucfs=$2; out=$3; shift 3
mkdir -p "$out"
ucf=$(readlink -f "$out")/$top.ucf
: > "$ucf"; IFS=: read -ra ul <<< "$ucfs"; for u in "${ul[@]}"; do cat "$u" >> "$ucf"; done
srcs=(); for s in "$@"; do srcs+=("$(readlink -f "$s")"); done
cd "$out"

if ! command -v xst >/dev/null; then
    ise=${XILINX_DS:-/opt/Xilinx/14.7/ISE_DS}
    [ -f "$ise/settings64.sh" ] || { echo "ISE settings64.sh not found in $ise"; exit 2; }
    # settings64.sh takes $1 as the install dir, and a sourced script inherits ours: pass it explicitly.
    # It also reads unset variables.
    set +u; . "$ise/settings64.sh" "$ise" >/dev/null; set -u
fi

: > "$top.prj"
for s in "${srcs[@]}"; do echo "verilog work \"$s\"" >> "$top.prj"; done
cat > "$top.xst" <<EOF
run
-ifn $top.prj
-ofn $top.ngc
-top $top
-p $PART
-opt_mode Speed
-opt_level 1
EOF
[ -z "${DEFINES:-}" ] || echo "-define {$DEFINES}" >> "$top.xst"

xst -ifn "$top.xst" -ofn "$top.syr"
ngdbuild -uc "$ucf" -p "$PART" "$top.ngc" "$top.ngd"
map -w -p "$PART" -o "${top}_map.ncd" "$top.ngd" "$top.pcf"
par -w "${top}_map.ncd" "$top.ncd" "$top.pcf"
trce -v 3 -o "$top.twr" "$top.ncd" "$top.pcf"
# Compressed: a small design then fits a free flash slot (0x6d0000, 1216 K) instead of only the 3.3 MB golden one.
bitgen -w -g Binary:Yes -g Compress -g ConfigRate:26 ${BITGEN_OPTS:-} "$top.ncd" "$top.bit" "$top.pcf"

grep -m1 "timing errors\|All constraints were met" "$top.twr" || true
grep -A3 "Slice Logic Utilization" "${top}_map.mrp" | head -4 || true
ls -l "$top.bit" "$top.bin"
