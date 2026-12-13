#!/usr/bin/env bash
# Fit one placement seed of a Quartus project in CI, and say whether it met
# timing. Used by .github/workflows/fit.yml, one job per seed.
#
#   scripts/ci-fit.sh <project> <seed>
#
# Runs the whole flow (map, fit, asm, sta) in the Quartus 17.0.2 Lite image
# for Cyclone V -- the version the .qsf was last saved with -- and writes
# fit.json:
#
#   {"seed": 4, "setup": 0.123, "hold": 0.045, "ok": true}
#
# "ok" means BOTH worst-case slacks are positive. A hold violation fails at
# every clock, so a good setup number never excuses it; seed_sweep_both.sh
# records how ranking on setup alone nearly shipped a -0.346 hold build.
#
# A slack that cannot be read is a failure, not a zero. The local sweep scripts
# default a missing number to 0, which is "fine" to a reader; here it means the
# report was not produced and nothing about the build is known.
#
# The seed is changed in the .qsf of this checkout only. Each seed runs in its
# own job and checkout, so two fits never share db/ or output_files/ -- the one
# thing the local sweep has to wait to avoid.
set -euo pipefail
proj=${1:?project}; seed=${2:?seed}
IMAGE=${QUARTUS_IMAGE:-theypsilon/quartus-lite-c5:17.0.2.docker1}

case "$seed" in ''|*[!0-9]*) echo "seed must be a number: '$seed'" >&2; exit 2;; esac

sed -i -E "s/^(set_global_assignment -name SEED) .*/\1 $seed/" "$proj.qsf"
grep -q "^set_global_assignment -name SEED $seed\$" "$proj.qsf" || \
	echo "set_global_assignment -name SEED $seed" >> "$proj.qsf"

# The build date is part of the netlist. sys/build_id.tcl writes today's date
# into build_id.v before every compile, AmigaCD.sv puts it in the OSD's config
# string, and a different constant there is a different netlist, so the fitter
# places everything differently. On identical sources, the 20-seed panel of
# 2026-10-20 (row 23, run 39417638838) had a median of -0.496 and that of
# 2026-10-22 (rows 26 and 27) -0.737: the calendar alone moved it further than
# most changes in docs/seed-lottery.md. A panel that compares two changes has
# to hold the date still, so BUILD_DATE (yymmdd) pins it -- in this checkout's
# copy of sys/build_id.tcl only, never in the repository. A release leaves it
# empty and gets the real date, as MiSTer builds always do.
if [ -n "${BUILD_DATE:-}" ]; then
	case "$BUILD_DATE" in [0-9][0-9][0-9][0-9][0-9][0-9]) ;;
		*) echo "BUILD_DATE must be yymmdd: '$BUILD_DATE'" >&2; exit 2;; esac
	sed -i "s/\[clock format \[ clock seconds \] -format %y%m%d\]/$BUILD_DATE/" sys/build_id.tcl
	grep -qF "BUILD_DATE \\\"$BUILD_DATE\\\"" sys/build_id.tcl || \
		{ echo "could not pin BUILD_DATE in sys/build_id.tcl" >&2; exit 2; }
fi

# FMV_DIAG=1 builds the FMV diag window in (AmigaCD.sv): debug taps on the
# DDR3 arbiters, the HPS port, Paula and the 68k PC that cost timing (seed
# lottery rows 44-50). Off unless asked for, in this checkout's .qsf only.
if [ "${FMV_DIAG:-}" = "1" ]; then
	# A newline first: AmigaCD.qsf has none at its end, and without it this
	# line was glued onto the last one and Quartus refused the file (the
	# first fit with FMV_DIAG on, 2026-11-06, every seed at line 349).
	printf '\nset_global_assignment -name VERILOG_MACRO "FMV_DIAG=1"\n' >> "$proj.qsf"
fi

# RTG_BLITTER=1 builds the RTG hardware blitter in (AmigaCD.sv, rtg.v). It
# does not fit beside the rest of the core (4208 of 4191 LABs, 2026-12-13).
if [ "${RTG_BLITTER:-}" = "1" ]; then
	printf '\nset_global_assignment -name VERILOG_MACRO "RTG_BLITTER=1"\n' >> "$proj.qsf"
fi

# WORKBENCH=1 is the optional Workbench build: the RTG blitter in, and to make
# room for it the CD32 FMV board and the floppy drive sounds out (NO_FMV,
# NO_DRIVE_SOUNDS; together ~1,600 ALMs, the blitter ~2,000). Built only when
# asked for; the default build is the games build, unchanged.
if [ "${WORKBENCH:-}" = "1" ]; then
	printf '\nset_global_assignment -name VERILOG_MACRO "RTG_BLITTER=1"\n' >> "$proj.qsf"
	printf 'set_global_assignment -name VERILOG_MACRO "NO_FMV=1"\n' >> "$proj.qsf"
	printf 'set_global_assignment -name VERILOG_MACRO "NO_DRIVE_SOUNDS=1"\n' >> "$proj.qsf"
