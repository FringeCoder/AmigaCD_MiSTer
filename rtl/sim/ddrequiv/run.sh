#!/usr/bin/env bash
# ddram_ctrl and its cache against the frozen pair, four seeds in parallel.
# Run from anywhere. Every seed must print RUN: PASS.
set -euo pipefail
cd "$(dirname "$0")"
pids=()
for seed in 1 2 3 4; do
	iverilog -g2012 -DSEED=$seed -o sim_$seed tb_ddram_equiv.sv ddram_ctrl_ref.v ../cachereq/cpu_cache_new_ref.v \
		../../ddram_ctrl.v ../../cpu_cache_new.v ../../ddr_cmd_pipe.v ../../A2065/a2065_ddram_arbiter.v \
		../cache/dpram_sim.v
	(vvp -n sim_$seed > out_$seed.log) & pids+=($!)
done
for p in "${pids[@]}"; do wait "$p"; done
cat out_*.log
ok=1
for seed in 1 2 3 4; do grep -q "RUN: PASS" out_$seed.log || ok=0; done
takes=$(grep -ho "take [0-9]*" out_*.log | awk '{n += $2} END {print n + 0}')
echo "takes on the apply clock over all seeds: $takes"
[ "$takes" -gt 0 ] || ok=0
[ "$ok" = 1 ] && echo "ALL: PASS" || { echo "ALL: FAIL"; exit 1; }
