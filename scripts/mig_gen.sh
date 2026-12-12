#!/bin/bash
# Generate the Spartan-6 MCB DDR2 controllers for both Pano DDR2 chips (MIG 3.92, batch mode) and adapt MIG's example
# design to the board. Runs in the ISE VM.
# usage: [BW=1 | USER=1] mig_gen.sh <rtl/ddr dir> <out dir>
#   USER=1: the controllers alone (pano_ddr2.v, user ports and their clocks at its boundary), for a top that wraps it as u_ddr;
#   only its PLL multiplier and IBUFG are adapted
#   <out>/rtl/...         MIG's example design RTL (example_top, memc wrappers, MCB controller, traffic generator)
#   <out>/pano_ddr2.ucf   its pin and timing constraints, adapted to a top that wraps example_top as u_ex
# Board adaptations:
#   - both controllers run from the one 25 MHz SYSCLK: the top buffers it once and MIG's per-controller IBUFG
#     becomes a pass-through; each controller's PLL multiplies by 25 (VCO 625 MHz = 2 x the 312.5 MHz memory clock),
#     and MIG's own input-period formula then gives 40 ns
#   - the traffic generator covers the whole memory (HW_TESTING), not MIG's simulation-sized window
set -euo pipefail
src=$(readlink -f "$1"); out=$(readlink -f -m "$2")
if ! command -v coregen >/dev/null || [ -z "${XILINX:-}" ]; then
    ise=${XILINX_DS:-/opt/Xilinx/14.7/ISE_DS}
    set +u; . "$ise/settings64.sh" "$ise" >/dev/null; set -u
fi
mig=$XILINX/coregen/ip/xilinx/other/com/xilinx/ip/mig_v3_92/bin/lin64
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
cd "$work"
sed "s|@PRJ@|$src/mig.prj|" "$src/mig_batch.in" > in.txt
LD_LIBRARY_PATH=$mig:${LD_LIBRARY_PATH:-} "$mig/mig" -cg_exc_inp in.txt -cg_exc_out out.txt > mig.log 2>&1 || true
ex=tmp/_cg/pano_ddr2/example_design
[ -s "$ex/rtl/example_top.v" ] || { echo "MIG produced no RTL"; cat mig.log; exit 1; }

top=example_top inst=u_ex
[ "${USER:-0}" = 1 ] && { ex=tmp/_cg/pano_ddr2/user_design; top=pano_ddr2 inst=u_ddr; }
[ -s "$ex/rtl/$top.v" ]
rm -rf "$out/rtl"; mkdir -p "$out"
cp -r "$ex/rtl" "$out/rtl"
r=$out/rtl
# one IBUFG for both controllers, in the top
grep -q 'IBUFG  u_ibufg_sys_clk' "$r/infrastructure.v"
# (perl -i and sed -i replace the file by renaming, which the VM's shared folder refuses: rewrite in place instead)
perl -0pe 's/IBUFG\s+u_ibufg_sys_clk\s*\(\s*\.I\s*\(sys_clk\),\s*\.O\s*\(sys_clk_ibufg\)\s*\);/assign sys_clk_ibufg = sys_clk;/' \
    "$r/infrastructure.v" > "$work/infra.v" && cat "$work/infra.v" > "$r/infrastructure.v"
grep -q 'assign sys_clk_ibufg = sys_clk;' "$r/infrastructure.v"
if [ "$top" = pano_ddr2 ]; then
    sed -E 's/(localparam C[13]_CLKFBOUT_MULT +=) 2;/\1 25;/' "$r/$top.v" > "$work/top.v" && cat "$work/top.v" > "$r/$top.v"
    [ "$(grep -cE 'localparam C[13]_CLKFBOUT_MULT += 25;' "$r/$top.v")" = 2 ]
else
# 25 MHz in, VCO 625 MHz
# whole-memory traffic test
# calib_done and error per controller, {c3, c1}, rather than MIG's AND and OR of the two, plus each port's error
# record (tg_status.v: first failing address [31:0], expected data [127:64], read data [191:128])
sed -E 's/(localparam C[13]_CLKFBOUT_MULT +=) 2;/\1 25;/; s/(parameter C[13]_HW_TESTING +=) "FALSE"/\1 "TRUE"/;
        s/^( +output) +(calib_done|error),$/\1 [1:0] \2,/;
        s/^assign error = c1_error \| c3_error;/assign error = {c3_error, c1_error};/;
        s/^ +output +\[1:0\] error,$/&\n   output [191:0] es_c1_p0, es_c1_p1, es_c3_p0, es_c3_p1,/;
        s/^assign calib_done = c1_calib_done & c3_calib_done;/assign calib_done = {c3_calib_done, c1_calib_done};/;
        s/^assign calib_done = .*/&\nassign es_c1_p0 = c1_p0_error_status; assign es_c1_p1 = c1_p1_error_status;\nassign es_c3_p0 = c3_p0_error_status; assign es_c3_p1 = c3_p1_error_status;/;
' \
    "$r/example_top.v" > "$work/top.v" && cat "$work/top.v" > "$r/example_top.v"
[ "$(grep -cE 'localparam C[13]_CLKFBOUT_MULT += 25;' "$r/example_top.v")" = 2 ]
[ "$(grep -cE '^ +output \[1:0\] (calib_done|error),$|^assign (error|calib_done) = \{c3_' "$r/example_top.v")" = 4 ]
[ "$(grep -c 'es_c1_p0' "$r/example_top.v")" = 2 ]
[ "$(grep -cE 'parameter C[13]_HW_TESTING += "TRUE"' "$r/example_top.v")" = 2 ]

fi

# BW=1: the throughput test (rtl/ddr/bw_gen.v) instead of MIG's traffic generators, with 104 MHz user ports (MIG's 39 MHz
# caps a 64-bit port at 312 MB/s)
if [ "${BW:-0}" = 1 ]; then
    rm -r "$r/traffic_gen"
    cat "$src/bw_gen.v" > "$r/memc_tb_top.v"
    sed -E 's/(localparam C[13]_CLKOUT2_DIVIDE +=) 16;/\1 6;/' "$r/example_top.v" > "$work/top.v" && cat "$work/top.v" > "$r/example_top.v"
    [ "$(grep -cE 'localparam C[13]_CLKOUT2_DIVIDE += 6;' "$r/example_top.v")" = 2 ]
fi

# constraints: drop MIG's sys_clk/sys_rst pins and their 3.2 ns periods (the top constrains SYSCLK) and its
# calib_done/error pins (internal in the top), prefix the example design's instance paths with u_ex/
ucf=$ex/par/$top.ucf
grep -vE 'c[13]_sys_(clk|rst_i)"|sys_clk_ibufg|TS_SYS_CLK[13]|NET +"(calib_done|error)"' "$ucf" |
    sed -E 's#NET "memc\?_#NET "@I@/memc?_#; s#INST "memc\?_#INST "@I@/memc?_#; s#NET "c\?_pll_lock"#NET "@I@/c?_pll_lock"#' | sed "s#@I@#$inst#" \
    > "$out/pano_ddr2.ucf"
echo "MIG output in $out"