fi

status=0
docker run --rm -v "$PWD":/project -w /project "$IMAGE" \
	quartus_sh --flow compile "$proj" -c "$proj" > "fit_$seed.log" 2>&1 || status=$?
tail -40 "fit_$seed.log"
# What the fit used. A path that slows by a nanosecond with no change to its
# own source usually means the fitter ran out of something -- DSP blocks most
# of all, which turns a hard multiplier into ALM logic -- and only this says so.
cat "output_files/$proj.fit.summary" 2>/dev/null || echo "no fit summary"
# Where the SDRAM address and bank pins sit on the die. The chipset -> sd_addr
# family ends in the I/O cell of each pin, and its last hop is a fixed route
# of several ns to whichever pins are farthest from the logic -- so which pins
# those are, and where, is what a placement constraint would be built from.
echo "== SDRAM address/bank pins: name ; pin ; bank ; X ; Y =="
grep -E '^; SDRAM_(A|BA)\[' "output_files/$proj.fit.rpt" 2>/dev/null | awk -F';' '!seen[$2]++ {print $2";"$3";"$4";"$5";"$6}' || true

rpt="output_files/$proj.sta.rpt"
# The worst figure the flow's STA printed. AmigaCD.qsf has
# TIMEQUEST_MULTICORNER_ANALYSIS OFF, so that is ONE corner (the MiSTer
# template's default), not every corner: ok and the pick go by it. The
# family table below is over every corner, and its all_setup can be worse
# (seed-lottery row 54, seed 4: +0.029 here, -0.040 there). Both are kept;
# the corner column in the family table says which corner that was.
slack() {
	grep -hoE "Worst-case $1 slack is [-0-9.]+" "$rpt" 2>/dev/null \
		| grep -oE "[-0-9.]+$" | sort -g | head -1
}
setup=$(slack setup || true); hold=$(slack hold || true)

ok=false
if [ "$status" = 0 ] && [ -n "$setup" ] && [ -n "$hold" ] && [ -s "output_files/$proj.rbf" ] \
   && awk -v a="$setup" -v b="$hold" 'BEGIN{exit !(a>0 && b>0)}'; then
	ok=true
fi
# Where it failed, when it did. The slack figures above say how much; this
# says which paths, in the job log itself (scripts/ci-sta-paths.tcl). Seconds
# against a 40-minute fit, and it only runs when there is something to show.
if [ "$ok" != true ] && [ -d db ]; then
	rm -f "paths_$seed.rpt"
	docker run --rm -v "$PWD":/project -w /project "$IMAGE" \
		quartus_sta -t scripts/ci-sta-paths.tcl "$proj" 25 "paths_$seed.rpt" > "paths_$seed.log" 2>&1 || true
	if [ -s "paths_$seed.rpt" ]; then head -1500 "paths_$seed.rpt"
	else echo "no path report; quartus_sta said:"; tail -30 "paths_$seed.log"; fi
fi

# Every seed, passing or not: the worst slack of each recurring path family
# (scripts/ci-sta-families.tcl). A closed seed's margins are as much a finding
# as a failed seed's paths, and the families are what the pick job compares
# across the panel.
fams='{}'
if [ -d db ]; then
	rm -f "families_$seed.txt" "family_paths_$seed.rpt"
	docker run --rm -v "$PWD":/project -w /project "$IMAGE" \
		quartus_sta -t scripts/ci-sta-families.tcl "$proj" "families_$seed.txt" "family_paths_$seed.rpt" > "families_$seed.log" 2>&1 || true
	if [ -s "families_$seed.txt" ]; then
		echo "== path families, worst setup slack over all corners =="
		cat "families_$seed.txt"
		fams=$(awk 'BEGIN{printf "{"} {v=($2=="none")?"null":$2; printf "%s\"%s\": %s", (NR>1?", ":""), $1, v} END{printf "}"}' "families_$seed.txt")
	else
		echo "no family report; quartus_sta said:"; tail -30 "families_$seed.log"
	fi
fi

# Which date the netlist carried, so two panels can be checked comparable.
built=$(sed -nE 's/.*BUILD_DATE "([0-9]+)".*/\1/p' build_id.v 2>/dev/null | head -1)
printf '{"seed": %s, "setup": %s, "hold": %s, "ok": %s, "flow_status": %s, "build_date": "%s", "families": %s}\n' \
	"$seed" "${setup:-null}" "${hold:-null}" "$ok" "$status" "${built:-unknown}" "$fams" | tee fit.json

# The flow failing outright is this job's failure. Missing timing is reported
# in fit.json and judged by the caller, which knows whether it is a release.
[ "$status" = 0 ] && [ -s "output_files/$proj.rbf" ]
