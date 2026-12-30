#!/usr/bin/env bash
# Prove sys/ascal.vhd's local changes clock-exact against the upstream file:
# reversing ascal_local.patch gives the reference. If the reverse does not
# apply, sys/ascal.vhd was synced: apply the patch to the new file, or drop the
# local changes and this bench. Run from anywhere.
set -euo pipefail
cd "$(dirname "$0")"
export W=$(mktemp -d); trap 'rm -rf "$W"' EXIT; FR=${FRAMES:-3}
export F="--workdir=$W --std=08 -frelaxed"
tr -d '\r' < ${ASCAL:-../../../sys/ascal.vhd} > "$W/ascal.vhd"
tr -d '\r' < ../../../sys/ascal.vhd > "$W/ref.vhd"
tr -d '\r' < ascal_local.patch | patch -s -R "$W/ref.vhd"
sed -i -E 's/\b(ENTITY|OF|END ENTITY) ascal\b/\1 ascal_ref/' "$W/ref.vhd"
# Upstream lets some naturals go below zero for a clock and relies on the
# hardware's wrap; GHDL stops there. Spell the wrap out, in both copies alike.
# The framebuffer's pixel RAM and the registers around it power up at zero in the FPGA;
# undefined, they would pick a random palette entry until the first data.
for f in ref ascal; do
	sed -i -E 's/o_pshift<=o_off\(0\) -1;/o_pshift<=(o_off(0) + 15) MOD 16;/; s/o_pshift<=o_pshift-1;/o_pshift<=(o_pshift + 15) MOD 16;/; s/(o_ihsizem *<=)(.*) - 2;/\1(\2 + 4094) MOD 4096;/' "$W/$f.vhd"
	sed -i -E "s/^(\s*SIGNAL (o_dr|o_shift|avl_dw,avl_dr) : unsigned\(.*\));/\1 := (OTHERS =>'0');/; s/^(\s*SIGNAL o_dpram : .*);/\1 := (OTHERS =>(OTHERS =>'0'));/" "$W/$f.vhd"
done
ghdl -a $F -Wno-hide "$W/ref.vhd" "$W/ascal.vhd" tb_ascal_equiv.vhd
one() { n=$1; shift; ghdl -r $F tb_ascal_equiv --ieee-asserts=disable --stop-time=20ms -gFRAMES_G=$FR "$@" > "$W/$n.log" 2>&1 || true; }
export FR; export -f one
# ONLY=<regex> runs some of them, ASCAL=<file> another scaler (mutations).
grep -E "^(${ONLY:-.*}) " <<'E' | xargs -P "$(nproc)" -L 1 bash -c 'one "$@"' _
poly -gMODE_G=12 -gSEED_G=1
poly_vadapt -gMODE_G=12 -gVAD_G=1 -gSEED_G=2
poly_hadapt -gMODE_G=12 -gHAD_G=1 -gSEED_G=3
poly_both -gMODE_G=12 -gHAD_G=1 -gVAD_G=1 -gSEED_G=4
poly_ce -gMODE_G=12 -gVAD_G=1 -gCE_G=1 -gOH_G=64 -gOV_G=36 -gSEED_G=5
poly_vrr -gMODE_G=12 -gHAD_G=1 -gVRR_G=1 -gSEED_G=6
poly_big -gMODE_G=12 -gVAD_G=1 -gOH_G=100 -gOV_G=60 -gSEED_G=7
poly_lowlag -gMODE_G=4 -gHAD_G=1 -gSEED_G=8
nearest -gMODE_G=8 -gSEED_G=9
bilinear -gMODE_G=9 -gSEED_G=10
sharp -gMODE_G=10 -gSEED_G=11
bicubic -gMODE_G=11 -gSEED_G=12
fb -gMODE_G=9 -gFB_G=56 -gSEED_G=13
newres -gMODE_G=9 -gSWB_G=1 -gFRAMES_G=9 -gSEED_G=15
fb_pal -gMODE_G=9 -gFB_G=56 -gFMT_G=3 -gSEED_G=16
fb_swap -gMODE_G=9 -gFB_G=56 -gFMT_G=20 -gSEED_G=18
fb_wide -gMODE_G=9 -gFB_G=2000 -gSEED_G=14
E
ok=1
for l in "$W"/*.log; do
	echo "== $(basename "$l" .log)"; sed 's/^.*report note): //' "$l" | tail -5
	grep -q "RUN: PASS" "$l" || ok=0
done
[ $ok = 1 ] && echo "ALL PASS" || { echo "FAILED"; exit 1; }
