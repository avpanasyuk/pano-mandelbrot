#!/bin/bash
# Build the panel image: rtl/m2/m2_top.v with FULL = 1 (16 cores, endless zoom over the 128 targets) into
# <outdir>/m2_top.bit and <outdir>/m2_top.bin (the .bin is what panog2_ldr flashes).
# Needs python3 with numpy (the ROM tables) and ISE 14.7 with MIG 3.92 (coregen, xst, map, par, bitgen).
#
#   [BOARD=g2c|dz22] [STAGE=tables|ise] [PYTHON=python3] build_m2.sh <outdir>
#
# BOARD=g2c (default): Pano Logic G2 rev C, XC6SLX100. BOARD=dz22: Fujitsu DZ22-2, a G2 rev B (XC6SLX150) in a monitor.
# The DZ22-2 image runs at its LCD's 1680x1050, the G2's at 1080p. Use one <outdir> per board, and the same BOARD for both
# stages: the tables depend on the resolution.
# STAGE=tables runs only the python step, STAGE=ise only the ISE steps (the tables already in <outdir>), for a
# setup where python and ISE live on different machines sharing <outdir>.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
out=$(readlink -f -m "$1"); stage=${STAGE:-all}
board_ucf=; display=(1920 1080)
case ${BOARD:-g2c} in
g2c) ;;
dz22)
    export PART=${PART:-xc6slx150-2-fgg484} DEFINES=DZ22
    display=(1680 1050)             # as in m2_top.v under DZ22
    # No pulldowns on unused pins (bitgen's default): panog2_doom, on the same DDR2 wiring, read back stray 1 bits with them.
    # The rev C image works with the default.
    export BITGEN_OPTS="-g UnusedPin:PullNone"
    board_ucf=:$repo/rtl/video/pano_dz22.ucf ;;
*) echo "unknown BOARD $BOARD (g2c or dz22)"; exit 1 ;;
esac
mkdir -p "$out"

if [ "$stage" != ise ]; then
    py=${PYTHON:-python3}
    "$py" "$repo/scripts/m2_tables.py" "$out" "${display[@]}"
    "$py" "$repo/scripts/m2_pal.py" "$out/pal.hex"
    "$py" "$repo/scripts/m2_smooth.py" "$out/smooth.hex"
fi
[ "$stage" = tables ] && exit 0
for h in frames phase hpan tpan tgt srgb pal smooth; do [ -s "$out/$h.hex" ] || { echo "missing $out/$h.hex"; exit 1; }; done

USER=1 bash "$repo/scripts/mig_gen.sh" "$repo/rtl/ddr" "$out/mig"
src=$out/src; rm -rf "$src"; mkdir -p "$src"
cp "$repo"/rtl/m2/*.v "$repo"/rtl/video/*.v "$repo/rtl/mandel/mandel_core.v" "$repo/rtl/mandel/mul35s.v" "$src/"
sed 's/FULL = 0/FULL = 1/' "$repo/rtl/m2/m2_top.v" > "$src/m2_top.v"
grep -q 'FULL = 1' "$src/m2_top.v"
# pano_dvi.ucf already sets VCCAUX
grep -v VCCAUX "$out/mig/pano_ddr2.ucf" > "$out/ddr.ucf"

V="m2_top m2_wload m2_seq m2_render m2_wport m2_view m2_keyfill m2_rowread m2_palette m2_resample m2_rowseq m2_vstage
   m2_hstage m2_foot m2_hsum mandel_core mul35s ch7301_init chrontel_pads video_clocks video_timing"
srcs=(); for v in $V; do srcs+=("$src/$v.v"); done
# the tables are read by $readmemh relative to the build directory, so the build runs in <outdir>
bash "$repo/scripts/ise_build.sh" m2_top \
    "$repo/rtl/video/pano_dvi.ucf$board_ucf:$out/ddr.ucf:$repo/rtl/m2/m2_top.ucf:$repo/rtl/m2/m2_top_full.ucf" \
    "$out" "${srcs[@]}" $(find "$out/mig/rtl" -name '*.v')
