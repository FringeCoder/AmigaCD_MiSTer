#!/usr/bin/env bash
# Build and run tg68k_data_tb under GHDL: the TG68K ignores a data bus it is
# not taking a word from. Run from anywhere. RUNS=n does n seeds of each CPU
# (default 4), as many at a time as there are processors; STEPS=n sets the
# CPU steps in each.
set -euo pipefail
cd "$(dirname "$0")"
RUNS=${RUNS:-4}; STEPS=${STEPS:-7000}
export W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
export F="--workdir=$W --std=93c -fsynopsys -fexplicit -frelaxed"
K=../../tg68k
ghdl -a $F $K/TG68K_Pack.vhd $K/TG68K_ALU.vhd $K/TG68K_MMU030.vhd $K/TG68KdotC_Kernel.vhd tg68k_data_tb.vhd
one() { ghdl -r $F tg68k_data_tb --ieee-asserts=disable -gCPU_G=$2 -gCPU030_G=$3 -gSEED_G=$4 -gSTEPS_G=$5 -gBREAK_G=$6 > "$W/$1.log" 2>&1 || true; }
export -f one
{	echo "ctl 2 1 99 $STEPS 1"
	for i in $(seq "$RUNS"); do
		echo "020_$i 3 0 $i $STEPS 0"; echo "030_$i 2 1 $((i+100)) $STEPS 0"; echo "010_$i 1 0 $((i+200)) $STEPS 0"
	done
} | xargs -P "$(nproc)" -L 1 bash -c 'one "$@"' _
ok=1
for l in "$W"/0*.log; do
	echo "== $(basename "$l" .log)"; sed 's/^.*report note): //' "$l" | tail -12
	grep -q "RUN: PASS" "$l" || ok=0
done
echo "== control: garbage on a taken word must fail"; sed 's/^.*report note): //' "$W/ctl.log" | tail -2
grep -q "RUN: FAIL$" "$W/ctl.log" || ok=0
[ $ok = 1 ] && echo "ALL PASS" || { echo "FAILED"; exit 1; }
