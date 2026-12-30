#!/usr/bin/env bash
# tb_fx_data under Verilator (Icarus does not take the fx68k): AGE=2 on two
# seeds must pass, AGE=20, the control, must fail. Run from anywhere.
set -euo pipefail
cd "$(dirname "$0")"
ln -sf ../../fx68k/microrom.mem ../../fx68k/nanorom.mem .
pids=()
for c in "2 1" "2 2" "20 1"; do
	set -- $c
	(verilator --binary --timing --no-assert -j 4 -O3 --x-initial fast -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-MULTIDRIVEN -Wno-BLKANDNBLK \
		--top-module tb_fx_data -GAGE=$1 -GSEED=$2 -Mdir obj_$1_$2 \
		tb_fx_data.sv ../../fx68k/fx68k.sv ../../fx68k/fx68kAlu.sv ../../fx68k/uaddrPla.sv > build_$1_$2.log 2>&1 \
		|| { tail -20 build_$1_$2.log; exit 1; }
	./obj_$1_$2/Vtb_fx_data +verilator+seed+$2 > out_$1_$2.log) & pids+=($!)
done
for p in "${pids[@]}"; do wait "$p"; done
cat out_*.log
grep -q "RUN: PASS" out_2_1.log && grep -q "RUN: PASS" out_2_2.log && grep -q "RUN: FAIL" out_20_1.log \
	&& ! grep -q " 0 mismatches" out_20_1.log && echo "ALL: PASS" || { echo "ALL: FAIL"; exit 1; }
