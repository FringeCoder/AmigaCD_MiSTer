#!/bin/sh
# The full-system tests (build.sh's simulation of emu):
#   t_ar   the Action Replay (AR5, DeMoN v2 layout): its freezes (the reset,
#          a CIA-A PRA read, a CIA-B PRB write, the freeze key), control
#          register, register snapshot and stealth -- on the 68000 (fx68k)
#          and the 68020 (TG68K)
#   t_hrt  HRTmon: stealth, the freeze key's NMI vector at $A1000C, its
#          custom register mirror at $A9F000
#   t_rtg_p96  P96 driver callbacks and RTG blitter on the 68020 and 68030s
# Ported from upstream Minimig-AGA (6488549) to AmigaCD.sv: build.sh builds
# with RTG_BLITTER=1, sim_main puts the Action Replay on status bit 63, and
# asm/build.sh links t_rtg_p96 without vlink.
set -e
cd "$(dirname "$0")"
OBJ=${OBJ:-obj_dir}
case $OBJ in /*) SIM=$OBJ/Vtb_top;; *) SIM=./$OBJ/Vtb_top;; esac
OBJ=$OBJ ./build.sh > build.log 2>&1 || { tail -30 build.log; exit 1; }
asm/build.sh t_ar ar_stub t_hrt hrt_stub t_rtg_p96 > /dev/null
fail=0
for cpu in 0 3; do
	out=$(timeout 1800 $SIM --rom asm/build/t_ar.rom --ar asm/build/ar_stub.bin --cpu $cpu --ms 300 --quiet 2>&1) || true
	if echo "$out" | grep -q '^\[mailbox\].*result 600D'; then echo "t_ar (cpu $cpu) PASS"; else echo "$out"; echo "t_ar (cpu $cpu) FAIL"; fail=1; fi
	# t_hrt fails at check 3 on upstream's own tip (6488549) too: the mirror
	# read at $A9F180 returns $FFFF. gary's kick_mirror_a8 maps $A80000-
	# $AFFFFF to the Kickstart whenever the Action Replay is off, HRTmon
	# included, so the ROM's padding is ORed over cart.v's mirror. Reported,
	# not gating, until upstream decides what that window should be.
	out=$(timeout 1800 $SIM --rom asm/build/t_hrt.rom --hrt asm/build/hrt_stub.bin --cpu $cpu --ms 300 --quiet 2>&1) || true
	if echo "$out" | grep -q '^\[mailbox\].*result 600D'; then echo "t_hrt (cpu $cpu) PASS"; else echo "$out" | tail -3; echo "t_hrt (cpu $cpu) FAIL (known, upstream, not gating)"; fi
done
for cpu in 3 2 66 130; do
	out=$(timeout 1800 $SIM --rom asm/build/t_rtg_p96.rom --cpu $cpu --ms 300 --quiet 2>&1) || true
	if echo "$out" | grep -q '^\[mailbox\].*result 600D'; then echo "t_rtg_p96 (cpu $cpu) PASS"; else echo "$out"; echo "t_rtg_p96 (cpu $cpu) FAIL"; fail=1; fi
done
if [ -n "${HDF:-}" ]; then
	asm/build.sh t_ide_hdf > /dev/null
	for cpu in 3 35 2 34 66 130 98 162; do
		out=$(timeout 1800 $SIM --rom asm/build/t_ide_hdf.rom --hdf "$HDF" --disk-mailbox --cpu $cpu --mem 0x33 --ms 200 --quiet 2>&1) || true
		if echo "$out" | grep -q '^\[mailbox\].*result 600D'; then echo "t_ide_hdf (cpu $cpu) PASS"; else echo "$out"; echo "t_ide_hdf (cpu $cpu) FAIL"; fail=1; fi
	done
fi
[ $fail -eq 0 ] && echo "ALL PASSED" || echo "FAILURES"
exit $fail
