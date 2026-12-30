# The seed lottery, measured

The ledger below lists every timing attempt and its result; check it before
trying something, and add a row for each new one.

Until 2026-10-17 a build of this core closed timing on one placement seed in
59 (seed 39, setup +0.005 ns). Every RTL change re-rolled placement, so every
change needed a fresh sweep and the result was luck. This records what was
measured, what was changed, and how to keep measuring.

## How to measure

`fit.yml`, dispatched with a seed list, fits each seed in its own job. Every
job runs `scripts/ci-sta-families.tcl`, which prints the worst setup slack of
each recurring path family on that seed -- passing seeds included -- and the
pick job prints the **panel**: how many seeds close, the median setup slack,
and per family the median, worst and number of seeds it fails in.

Judge a change by the panel on a fixed seed list, never by the best seed.
The list used throughout was `1,2,3,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,39`.

The same family moves by up to 0.6 ns between panels from placement alone
(B.ss_ctrl read -0.26, +0.17 and -0.42 on three netlists that did not touch
it), so read a single family's shift of less than ~0.3 ns as noise. The panel
median is steadier.

The gate (`ci-fit.sh`) is the slow 100 C corner only, as in upstream
(`TIMEQUEST_MULTICORNER_ANALYSIS OFF`). The family report takes the minimum
over every corner, so a seed can close the gate with a family negative at the
slow -40 C corner -- ascal's polyphase filter, usually.

## Ledger: every attempt, and what it did

Check here before trying something. One row per attempt, kept or not, with
the panel that judged it. "Median" is the panel's all_setup median on the
fixed seed list of its time (1-20,39 before the 10-17 sync; 21-38,41,42
after). Details are in the sections below. Add a row for every attempt,
including the ones that are reverted.

| # | target | change | commit | result | verdict |
|---|---|---|---|---|---|
| 1 | B, K | drive_sounds DDR3 data register; MAX_FANOUT on freeze / peek_scan | 4a57b79b | median -0.854 -> -0.990 | kept (part of the set that led to row 5) |
| 2 | A (CIA-B) | port B pins from a lookahead register; reset-only config false paths | 3805f67b | -0.990 -> -0.540; chipset family -0.99 -> +0.08 | kept |
| 3 | M | `MISTER_DISABLE_ADAPTIVE` (no ascal adaptive filter) | -- | -0.526; moved only ascal, freed ~160 ALMs | reverted: the filter is a feature |
| 4 | B | MAX_FANOUT on sdram_ctrl's CPU activate select | 47090495 | -0.540 -> -0.418 | kept |
| 5 | B (ss) | ss_ctrl port claim (`port_own`) as a lookahead register | e20bf7c4 | -0.418 -> -0.280, 2/20 close | kept |
| 6 | D, G | `cpu_rdq`: registered RAM return into the CPU | fb9559cc | -0.524 -> -0.661 (D/G improved, C/F/H/L worse); -1.069 with the review fixes on top | reverted (1a6aea8e): -0.465 |
| 7 | -- | review fixes + SFC/DFC in the save state | 20dd657c, fa22f9d7 | no measurable cost once cpu_rdq was out | kept (correctness) |
| 8 | -- | Template_MiSTer sys/ sync (YC #120/#114, audio pins #119) | 1219ec87 | alone: -0.465 -> -0.374; M worse (19/20) | kept |
| 9 | -- | Flink AGA sprite fine-start fix | f9399d6c | alone: A +0.328 -> -0.024; with row 8: -0.539 | kept (correctness, hardware-confirmed) |
| 10 | A | a lighter sprite fix | -- | not built: the fix is 5 regs + 5 LUTs per sprite, the minimum for a 0-3 clk delay | rejected; A's drop was placement, not size |
| 11 | hold | false path a2065 `int2` -> `int2_s1` (2-FF synchroniser) | 279cc64c | removes 1 of 3 hold failures in 60 fits | kept |
| 12 | hold | false path a2065 `csr*_out` -> `csr_shadow` | -- | not done: 16-bit word without a synchroniser; timing it is what keeps a CSR0 read coherent | rejected |
| 13 | A | blitter pointer bank read at `ptrsel`, off Agnus's DMA priority mux | e88e57ba | A -0.136 (15/20) -> +0.845 (0/20); median -0.539 -> -0.372 | kept |
| 14 | L | ss_ctrl restore decisions from registered compares (`pay_eq_*`, `crc_eq`) | da9174e6 | L -0.247 (17/20) -> -0.163 (15/20), under the noise line; median -0.372 -> -0.549 (D -0.301, G -0.297) | reverted (c4e0507e); the DDR3-backed restore bench `rtl/sim/ssload` is in da9174e6 for reuse |
| 15 | H, F | cpu_cache_new `sdr_read_req` from its own expression, off the state machine's next-state decode | c496d5b1 | F -0.185 (14/20) -> +0.135 (4/20), H -0.254 -> -0.052 (11/20); median -0.372 -> -0.355; **1/20 close** (seed 35, +0.051) | kept |
| 16 | L | every restore refusal from a registered flag: magic, version, length, core_words (`rd_*_bad`, `len_bad`), fingerprint (`kick_eq`), payload CRC (`crc_eq`, row 14's) | 0a8fe3b7 | L -0.285 (19/20) -> -0.189 (17/20), under the noise line; median -0.355 -> -0.459, 1 -> 0 close (H -0.247, F -0.145, D -0.175, G -0.099) | reverted (5029a4a3); the 120-round restore bench with every refusal kind is in 0a8fe3b7 for reuse |
| 17 | H | MAX_FANOUT 16 on ddram_ctrl's `ss_port_own` (DDR3 port-0 grant, >100 loads) | 2b894af6 | took effect (8 copies), ss_port_own paths gone; H -0.052 -> -0.055 (11/20 both), median -0.355 -> -0.393, 1 -> 0 close | reverted (85328d13): it removed one seed's outlier, which the panel does not count |
| 18 | L | multicycle 2 from ss_ctrl's `shadow_rd_addr` into ss_ctrl (the shadow readback round trip; the address is held >= 6 clk_114 cycles at every read, checked in rtl/sim/ssown) | d6f02c61 | L -0.285 (19/20, worst -1.083) -> -0.159 (14/20, worst -0.696); vs the same RTL's 2b894af6 panel -0.316 (18/20, worst -2.960); median -0.355 -> -0.519 (D, G, M re-rolled) | kept: a proven constraint, its own family better on median, count and worst, the median drop in families it does not reach |
| 19 | hold | false path into `ss_dbg_meta` (first stage of the diagnostics' 2-FF synchroniser); same panel as row 18 | d6f02c61 | 0 hold failures in 20 (worst +0.174), against 2 on the panel before | kept |
| 20 | D, G | row 6 again: `cpu_rdq`, the RAM return registered at clk_114 with the port select applied (lookahead; equal to the old mux on every clk_sys edge), on the merged netlist | ad8aa2a7 | S (was D) -0.255 (20/20) -> +0.101 (6/20), G -0.211 -> +1.139 (0/20); but C +0.510 -> -0.129 (12/20), F -0.005 -> -0.399 (20/20), H -0.105 -> -0.596 (20/20), L -0.159 -> -0.323 (19/20); median -0.519 -> -0.728, 0/20 close either way | reverted (row 6's result again: the wall moves to the caches and ddram_ctrl, and the total gets worse) |
| 21 | L | the RTL answer to row 18: `ss_regshadow` registers its set/clear readback (DMACON/INTENA/ADKCON) on the array read's clk_sys edge, so nothing from `shadow_rd_addr` reaches ss_ctrl and row 18's multicycle is removed (proven in rtl/sim/regshadow) -- panelled on cf8f795c, i.e. without row 20 and with the 68030-no-MMU save state change (75772818: a 7-bit CACR restore mux and a reset term in the kernel), which is small and on the CPU side | 89e08f32 | L -0.159 (14/20) -> -0.275 (17/20), median -0.519 -> -0.582, 0/20 close either way; best seed 31 -0.290 (run 39341492928) | kept on the owner's call (2026-10-20): within noise, not an improvement by the rule, but an RTL fact in place of an SDC exception, proven equivalent in rtl/sim/regshadow |
| 22 | D, G | the TG68K takes a RAM read only when its data is two clk_114 old (cpu_rdgate: ready one clk_114 behind ack, data ANDed with it) and AmigaCD.sdc says so with a -start multicycle; the caches ack read hits from IDLE (fast_hit) so hits keep their latency. Costs a clk_sys on ~10% of TG68K reads (misses/fills ending on the tight edge), none on hits; fx68k untouched. Proven in rtl/sim/rdgate | d7823233 | median -0.556 -> -0.877, 0/20 close; D -0.344 -> -0.310, G -0.363 -> -0.233 (both still failing in 16-18/20); C +0.348 -> -0.335 (19/20), F -0.206 -> -0.520, H -0.275 -> -0.605, L -0.225 -> -0.448 (all 20/20) | reverted: the target barely moved and every cache family paid for it |
| 23 | all (area) | remove five save-state retiming banks that re-time crossings AmigaCD.sdc already false-paths: the restore vector bank ss_state_out_q (2346), the CIA capture regs (394) and restore regs (394), Akiko's capture (1052) and restore (1052) -- 5238 flops, ~10% of the design's registers. Not a path fix: the D/G split showed every seed still 0.34-0.54 ns short without D/G, each in a different family, at 84% ALMs | b80fca71 | median -0.556 -> -0.496, 0/20 close (best seed 27, -0.039); H -0.275 -> -0.177, L -0.225 -> -0.054, F -0.206 -> -0.100, G -0.363 -> -0.405, D, C, M unchanged; no hold failures; registers 52,321 -> 48,441 but ALMs only 35,075 -> 34,913 | kept: the median and three families better, none clearly worse -- though every shift is under the noise line |
| 24 | D, G | option 1: row 22's read gate and multicycle WITHOUT the fast hit, on row 23's netlist. Costs a clk_sys on every TG68K cache hit (44% of reads in rtl/sim/rdgate); fx68k untouched | 04926004 | median -0.496 -> -0.493, 0/20 close (best 38, -0.200); D -0.344 -> -0.100 (14/20), G -0.405 -> -0.026 (11/20); C +0.379 -> +0.100, H -0.177 -> -0.209, L -0.054 -> -0.096, F, M unchanged | reverted on the owner's call: the target moves a lot, the total does not, and every TG68K cache hit pays a clk_sys |
| 25 | D, G | option 2: row 24's gate plus a LEAN fast hit -- the tag compare drives only ack/state/tag write (data and tag-write words load in IDLE on every TG68K read select), no address comparator (a registered fast_hit-was-on guard instead; rtl/sim/rdgate check H proves the address never moves under a fast-hit select). Hits keep their latency; ~9.5% of TG68K reads (misses ending on the tight edge) a clk_sys later | 406e0a62 | median -0.496 -> -0.764, 0/20 close (best 36, -0.236); D -0.574, G -0.637 (19/20 each), L -0.231 (20/20), H -0.265 | reverted: worse than row 23 and row 24 on every count |
| 26 | all (tool) | `PLACEMENT_EFFORT_MULTIPLIER 4.0` and `ROUTER_TIMING_OPTIMIZATION_LEVEL MAXIMUM` in AmigaCD.qsf on row 23's sources (raised by an external review) | 8312cd4a | **a no-op**: `OPTIMIZATION_MODE "HIGH PERFORMANCE EFFORT"` already sets both -- the fit report of row 27, which does not assign them, lists them at 4.0 and MAXIMUM, and rows 26 and 27 match on every seed to the picosecond. Its panel, median -0.737 (0/20; D -0.707, G -0.614, H -0.321), is row 23's sources fitted on 2026-10-22 instead of 2026-10-20: the build date (see "The build date is a seed" below) | reverted (75c43a38); finding: the gap to row 23 is the calendar, not the settings |
| 27 | D, G | a floating, auto-sized, non-reserved LogicLock region over cpu_wrapper and both cpu_cache_new instances (raised by an external review) | ea22b845 | **never applied**: "Current license file does not support LogicLock regions. The Quartus Prime software removes all the LogicLock regions" (Critical Warning 140003) -- 17.0 Lite has no LogicLock. Fit identical to row 26 on all 20 seeds | reverted; floorplanning is closed to this toolchain |
| 28 | all (upstream) | the 2026-10-22 resync with Minimig-AGA (content merge 0bf2ab1 -> 5b93485b): SDRAM-backed Fast RAM, the SDRAM proxy and prefetch in ddram_ctrl and 26eb46a's SDRAM controller out; cycle-exact 68EC020, 68030 40/50MHz and Fast, trap_tw and rp_log in the kernel, and one-cycle throttle multicycles (cycles|hold, inflight -- matched, no "Ignored filter") in. Compared at the SAME build date (261022) with rows 26/27, which are the pre-sync tree | 341d501e | median -0.737 -> -0.651, 0/20 close either way (best 31, -0.192); H -0.321 -> -0.074 (19 -> 14/20), L -0.151 -> +0.171 (15 -> 5), F -0.156 -> -0.032 (16 -> 11), B -0.072 -> +0.185 (12 -> 6); D -0.707 -> -0.639, G -0.614 -> -0.585 (19/20 each); M +0.072 -> -0.091 (5 -> 16, ascal unchanged: placement); worst hold +0.146; ALMs 35,002 -> ~35,005 (the removal and upstream's CPU additions cancel) | kept (it is upstream). The wall is now D and G nearly alone, which is why row 24's gate is re-panelled as row 29 |
| 29 | D, G | row 24's read gate (cpu_rdgate, ready and data gated by ack & ack_q, writes undelayed) and its -start multicycle, re-applied on the resynced tree, same build date (261022) as row 28 | 94d3560e | median -0.651 -> -0.724, 0/20 close (best 42, -0.113); D -0.639 -> -0.482, G -0.585 -> -0.470 (18 and 19/20 still failing); F -0.032 -> -0.155 (17/20), H -0.074 -> -0.208 (18/20), C +0.363 -> +0.095, M -0.091 -> -0.366; worst hold +0.179. D and G's worst launch moved from cpu_dat_r to the cache's cpu_ack register, through zram_sel's mux and the gate into the TG68K in one clk_114 (seed 21: -0.60 / -0.69) | superseded by row 30 (the same gate on registered terms only), built on top of it |
| 30 | D, G | the read gate on registered terms only: ready and the data gate are ack_q & ram_cs & ram_cs_q (cs drops it on the edge the request ends, cs_q stops the previous request's ack completing the next), writes too, so the cache's ack is in no single-cycle path into the TG68K -- except through the en (fx68k) mux, see row 31. Proven in rtl/sim/rdgate (new checks D, F); falsified without cs (A) and without cs_q (F, A). Costs a clk_sys on ~53% of reads, and on writes | 8eba7fb2 | 19 of 20 seeds: median -0.651 -> -0.645, 0 close (best 23, -0.241); **D -0.639 -> +0.392 (19 -> 1/19 failing)**, G -0.585 -> -0.106 (19 -> 11/19); but B +0.185 -> -0.265 (6 -> 15/19), C +0.363 -> -0.051 (1 -> 11/19), E +0.502 -> +0.136; F, H, L, M about level. B and C's worst paths do not start at ram_cs (RDindex_A/rp_cnt -> sd_addr; the caches' tag RAM -> cpu_ack): placement. G's remaining worst runs cpu_ack_l -> the en mux of ready_l -> long_ack -> data_read -> opcode (seed 41, -1.274) | superseded by row 31 (the en mux split), built on top of it |
| 31 | D, G | the TG68K's ready and ready_l are the registered v unconditionally; the fx68k gets the raw ready on its own output (ready_fx), wired to its DTACK only. Row 30's en mux had kept the live ack in front of the TG68K through its en = 0 input (seed 41, cpu_ack_l -> ready_l -> long_ack -> data_read -> opcode, -1.274). Same behaviour as row 30 for the running TG68K; rtl/sim/rdgate E checks ready_fx | 09a2f928 | 18 of 20 seeds: **median -0.651 -> -0.224, 4 of 18 close** (22 +0.103/+0.250, 42 +0.022, 30 +0.019, 26 +0.011; setup/hold at the slow 100 C gate); D +0.510 and G +0.482 (0/18 failing each); B +0.286, C +0.387, E +0.704 back to row 28 or better; what is left is H -0.093 (11/18), F +0.018 (7/18), L, M. The family figures are the minimum over every corner, and M (ascal) is negative at another corner on seeds 22, 26 and 30 though positive at 100 C (+0.115, +0.207, +0.160) | **kept**: the first seeds to close since the 68030 save states. The closes hold for build date 261022 only (see "The build date is a seed") |
| 32 | all (upstream) | the 2026-10-24 Minimig-AGA sync to b988bd09 (#62): the 68EC030, the CPU cache's cpu_cs fix, sdram_ctrl's write_req on cache_wr_ack, the #281 revert; merged as b8079fce. Panel at build date 261024 | b8079fce | **0/20 close, median -1.318** (best 36, -0.290); **B_114_to_sd_addr / B.ss_ctrl -1.318 (20/20, worst -2.126)**, A.cpu_wrapper 7/20, C -0.304 (14), H -0.220 (16), B.sdram_ctrl -0.305 (12), M -0.331 (18); worst hold -0.336 (seed 30). Worst path: ss_dma's sd_addr / port_own through AmigaCD.sv's cpuAddr mux and the RAS slot mux into sd_addr at the pins, 2.9 ns of its route the last hop | regression, attributed by row 33; fixed by row 34 |
| 33 | -- (baseline) | row 31's tree as released (f4c8b713, identical to 92e1ea63, cd32-native-mvp before #62), re-fitted at build date 261024 to compare with row 32 on the same date | f4c8b713 | 1/20 close (seed 23, +0.007/+0.243), median -0.256; B.ss_ctrl +0.029 (9/20), B_114 -0.092 (12/20), A.cpu_wrapper +0.638 (1/20), M -0.226 (19/20), F/H +0.041 (8/20 each), L +0.129 (6/20); worst hold +0.108. Against row 31's 261022 panel (median -0.224, 4/18 close) the build date alone moved the median 0.03 ns | baseline: row 32's B collapse is the merge, not the date or placement noise (1.35 ns on the median, every seed) |
| 34 | B, A | the read cache's RAS slot takes its address from cacheAddr, cpuAddr registered, so AmigaCD.sv's ss_port_own address mux ends in a register and sd_addr's input is register to register through the slot mux only; writes already did (writeAddr). No latency: the earliest slot is 3 clocks after cpuCS (measured); rtl/sim/sdram/tb_sdram_fill proves the address (falsified: 4+ clocks late fails) | a94ed0c4 | median -1.318 -> **-0.481**, 0/20 close (best 31, -0.071/+0.252); **B.ss_ctrl gone (no path), B_114 -1.318 -> +0.252 (20 -> 4/20)**, **A_sys_to_sd_addr +0.182 -> +1.175 (7 -> 0/20)**, C -0.304 -> +0.182 (14 -> 0); H -0.126 (11), M -0.103 (14), F +0.037 (8), E +0.625 (5), L +0.291 (3). all_setup's median is below every named family's: the worst path on seeds 22, 27, 38 is the read gate (ram_cs, cpu_rdgate cs_q / ready_q) into the TG68K (opcode, data_write_tmp; -0.510, -0.955, -0.752), which no family names; seed 36's is sdram_ctrl's rcnt into sd_ras (-0.492) | kept: B and A are fixed and better than row 33 on both; what is left is the read gate, row 35 |
| 35 | -- (seeds) | row 34's tree (a94ed0c4; head 79669d21 adds only docs and families) on seeds 1-20, build date 261024, with the new Q.rdgate_to_cpu and R.sdram_refresh families | 79669d21 | **2/20 close (best 20, +0.035/+0.241)**, median -0.401; **Q.rdgate_to_cpu -0.354 (17/20, worst -0.906)** is now the wall, all_setup -0.445 (19/20); M -0.092 (14), H -0.032 (11), F +0.052 (10), C +0.202 (6), E +0.461 (5); R.sdram_refresh +0.311 (2/20); A 0/20, B_114 +0.399 (3/20) | kept: SEED 20 pinned for the next candidate (below). Next lead is Q, whose structural fix costs a clk_sys on some reads (row 24's trade) and waits on the owner |
| 36 | -- (baseline) | cd32-native-mvp as merged after the 2026-10-26 Minimig-AGA sync (#64, f37fd4a), seeds 1-20, build date 261028, to compare with row 37 on the same date | f37fd4a | **7/20 close (best 12, +0.142/+0.224)**, median -0.2345, worst hold +0.103; all_setup -0.332 (16/20); M.ascal -0.032 (12/20), F.ddram_cache +0.201 (7), H.ddram_ctrl +0.195 (7), B_114/B.sdram_ctrl +0.208 (4), Q.rdgate_to_cpu +0.165 (4), C +0.416 (3), L +0.324 (3), E +0.964 (2), G +0.570 (1); A.cpu_wrapper +2.296 (0), A.chipdma_arb +3.376 (0). fit run 40676865692 | baseline for row 37 |
| 37 | all (upstream + ours) | the 2026-10-28 Minimig-AGA sync (1abd1fa PBX status last, 3192739 16-bit sector counter, f1af4fe cpu_wrapper skip_rd, c1f14c3 denise BPLAM) plus core-side CD32 sector pacing in akiko.v (after ce1f386: a 19-bit tick counter gating the PBX ship, rate from status[62:61]); claude/resync-upstream-70pn9b. Seeds 1-20, build date 261028 | 844bb0e | **3/20 close (best 15, +0.185/+0.223)**, median -0.2765 (row 36 -0.2345), worst hold +0.127; all_setup -0.381 (19/20); M.ascal -0.141 (15/20), H.ddram_ctrl -0.056 (11), F.ddram_cache -0.007 (10), Q.rdgate_to_cpu +0.131 (7), B_114/B.sdram_ctrl +0.245 (5), L +0.234 (3), C +0.302 (2), K +0.683 (1); E 0/20 (was 2), G 0/20 (was 1); A.cpu_wrapper +1.830 (0), A.chipdma_arb +3.197 (0). fit run 40676859466 | kept: a closing build (seed 15). The median moves 0.04 ns and every family that got worse (H, F, M, Q, all ddram/ascal/rdgate) is one the change does not touch, inside the ~0.3 ns placement band; the two the change does touch keep 1.8 and 3.2 ns of margin. Closing seeds 7 -> 3 is the real cost, a placement draw on a new netlist rather than a new wall. |
| 38 | -- (baseline) | cd32-native-mvp after #65 (5d16e5b: the 10-28 sync and core CD32 sector pacing), seeds 1-20, build date 261029, to compare with row 39 | 5d16e5b | **10/20 close (best 14, +0.179/+0.251)**, median -0.003, worst hold +0.202; all_setup -0.046 (17/20); M.ascal -0.037 (13/20), F/H +0.163 (4), L +0.220 (2), Q.rdgate_to_cpu +0.177 (2), B_114/B.sdram_ctrl +0.593 (1), C +0.415 (1); A.cpu_wrapper +2.434 (0), D +0.580 (0), G +0.609 (0). fit run 40839809430 | baseline for row 39. Against row 37 (the same tree plus nothing, at 261028: 3/20, -0.2765) the build date alone moved this tree from 3 to 10 closing seeds |
| 39 | B, A, Q (upstream) | the 2026-10-29 sync: the Action Replay cartridge (Minimig-AGA bf5d061: cart.v AR mode, cpu_wrapper ar_fetch, the RAM address mux ar_vsel ? ar_vadr : ram_address_out into minimig_sram_bridge, cart_data_mask ANDed into cpu_data_in, no $A80000 Kickstart mirror with it fitted) on status[63], plus hps_io FFB (76dd8f5, FFB=0). Seeds 1-20, build date 261029; merged as b7810b0 (#66) | ce9836c | **4/20 close (best 2, +0.118/+0.249)**, median -0.1535 (row 38 -0.003), worst hold +0.172; all_setup -0.283 (18/20); **B_114/B.sdram_ctrl +0.593 -> +0.067 (1 -> 9/20)**, A.cpu_wrapper +2.434 -> +1.601 (0/20), Q +0.177 -> +0.153 (2 -> 6), L +0.220 -> +0.103 (2 -> 6), M -0.144 (14), H +0.091 (7), F +0.120 (6), E +0.927 (1); D +0.590, G +0.713 (0). fit run 40839805401 | **probable regression, kept on the owner's call** (merged before row 38 was in). Rows 37 and 38 are one tree on two dates and went from 3 to 10 closing seeds, so the close count alone proves little; but B falls 0.53 ns, past the ~0.3 ns placement band: the likely cause is the new ar_vsel mux on the chip RAM address, which reaches sd_addr -- a hypothesis, not yet shown by a path report. Next step if it matters: register ar_vsel/ar_vadr, or read the B family's worst path on a row 39 seed to confirm |
| 40 | -- (baseline) | cd32-native-mvp after #66 (the Action Replay) and #67 (ARM CPU: flat 68k window, bridge write queue, DDR3 chip RAM shadow), b9e3f81, seeds 1-20, build date 261030, to compare with row 41 | b9e3f81 | **4/20 close (best 19, +0.155/+0.248)**, median -0.1575, **worst hold -0.083**; M.ascal -0.103 (17/20), Q.rdgate_to_cpu +0.044 (9), H +0.036 (9), F +0.067 (7), L +0.332 (5), E +0.589 (3), C +0.410 (2), **B_114/B.sdram_ctrl +0.681 (1)**, D +0.361 (1); A.cpu_wrapper +1.425 (0), G +0.452 (0). fit run 41134753565 | baseline for row 41. **Revises row 39:** this tree carries the Action Replay and its B_114 is +0.681, so row 39's B collapse (+0.067) was most likely placement, not the ar_vsel mux |
| 41 | A, D, G (upstream) | the 2026-10-30 sync: the 68EC020 instruction cache and chip bus fetch (Minimig-AGA 09226f7, plus our ss_resume clear), the RAM readies last in the TG68K enable (897af79), the CPU requests last at the SDRAM address pins (6599190), Agnus' final D write (6e84afe), userio (69fb350). Seeds 1-20, build date 261030 | 4a4a178 | **1/20 close (seed 8, +0.064/+0.194)**, median -0.2605 (row 40 -0.1575), worst hold +0.006 (row 40 -0.083); all_setup -0.342 (20/20); **M.ascal -0.293 (19/20, worst -0.688)**, Q +0.108 (7), H +0.153 (7), F +0.178 (6), L +0.162 (6), C +0.322 (2); **B_114/B.sdram_ctrl +0.900 (0)**, A.cpu_wrapper +1.248 (0), D +0.360 (0), G +0.320 (0), E +1.015 (0). fit run 41134749938 | no family the change touches fails more often: cpu_wrapper -0.18, D unchanged, G -0.13 (all inside the ~0.3 ns band and far from zero), and B (the SDRAM pin restructure) and Q improve. The close count falls 4 -> 1 and the median 0.10 ns, on ascal, which the change does not touch; read as placement until a second date says otherwise. ascal is now the wall on both rows |
| 42 | FMV (new) | the CD32 FMV front end (FringeCoder/AmigaCD docs/fmv-plan.md phase 2): rtl/fmv (register file, event/update FIFOs, a DDR3 master behind a second a2065_ddram_arbiter), Gary's $200000 decode, the autoconfig entry ahead of Z2 RAM. Off by default (status[64]). Seeds 1-20, build date 261030 | 53e6d3f | **2/20 close (best 11, +0.096/+0.249)**, median -0.164 (row 41 -0.2605), **worst hold -0.398** (row 41 +0.006); all_setup -0.278 (18/20); M.ascal -0.127 (15/20), Q +0.144 (5), H +0.018 (10), F +0.041 (9), L +0.057 (8), C +0.473 (3), K +0.516 (1); B_114/B.sdram_ctrl +0.938 (0), A.cpu_wrapper +1.580 (0), A.GARY +4.118 (0), D +0.368 (0), G +0.456 (0), E +0.770 (0), N.a2065_arb_to_ddram +1.374 (0). fit run 41463624329 | no regression on setup: the families the change touches (GARY, cpu_wrapper, N, G) sit far from zero, and the median and close count both improve. H, F and L lose 0.10-0.14 ns, inside the ~0.3 ns band. **The hold figure is new and not yet attributed**: the FMV crossings (two gray FIFOs, the mreq/mack toggles) carry no SDC exceptions, and per AmigaCD.sdc any exception waits for a path report |
| 43 | FMV v4 | contract v4: off, the FMV front end holds its session counters at 0 and leaves DDR3 alone (a two-flop status[64] sync into fmv_ddr, a few clears in fmv_bus). The fix for the first hardware run. Seeds 1-20, build date 261030, to compare with row 42 | b93d4c4 | **0/20 close (best 4, -0.012/+0.160)**, median -0.202 (row 42 -0.164), worst hold -0.371 (row 42 -0.398; negative on seeds 2 and 6, not 12 as before); all_setup -0.297 (20/20); **M.ascal -0.174 (18/20)**, **Q.rdgate_to_cpu -0.124 (13/20, worst -0.692)**, H +0.102 (5), F +0.129 (4), L +0.281 (2), B +0.991 (1), D +0.348 (1), E +1.040 (1), G +0.326 (1), C +0.506 (0), K +0.593 (0); A.GARY +3.713 (0), A.cpu_wrapper +1.216 (0), N +1.211 (0). fit run 41481408089 | the change is 30-odd flops in the FMV block; the median moves 0.04 ns, inside the ~0.3 ns band, and the families nearest it (N, GARY, cpu_wrapper) stay far from zero. What lost the close count is Q (5 -> 13 of 20) and ascal, neither of which the change touches: read as placement. H, F and L recover what they lost in row 42. The negative hold moved from seed 12 to seeds 2 and 6, which also points at placement rather than a fixed FMV path, though it is still unattributed |
| 44 | FMV diag | the FMV front end's state on hps_ext 0xFA00 for the gate 1 diagnosis: fmv_ddr state, dwell and counters, a 112-bit two-flop sample into clk_sys, a 128-bit word through minimig and AmigaCD.sv into hps_ext's read mux. Seeds 1-20, build date 261030, to compare with row 43 | a17d2eb | **2/20 close (best 17, +0.033/+0.168)**, median -0.3275 (row 43 -0.202), worst hold -0.248 (row 43 -0.371); all_setup -0.437 (20/20, worst -0.868); **M.ascal -0.185 (19/20)**, Q +0.124 (7), L +0.127 (6), H +0.190 (3), F +0.295 (2); B +0.795 (0), C +0.548 (0), D +0.399 (0), E +0.928 (0), G +0.441 (0), K +0.631 (0); A.GARY +3.167 (0), A.cpu_wrapper +1.504 (0), N +1.100 (0). fit run 41503695620 | the median falls 0.13 ns, inside the ~0.3 ns band, while the close count goes 0 -> 2 and Q recovers (13 -> 7 of 20): the two move in opposite directions, which reads as placement. No family the change touches is near zero; ascal remains the wall. The diag window is a debug aid: once gate 1 is understood, taking it out (or behind a define) gives back its ~250 flops |
| 45 | FMV arbiter diag | the four DDR3 arbiters' state (fmv_arb, mirror_arb, dsnd_arb, ddram_ctrl's own and its q2 skid) on the FMV diag window: a debug output and two 8-bit grant counters per a2065_ddram_arbiter, sampled into a 128-bit clk_114 register, two flops into clk_sys, into hps_ext's read mux. Seeds 1-20, build date 261030, to compare with row 44 | 156081b | **1/20 close (best 6, +0.049/+0.224)**, median -0.2245 (row 44 -0.3275), **worst hold +0.088** (row 44 -0.248: no seed fails hold); all_setup -0.305 (20/20, worst -0.887); M.ascal -0.112 (18/20), **H.ddram_ctrl -0.133 (11/20, row 44 +0.190 in 3)**, Q -0.047 (11), F +0.073 (9), L +0.138 (6), C +0.388 (2); B +1.063 (0), D +0.308 (0), E +0.788 (0), G +0.231 (0), K +0.654 (0), N +0.990 (0); A.GARY +4.367 (0). fit run 41518049646 | H moves 0.32 ns, at the edge of the noise band, and it is the family the change taps: ddram_ctrl's arbiter now drives a debug output and grant counters. Read as a real cost of the diag taps, not placement, until they come out. That is planned once gate 1 is understood. F, H's neighbour, moves 0.22 the same way. The median and hold improve elsewhere |
| 46 | FMV HPS counters | the HPS port's own counters for the gate 1 diagnosis: commands accepted, read beats, the last and the held command's address/direction/burstcount, the BUSY run, counted at ddram_ctrl's DDRAM pins (128 bits, two flops into clk_sys, a third hps_ext block). Seeds 1-20, build date 261030, to compare with row 45 | bdbf110 | **0/20 close (best 11, -0.042/+0.212)**, median -0.3375 (row 45 -0.2245), worst hold -0.318 (seeds 17 and 20; row 45 +0.088); all_setup -0.383 (20/20, worst -0.947); **M.ascal -0.255 (18/20)**, Q -0.011 (10), H +0.064 (8, row 45 -0.133 in 11), L +0.078 (7), F +0.191 (5), D +0.343 (4), G +0.282 (3), K +0.379 (2), **N.a2065_arb_to_ddram +0.611 (2, row 45 +0.990 in 0)**, C +0.475 (1), E +0.594 (1); A.GARY +4.928 (0). fit run 41533469818 | the new counters sit on DDRAM_RD/WE/BUSY/ADDR/DOUT_READY, which N and H reach, and N loses 0.38 ns and fails in 2 seeds for the first time: read as the taps' cost, as row 45 was for H. H itself recovers. The median moves 0.11 ns, inside the band, on ascal. The build's job was the counters, and they answered: the HPS returned 0 read beats to ram1 since configuration (fmv-plan.md, gate 1). All the diag taps come out once that is fixed |
| 47 | FMV 0xF402 | the FPGA's INT2, L64111 latch and CL450 INT in word 6 of the FMV diag window (three bits from fmv_bus into fmv.v's diag register, version word 0xF402). Seeds 1-20, build date 261030, to compare with row 46 | dcef28b | **0/20 close (best 10, -0.103/+0.242)**, median -0.3265 (row 46 -0.3375), worst hold -0.377 (seed 7, the only seed whose setup closes: +0.054); all_setup -0.369 (19/20); **Q.rdgate_to_cpu -0.245 (16/20, row 46 -0.011 in 10)**, M.ascal -0.201 (15), H +0.032 (8), L +0.229 (6), F +0.069 (4), N +0.649 (3), D +0.258 (2), G +0.240 (2), C +0.385 (1), K +0.506 (1); A.GARY +3.673 (0). fit run 41719823096 | three flops on fmv_bus's interrupt lines, which no named family reaches. The median does not move (+0.01). Q loses 0.23 ns and fails in 16 seeds; the change does not touch it, so that reads as placement, as Q's swings between rows 43 and 46 did. N and H, the families the earlier diag taps cost, hold. Built for the gate 1 diagnosis only |
| 48 | FMV INTENA/INTREQ | Paula's live INTENA/INTREQ and Akiko's IRQ (two flops from clk_114) on the FMV diag window, a 32-bit clk_sys register into hps_ext's read mux behind 0xA5F7. Seeds 1-20, build date 261030, to compare with row 47 | 654326a | **1/20 close (seed 11, +0.068/+0.177)**, median -0.3615 (row 47 -0.3265), worst hold -0.005 (row 47 -0.377); all_setup -0.434 (19/20); M.ascal -0.307 (17/20), **H.ddram_ctrl -0.096 (14/20, row 47 +0.032 in 8)**, Q -0.038 (12, row 47 -0.245 in 16), **F.ddram_cache -0.001 (10/20, row 47 +0.069 in 4)**, D +0.275 (3), L +0.171 (3), G +0.285 (2), N +0.643 (2); C +0.552 (0), E +1.047 (0), K +0.538 (0); A.GARY +5.232 (0), A.PAULA +1.898 (0). fit run 41727098624 | the taps sit on Paula's interrupt registers and Akiko's IRQ, and PAULA (+1.90) and the Akiko-side families keep their margin. H and F, the DDR3 families, lose 0.13 and 0.07 ns, which the change does not reach: placement, as Q gaining 0.21 ns the other way says. Median and hold inside the band. A diagnosis build; all the FMV diag taps come out once gate 1 is understood |
| 49 | FMV 68k PC | the TG68K's executing PC (ss_pc), a ring of four PCs about 1.15 ms apart, and its halt flag on the FMV diag window: a 32-bit sample register, a 4x32 ring and a 15-bit tick in clk_sys, 13 more words in hps_ext's read mux. Seeds 1-20, build date 261030, to compare with row 48 | ae9912f | **1/20 close (seed 8, +0.016/+0.243)**, median -0.502 (row 48 -0.3615), worst hold -0.394; all_setup -0.538 (20/20, worst -1.485); M.ascal -0.370 (18/20), **L.ss_ctrl_internal -0.036 (10/20, row 48 +0.171 in 3)**, H -0.147 (12), Q -0.054 (12), F -0.009 (10), C +0.333 (4), E +0.609 (2), N +1.010 (2); A.cpu_wrapper +1.262 (0), A.GARY +4.520 (0). fit run 41887344748 | the median falls 0.14 ns. L, ss_ctrl's own paths, loses 0.21 ns and fails in 10 seeds: ss_pc is ss_ctrl's input, and the new sample register adds a load on it, so this reads as the tap's cost rather than placement. cpu_wrapper, where ss_pc starts, keeps +1.26. A diagnosis build; the FMV diag taps (rows 44-49) come out together once gate 1 is understood |
| 50 | FMV deadlock fix | fmv_bus serves a 68k access only when it can and otherwise goes on to apply updates, so a held access no longer blocks the HOST_RDIDX update that releases it (the gate 1 v20 deadlock). A few gates in fmv_bus's S_IDLE decode. Seeds 1-20, build date 261030, to compare with row 49 | 6315b70 | **0/20 close (best 8, -0.119/+0.240)**, median -0.4325 (row 49 -0.502), worst hold -0.423 (seed 18); all_setup -0.449 (20/20, worst -0.995); M.ascal -0.306 (18/20), H -0.134 (13), L -0.172 (13), Q -0.147 (13), F -0.010 (10), E +0.492 (4), C +0.264 (3), G +0.370 (3), D +0.364 (2), N +1.071 (1); A.GARY +3.903 (0), A.cpu_wrapper +1.274 (0). fit run 41908756502 | the median improves 0.07 ns. The change is a handful of gates inside the FMV block, which no named family reaches (GARY +3.9, N +1.07 keep their margin). No seed closes against row 49's one, on ascal, L, H and Q, the families the diag taps of rows 44-49 load: placement on top of their cost. The fix is what this build carries; seed 8 (-0.119) is usable for the gate 1 rerun. Taking the diag taps out is the way back to closing seeds |
| 51 | FMV diag off | the FMV diag window (rows 44-49) behind `FMV_DIAG`, off by default: AmigaCD.sv feeds hps_ext constants for the four diag blocks, so Quartus prunes the taps behind them (the arbiters' and ddram_ctrl's debug counters, the HPS port counters, the Paula/Akiko/68k PC block, fmv.v's diag word). fit.yml input `fmv_diag` builds them back in. Seeds 1-20, build date 261030, to compare with row 50 and with row 43, the last FMV row without taps | 039417d | **0/20 close (best 13, -0.017/+0.169)**, median -0.2795 (row 50 -0.4325, row 43 -0.202), **worst hold +0.169 (no seed fails hold; row 50 -0.423, row 43 -0.371)**; all_setup -0.441 (20/20, worst -0.799); **M.ascal -0.274 (19/20)**, L +0.087 (9, worst -0.580), H +0.139 (7), F +0.197 (6), Q +0.074 (6), C +0.405 (3), G +0.412 (2), D +0.420 (1); B +1.018 (0), E +0.524 (0), K +0.621 (0), N +1.077 (0); A.GARY +4.256 (0), A.cpu_wrapper +1.548 (0). fit run 42018582321 | the taps' cost comes back where rows 45-49 put it: H, L, F and Q, the families they loaded, go from failing in 10-13 seeds to 6-9, and the median gains 0.15 ns. The hold failures that rows 42-50 carried are gone on every seed, so they were the diag taps' and the FMV crossings' combined load, not a fixed path needing an SDC exception. What holds the panel now is ascal (19/20), upstream and untouched, as before FMV. The median sits 0.08 ns behind row 43, inside the band. Seed 13 misses setup by 17 ps at the slow 100 C corner: used for the gate 1 repeat boots, with seeds 21-40 run for a closing one |
| 51b | FMV diag off, second panel | row 51's netlist on seeds 21-40, build date 261030, looking for a closing seed for the gate 1 repeat boots | b384ca4 (RTL as 039417d) | **0/20 close (best 35, -0.019/+0.251)**, median -0.212 (row 51 -0.2795), worst hold -0.046 (seed 25 only; the other 19 pass); all_setup -0.304 (20/20, worst -0.863); **M.ascal -0.227 (19/20)**, Q -0.093 (12, worst -0.863), H +0.044 (9), L +0.068 (7), F +0.211 (6), C +0.333 (2), D +0.398 (1), G +0.321 (1); B +1.023 (0), E +0.617 (0), K +0.499 (0), N +0.952 (0). fit run 42029189500 | same netlist, so every difference from row 51 is placement: the median moves 0.07 ns and the best seed 2 ps, both inside the band. Forty seeds, none closing, and the best two within 20 ps of zero on ascal: the wall is ascal, not the FMV block. Seed 13 of row 51 stays the build for the repeat boots; seed 35 is its equal and a spare |
| 52 | FMV picture | phase 3's core half (contract v5): fmv_video.v (window, border, VSYNC-latched display registers, a two-line M10K buffer in two clocks), a line fetch at top priority in fmv_ddr, seven display registers in fmv_bus, Denise's ZD output, and the cartridge/Denise pixel mux in minimig. FMV diag off. Seeds 1-20, build date 261030, to compare with row 51 | dddc7d5 | **0/20 close (best 19, -0.013/+0.183)**, median -0.2765 (row 51 -0.2795), **worst hold -0.363 (seeds 11, 16, 20; row 51 none)**; all_setup -0.332 (20/20, worst -0.756); M.ascal -0.130 (17/20), **H.ddram_ctrl -0.041 (12/20, row 51 +0.139 in 7)**, **F.ddram_cache -0.013 (11/20, row 51 +0.197 in 6)**, Q -0.012 (12), L +0.120 (7), G +0.329 (1), N +0.695 (1, worst -0.256), P +1.574 (1); B +1.083 (0), C +0.364 (0), D +0.314 (0), E +0.454 (0), K +0.579 (0); A.GARY +3.769 (0), A.cpu_wrapper +1.450 (0), A.PAULA +1.416 (0). fit run 42047243339 | the median does not move (+0.003). H and F, the DDR3 families, lose 0.18 and 0.21 ns and fail in 5 more seeds each. That is inside the band, but fmv_ddr is on their side of the arbiter and now serves a 32-beat line fetch ahead of everything else, so it is read as a cost of the change until a panel says otherwise. ascal improves 0.14 the other way (placement). The hold failures are back on 3 seeds after none in row 51: the change adds clk_sys/clk_114 crossings (the fetch request fields, and the line buffer written in clk_114 and read in clk_sys) with no SDC exception. **Attributed from the path reports** (2026-11-05): two causes, neither one of the new crossings. (1) Seeds 11 (-0.316, -0.291) and 20 (-0.363): A2065 mailbox csr1_out/csr3_out (clk_114) -> a2065_regfile csr_shadow (clk_sys), the sample AmigaCD.sdc deliberately leaves timed (a false path would let a CSR0 read mix old and new bits) and the pick job rejects; not FMV. (2) Seeds 16 (-0.145, lb_wdata[30]; -0.064, -0.058) and 11 (-0.117, up_data[40]): the f2sdram block's read-data output straight into fmv_ddr's capture registers, in clk_114. DDRAM_DOUT reached about 220 of them through two arbiters that are wires on the read side, 64 more with phase 3's line buffer. Fixed in the RTL, not the SDC: fmv_ddr now registers the read data and its valid once at the boundary (65 registers), and everything in it reads those. Seed 19 (-0.013, hold +0.183) is used for phase 3's first picture run |
| 53 | FMV read-data register | fmv_ddr registers the HPS read data and its valid once at its boundary (65 registers), and every state reads those, instead of about 220 capture registers on DDRAM_DOUT (row 52's f2sdram hold failures). Seeds 1-20, build date 261030, to compare with row 52 | e14af8b (run at 4fd09c1) | **2/20 close (best 5, +0.195/+0.250)**, median -0.2925 (row 52 -0.2765), **worst hold +0.153 (no seed fails hold; row 52 -0.363 on 3)**; all_setup -0.492 (19/20, worst -1.030); M.ascal -0.357 (17/20), Q -0.013 (12), L +0.092 (8), **H.ddram_ctrl +0.110 (5/20, row 52 -0.041 in 12)**, **F.ddram_cache +0.127 (4/20, row 52 -0.013 in 11)**, E +0.835 (2), B +0.800 (1), C +0.510 (1); D +0.385 (0), G +0.452 (0), K +0.673 (0), N +1.170 (0), P +1.724 (0); A.GARY +3.906 (0), A.cpu_wrapper +1.331 (0). fit run 42068080918 | the f2sdram -> fmv_ddr hold failures are gone, and so, on this placement, are the A2065 csr_shadow ones (seeds 11 and 20 of row 52), which the change does not touch: that part is placement. H and F, the DDR3 families, recover 0.15 and 0.14 ns and fail in about half as many seeds, which fits the HPS output having a third of the loads it had. The median moves 0.016, inside the band; ascal is still the wall. Two seeds close, the first FMV panel to close one since row 49. **Seed 5 (+0.195/+0.250) is the build from here on**, the first closed-timing build with the picture |
| 54 | FMV ROM cache | fmv_bus serves the cartridge ROM from a 4 KB direct-mapped line cache (128 x 32 bytes in M10K, 6-bit tags, a valid bit per line), filled by a 4-beat burst from fmv_ddr; the perf word becomes 0xF404 (a 1/4 s window, ROM and RAM time apart). FMV diag off. Seeds 1-20, build date 261030, to compare with row 53 | 7869966 | **2/20 close (best 4, +0.029/+0.183)**, median -0.374 (row 53 -0.2925), worst hold -0.327 (row 53 none fails); all_setup -0.387 (20/20, worst -1.297); M.ascal -0.161 (18/20), Q -0.073 (13, worst -1.297), **H.ddram_ctrl -0.009 (10/20, row 53 +0.110 in 5)**, **F.ddram_cache +0.044 (9/20, row 53 +0.127 in 4)**, L +0.013 (9), D +0.373 (2), G +0.310 (2), C +0.281 (1), K +0.513 (1), N +1.363 (1); B +0.947 (0), E +0.429 (0), P +1.638 (0); A.GARY +4.967 (0), A.cpu_wrapper +1.382 (0). fit run 42269491587; diag build (fmv_diag, seeds 5, 13, 19) fit run 42269496817, best seed 5 -0.169/+0.124, for measurement only | the median loses 0.08 ns, inside the band. H and F, the DDR3 families, lose 0.12 and 0.08 ns and fail in about twice as many seeds as row 53. The change sits on their side, the fill a new burst requester in fmv_ddr, so that is read as its cost, as with row 52, until a panel says otherwise. The hold failure is not attributed yet; the pick (seed 4) passes hold. Seed 4 is the build for the rate run. **Which corner:** "close" here, as in every row, is the flow's own STA, which is one corner (AmigaCD.qsf has TIMEQUEST_MULTICORNER_ANALYSIS OFF); the family columns are the worst over every corner. Seed 4 is +0.029 at the flow's corner and -0.040 over all of them (F and H, the same path). Found from the v29 report (2026-11-06); ci-sta-families.tcl names the corner from the next fit on. On-chip memory for the whole 256 KB ROM was ruled out: it is about 37 % of the 5CSEBA6's M10K (commit 7869966 says a fifth; that figure is wrong) |
| 55 | FMV ROM in the 68020 cache | cpu_wrapper's 68020 instruction cache (Minimig-AGA 09226f7) also takes fetches from the FMV board's ROM, on either 68020: fmv_rom_a (the configured base, offset below 0x40000) into ifch, out of nf_v, and its fills kept off the long chip read. FMV diag off. Seeds 1-20, build date 261030, to compare with row 54 | f22e156 | **1/20 close (seed 10, +0.014/+0.217)**, median -0.3785 (row 54 -0.374), worst hold -0.276 (row 54 -0.327); all_setup -0.406 (20/20, worst -1.170); **M.ascal -0.208 (20/20)**, Q -0.049 (10, worst -0.769), L +0.058 (7), **F.ddram_cache +0.177 (6/20, row 54 +0.044 in 9)**, **H.ddram_ctrl +0.138 (6/20, row 54 -0.009 in 10)**, K +0.573 (2), A_sys_to_sd_addr +0.959 (1), A.cpu_wrapper +1.638 (1, worst -0.047), D +0.350 (1), G +0.477 (1); B +0.948 (0), C +0.558 (0), E +0.882 (0), N +1.343 (0), P +1.593 (0); A.GARY +4.175 (0). fit run 42305392528 | the median does not move (0.005), and the change is a few gates on the CPU's fetch path, which the CPU families (A.cpu_wrapper, D, G, Q) show at most in one seed each. F and H gain back about 0.13 ns on row 54 with no change of theirs: placement, so row 54's loss on them was placement too, not the fill. The first panel with the corner column (c0be8d7): seed 10's worst over all corners is ascal, -0.264, at Slow 1100mV -40C, where F and H are also worst (+0.022); Q's worst is at 100C. Seed 10 is the build for the rate run (v32) |
| 56 | FMV fill address before AS | e3819f9: an FMV ROM fetch shows its fill's aligned first address from before AS falls, a mux in chip_addr on ifch & fmv_rom_a (a decode of the CPU's address). FMV diag off. Seeds 1-20, build date 261030, to compare with row 55 | e3819f9 | **0/20 close (best 10, -0.127/+0.236)**, median -0.4045 (row 55 -0.3785), worst hold -0.367 (seeds 9 and 18); all_setup -0.426 (20/20, worst -0.696); M.ascal -0.395 (20/20), **Q.rdgate_to_cpu -0.286 (15/20, row 55 -0.049 in 10)**, H +0.025 (9), F +0.145 (6), L +0.173 (3), C +0.367 (2), E +0.499 (2), G +0.333 (2), N +1.079 (2), D +0.396 (1); B +0.847 (0), K +0.707 (0), P +1.544 (0). fit run 42354414218; diag fit 42354416360, none close (best 10, -0.251/-0.236) | Q, the CPU's read data and its enable, loses 0.24 ns and fails in 5 more seeds: chip_addr now carries a combinational decode of the CPU's address (the board's base compare and the fetch state), on the path the CPU's cycle waits on. Read as the change's cost, not placement. Replaced before any hardware run by a fill that reads the asked-for half first (the next row), which needs no decode in chip_addr |
| 57 | FMV fill, asked-for word first | 717cb12: a fill started by a fetch of a long word's low half reads that half first (if_x, one register latched with if_go), so chip_addr carries no decode of the CPU's address (row 56's cost). FMV diag off. Seeds 1-20, build date 261030, to compare with rows 55 and 56 | 717cb12 | **2/20 close (best 17, +0.060/+0.122)**, median -0.236 (row 55 -0.3785, row 56 -0.4045), worst hold -0.418; all_setup -0.304 (19/20, worst -0.609); M.ascal -0.272 (19/20), **Q.rdgate_to_cpu -0.049 (11/20, row 56 -0.286 in 15, row 55 -0.049 in 10)**, H +0.206 (7), L +0.112 (6), F +0.285 (5), A_sys_to_sd_addr +0.885 (1, worst -0.322, in A.cpu_wrapper), D +0.317 (1), E +0.575 (1); B +0.798 (0), C +0.435 (0), G +0.283 (0), K +0.748 (0), N +0.938 (0), P +1.706 (0); A.GARY +3.612 (0). fit run 42360667317; diag fit 42360669155, none close (best 13, -0.212/+0.243) | Q comes back to row 55's figure exactly, so row 56's 0.24 ns was the decode, and one register costs nothing a panel can see. The median is the best of any FMV row, by 0.14 ns on row 55: inside the band for a change this small, so read as placement. Seed 17 is the build for v33 |
| 58 | Sector period from the real clock | e5447ec: CD_TICK_1X 382500 becomes 378335 on PAL and 381818 on NTSC, picked by a new cd_ntsc input into the registered cd_period; FMV diag off. Seeds 1-3, 8, 11, 12, 14, 16, 17, 21-24, build date 261030, three panels of four to spare the runners | e5447ec | **0/12 close (best setup 14, -0.138/-0.089; best with hold positive 24, -0.201/+0.231)**, median -0.332 (row 57 -0.236 on a different seed set). Worst paths are ascal, osd_mux, vs, ram_cs and cpu_cache, none in Akiko. fit runs 42376007798, 42379837615, 42384069893 | Lottery so far, not shown to be a cost: at row 57's 2/20, twelve misses happen about one time in four. Seeds 17 and 24 run the FMV intro at full rate on hardware regardless |
| 59 | -- (release candidate) | cd32-native-mvp as merged for v20261206 (row 58 plus #69-#80 and #74: FMV, the TG68K/MMU030 sync, Akiko, RTG Z3 autoconfig, Toccata), seeds 1-40, build date 261206, three release runs (8 + 12 + 20 seeds) | 3b31192 | **0/40 close**; median -0.4995 (seeds 1-20) and -0.494 (seeds 21-40). Seeds 21-40: worst hold -0.453; M.ascal -0.235 (18/20), Q.rdgate_to_cpu -0.265 (16/20, worst -1.358), H.ddram_ctrl -0.209 (16), F.ddram_cache -0.203 (15), E +0.027 (9), L +0.079 (8), C +0.192 (4), K +0.390 (3), G +0.413 (1); D +0.333 (0), N +1.324 (0). Worst path per seed over all 40: Q (ram_cs and cpu_rdgate's cs_q/ready_q into the TG68K's FlagsSR, MMU_SR, pmmu_hold, brief) on 17, ss_ctrl 6, ascal 5, cpu_cache dtram 4, sys/ 3, ddram_ctrl 2. 38,340 ALMs (91 %). release runs 47669318473, 47675063570, 47681774959 | not released: the bisect of rows 60-64 follows |
| 60 | -- (bisect) | the FMV merge (#69), the tree just after row 58's, seeds 1-20, build date 261206, to bisect row 59 | 0be496e | **1/20 close (seed 11, +0.086/+0.250)**, median -0.254, worst hold -0.613; all_setup -0.431 (20/20); M.ascal -0.168 (18/20), Q -0.183 (15), L +0.030 (10), H +0.127 (8), F +0.194 (5), K +0.623 (1), N +1.227 (1); C +0.430 (0), D +0.441 (0), E +0.673 (0), G +0.303 (0). 37,538 ALMs (90 %). fit run 47701295364 | the bisect's base |
| 61 | -- (bisect) | + #70, the serial RX idle fix (ss_regshadow and AmigaCD.sv, about 25 lines of RTL), seeds 1-20, build date 261206 | aed204e | **0/20 close (best 4, -0.029/+0.158)**, median -0.389, worst hold -0.463; M.ascal -0.375 (19/20), Q -0.165 (14), L -0.059 (12), H +0.050 (8), F +0.068 (7), C +0.388 (2), D +0.438 (1), N +1.212 (1); E +0.495 (0), G +0.353 (0), K +0.681 (0). fit run 47718928457 | the median falls 0.135 ns, and most of it is ascal (-0.168 -> -0.375), which a save-state shadow fix does not reach; L, which it might, moves 0.09. The noise floor of a median over 20 seeds, measured. Steps of this size between rows say nothing on their own |
| 62 | -- (bisect) | + #71, cpu_wrapper without the Zorro boards on CD32, seeds 1-20, build date 261206 | 42b0118 | **0/20 close (best 1, -0.047/+0.213)**, median -0.310, worst hold -0.010; M.ascal -0.287 (20/20), H -0.145 (14), F -0.112 (12), Q -0.114 (12), L +0.056 (9), E +0.418 (5), C +0.275 (1), N +0.745 (1); D +0.405 (0), G +0.365 (0), K +0.563 (0). fit run 47718973282 | inside row 61's band |
| 63 | -- (bisect) | + #72 (docs) and #73, the upstream TG68K/MMU030 sync (rf_hint, the MMU's early translation inputs), userio and hps_io, seeds 1-20, build date 261206 | 5107394 | **0/20 close (best 11, -0.025/+0.238)**, median -0.409, worst hold -0.332; M.ascal -0.189 (20/20), L -0.151 (15), H -0.074 (14), F -0.074 (12), Q -0.091 (12), C +0.224 (8), E +0.247 (4), K +0.498 (2), D +0.299 (1); G +0.370 (0), N +1.417 (0). fit run 47701315148 | inside the band. Q, the family the MMU sync's new endpoints sit in, does not get worse (-0.183 at row 60) |
| 64 | -- (bisect) | + #75-#80: Akiko, cpu_wrapper px_akiko, fast-behind-chip, rtg.v and cia_timerd, Toccata/blitter/A2065. Everything in row 59 but #74 (RTG Z3 autoconfig). Seeds 1-20, build date 261206 | e50d4f9 | **0/20 close (best 10, -0.032/+0.218)**, median -0.3735, worst hold -0.426; M.ascal -0.270 (19/20), Q -0.253 (18), L -0.066 (13), F -0.083 (10), H -0.083 (10), D +0.255 (3), E +0.657 (2), G +0.315 (4), K +0.428 (2), C +0.289 (1); N +1.066 (0). fit run 47701335743 | **no single merge is the cost.** From row 60 to row 59 the median goes -0.25 -> -0.50 in steps each inside row 61's 0.14 ns band, and the families that lose are the old walls (M, Q, F/H, L), not ones the merges touch. What changed is room: 37,538 -> 38,340 ALMs. #74 adds about 0.1 ns, also inside the band |
| 65 | -- (build date) | row 59's tree at build date 261207 ("The build date is a seed"), seeds 1-20, looking for a closing seed without publishing | 3b31192 | **0/20 close (best 17, -0.046/+0.249)**, median -0.5815, worst hold +0.016 (no seed fails hold); M.ascal -0.271 (20/20), Q -0.359 (17), H -0.337 (15), F -0.232 (14), L -0.077 (13), C +0.058 (7), E +0.366 (6), D +0.251 (4), G +0.286 (4), K +0.327 (3), N +0.859 (1). fit run 47729851907 | another date did not help: 60 fits of this tree, none closing. Seed 17 is the nearest miss |
| 66 | -- (pre-release) | v20261206 published as a **pre-release** from row 65's seed 17 through release.yml's new `timing_miss_ok` (#81; pre-release only, the notes open with a warning). Build date 261207, so the fit reproduces row 65's | 36d6c40 (RTL as 3b31192) | seed 17: setup -0.046, hold +0.249, as in row 65. release run 47853327291 | a hardware test of whether a 46 ps miss at the slow 100 C corner matters. Not a closing build. What fails, if anything, says which wall to work on first: ascal (scaled picture), Q (CPU reads), F/H (DDR3 cache), L (save states) |
| 67 | F, H (DDR3), G | two exact retimings and one exception. (1) ram2's cache registers every candidate read word and the way select, and muxes behind the registers: tag RAM -> compare -> 32-bit mux -> cpu_dat_r was the worst DDR3 path (13 of 24 seeds, -1.004 on seed 8). (2) ddram_ctrl registers the stream buffer drop (drop_r) and applies it at the start of the next clock: wq_a / sb_a / sc_a -> sc_kill (7 seeds, -0.518). (3) the read registers into the fx68k's Irc / dbin are two clk_114 paths, since it keeps the word a CPU clock after DTACK; needed because (1) puts a mux there. Proven by rtl/sim/ddrequiv, cachereq and fxdata. Build date 261219, to compare with 0712259 on the same seeds | 5fba813 (#89) | seeds 1-8, run 51033687882: **0/8 close**, all_setup median -0.397 -> -0.393. H median -0.280 -> +0.438 (6 -> 1 seeds failing), F -0.045 -> +0.445 (5 -> 1), D +0.118 -> +0.810. Q (read gate into the TG68K) +0.002 -> -0.359 (4 -> 6; against all 24 baseline seeds p = 0.02), M -0.121 -> -0.326 (7 -> 8, within noise). Hold fails on 3 of 8 (FMV and A2065 clk_114 -> clk_sys crossings) against 1 of 24 before | the DDR3 paths are fixed; Q and M now set the result. Q starts at cpu_rdgate's ready_q / cs_q and goes through one LUT, g, with a fan-out of 38, into cpu_din and the TG68K: not through the new mux. The new weakest DDR3 launch is rd_sel -> proxy68k rdata, single-cycle, worst -0.222 |
| 68 | cpu_rdgate no longer ANDs the read data with ready: the TG68K ignores its data bus on every clock it takes no word (rtl/sim/tg68kdata, two kernels in lockstep), so the gate LUT with a fan-out of 38 leaves its datapath. Ready is unchanged, and so is the CPU's speed. Compare with row 67 on the same seeds | a90bd07 (#89) | seeds 1-8, run 51050380192, against row 67: Q median -0.359 -> +0.338 (6 -> 0 seeds failing, worst +0.193), G +0.102 -> +0.391 (2 -> 0), D 0, F 1 -> 0, H 1 (-0.001). **0/8 close**, all_setup median -0.393 -> -0.496, M -0.326 -> -0.384 (8 of 8 fail). Hold fails on 1 of 8 (seed 4, -0.343) against 3 | the RAM read paths into the CPU are clean on every seed. ascal fails on every seed and is the only failing setup family on seeds 2, 6 and 7. The others add scattered paths: HDMI output registers (1, 5), ss_ctrl (3, 5, 8), the TG68K's register read index into cpu_wrapper and rd_sel (4, -0.938) |
| 69 | M, L, HDMI pins | exact retimings in sys/ascal.vhd (rtl/sim/ascal/ascal_local.patch; reapply it after a sys/ sync): the polyphase sum is registered and saturated behind the register, max(R,G,B) takes two steps into what was a plain copy register, the sweep's end of line and frame are registers decided a step ahead, o_pev(0) is two halves. One more register for picture and syncs alike ahead of the HDMI output registers in sys_top.v (bare 7 ns routing on seeds 1 and 5 of row 68). ss_ctrl: the scan watchdog's limits and the header length check are registers instead of comparators in front of load_busy, clock-exact (rtl/sim/ssown). Compare with row 68 on the same seeds | 8d56652 (#89) | seeds 1-8, run 51070921583, against row 68: **2/8 close, seeds 4 (+0.026 over all corners, hold +0.236) and 5 (+0.115, hold +0.211)**; seed 6 meets setup (+0.085) and misses hold by 0.005. all_setup median -0.496 -> -0.227 (8 -> 5 seeds failing), M -0.384 -> -0.003 (8 -> 4, worst -1.000 -> -0.284), L +0.046 -> +0.086 (3 -> 2). Hold fails on 3 of 8 (2, 3, 6) against 1 | none of the paths moved here fails again. Left: ascal o_hacc_next, o_vacpt -> o_vpixq_pre; ss_ctrl rd_data and the CRC -> load_busy / fail_idx (2, 7); F and H on seed 8 only, the cache tag RAM -> fill and write state (-0.327), C on seeds 2 and 8. Hold: the A2065 mailbox csr*_out -> csr_shadow (seeds 2 and 3 here, 4 in row 68, about -0.4) and cpu_wrapper r32_lo -> chipdout_i (6) |
| 70 | hold (A2065), L, M | (1) the A2065 mailbox's csr*_out -> csr_shadow crossing, the recurring hold failure, is a false path with a two-sample agreement filter in the regfile (rtl/A2065/sim/tb_csr_cdc.v); two clk_sys later, otherwise the same. (2) ss_ctrl's load gates (magic, version, core_words, CRC, Kickstart) read flags registered with the data, clock-exact (rtl/sim/ssown/tb_ss_load_gates.sv). (3) ascal keeps o_hacc_next - 2*o_hsize as a register instead of subtracting in front of the adder, and o_vacpt against o_ivsize as two flags, clock-exact (rtl/sim/ascal). Compare with row 69 on the same seeds | 963a31c (#89) | seeds 1-8, run 51101078375, against row 69: **1/8 closes over all corners, seed 1 (+0.169, hold +0.219), the best margin so far**; seed 7 misses one corner by 0.036, seed 6 meets setup (+0.207) and fails hold. all_setup median -0.227 -> -0.231 (5 -> 6 seeds failing), M -0.003 -> +0.110 (4 -> 3, worst -0.284 -> -0.182), L +0.086 -> +0.007 (2 -> 4, worst -0.644), H +0.349 -> +0.122 (1 -> 3). Hold fails on 1 of 8 against 3. Seed 1 passed the hardware test | the A2065 crossing no longer fails hold on any seed. The load gates did not help family L: load_busy now fails from pay_idx, hdr_len_bad and fast_ena_q on 5 seeds, so its own next-state logic is the wall. Also left: ascal o_div -> o_hfrac (3, 8), ram2 stg_v / state -> ram_addr (4), ram_din -> cmd_pipe (8), f2sdram -> a2065_int2 setup (4). Hold: fmv mline -> c_wd (6, -0.246) |
| 71 | L, H, M, A2065, FMV | (1) ss_ctrl: load_busy, the endpoint of nearly every L failure of row 70, falls one clock later through a local register (load_fall), and the CRC walk's end is a flag counted with pay_idx. (2) ddram_ctrl: ram_addr is muxed without the exact selects, since it is only read while a command is up; wr_first meets it in the last mux. (3) ascal: the divider's last two steps are a clock apart (o_hfrac(1) only fed o_hfrac(2)), and o_newres > 0 is a flag. (4) the A2065 mailbox registers its DDR3 read data, one clock later. (5) FMV mline / mrdata -> the card's bus side is a false path, held by the mack_t handshake. Benches: ssown (load_busy compared one clock late), ddrequiv (address compared while a command is up), ascal (new resolution-switch mode). Compare with row 70 on the same seeds | e5d78f0 (#89) | seeds 1-8, run 51124103142, against row 70: **0/8 close**, best seed 3 (-0.069), then 7 (-0.138) and 6 (-0.179). L +0.007 -> +0.585 (4 -> 0 seeds failing, worst +0.455). Hold passes on 8 of 8 (7 before). all_setup median -0.231 -> -0.285 (6 -> 8 failing), M +0.110 -> -0.026 (3 -> 4), H 3 -> 2, E 1 -> 2 | load_busy, ram_addr, o_div -> o_hfrac and mline -> c_wd are gone from the failing paths; no single path took their place. Per seed: ascal palette RAM -> o_hpix0/2 (1, 2), A2065 avl_write -> dsnd_arb -> fmv_arb -> FMV avl_writedata (2), ram2 cache write data RAM (3), TG68K RDindex_A / rf_hint -> PMMU -> if_a / w32_adr (4, 5, 8), drive_sounds trig (6), ram_cs -> ram1 writeAddr (7), port_own -> ram1 cache (8, and 5 in row 70). Mostly 2-3 ns wires, so placement. Row 70's seed 1 stays the best build |
| 72 | all groups still failing in rows 70 and 71 | Every group that failed on any of the 16 fits of rows 70 and 71 and is not one bare wire or a cache tag path. (1) cpu_wrapper: if_a, if_l, if_x, if_s, w32_adr and w32_hi follow the CPU while idle, so the request decision is not their clock enable. (2) sdram_ctrl: the write buffer loads while empty, without ramsel. (3) A2065/FMV arbiters: owner and beats_left load while idle. (4) fmv_ddr: WPTR is put up a clock after the event is taken, so waitrequest reaches no payload enable. (5) proxy68k: read data lands in a plain register, no latency added. (6) drive_sounds: the disk-change compare is registered. (7) ss_ctrl: port_own has a second register for ram1's muxes. (8) ascal: each pair of divider steps picks one of three parallel adders, o_vcpt_pre2 = o_vmin is a flag, the palette RAM passes one AND-OR, and use_adaptive (a user setting that only selects data) is a false path. Left alone: ram_din and rd_q (one wire each), tag RAM and sb_a (0.04 to 0.10 short) | e600e63 (#89) | seeds 1-8, run 51150070497, against row 71: **2/8 close over all corners, seed 4 (+0.152) and seed 2 (+0.105)**. Seeds 6 (-0.055) and 5 (-0.108) miss only in ascal, and not in the default report. all_setup median -0.285 -> -0.126 (8 -> 6 failing), worst -0.725 -> -1.089. E 2 -> 0 seeds failing, F 2 -> 1, G 1 -> 0, H 2 -> 1, K 1 -> 0, M 4 -> 4 (median -0.026 -> +0.084), B and Q 0 -> 1. Hold passes on 8 of 8 | None of the retimed endpoints is among the failing paths listed for any seed. What is left: TG68K regfile / RDindex_B -> ram2 write queue data (3, the -1.089), cpu_ph1 -> fx68k oReset (1), ram1 writeDat -> datawr (1), ascal o_acpt4 -> o_hpixs (7), f2sdram -> sb_d and avl_read / ddr_rd -> fmv_arb busy (8), RDindex_A -> c_long (3, -0.058). Row 70's seed 1 (+0.169) still has the best margin, by 0.017. **Closing was not enough: on the board seed 4 crashes 10 to 15 s after a 68030 start (address error in trackdisk.device, then a reboot into a black screen; 13 of 50 in the last run) and seed 2 drew damaged pictures (2 of 6).** Seeds 5, 6 and 7 did not in 18. In two memory dumps the code at the crash address was intact in DDR3, yet the CPU had executed something else. Cause unknown |
| 73 | none (correctness) | cpu_cache_new samples the CACR clear bit once (cc_clr_s), and AmigaCD.sdc times that register at one clk_114. ss_quiesce: quiesced follows freeze. Looked like the cause of row 72's hangs and is not: a lost clear leaves nothing stale on the 68030 (cacr_m) | 2e4701c (#89) | seeds 1-8, run 51274381634: **3/8 close over all corners, seeds 6 (+0.147), 3 (+0.075) and 7 (+0.053)**. Seeds 8 (-0.030) and 4 (-0.036) just miss, then 5 (-0.121), 1 (-0.218), 2 (-0.404). Hold passes on 8 of 8 | **Seed 6 passed the hardware test.** 50 starts with a 68030 without a crash, alternating with row 72's seed 4, which crashed in 13 of 50. That clears this build, not the design: row 72's cause is unknown, so every new build needs the same boot test, watched for 20 s. Seeds 3 and 7 booted 21 times each, in a run where row 72's seed 4 did not fail either |
| 74 | none (upstream sync) | cd32-native-mvp merged into the branch: upstream's RTG blitter and floppy flux fixes. No retiming | cf96fef (#89) | seeds 1-8, run 52756456909, build date 261219: **3/8 close over all corners, seeds 8 (+0.236), 5 (+0.049) and 2 (+0.033)**. Then 4 (-0.178), 6 (-0.202), 3 (-0.216), 1 (-0.235), 7 (-0.687). Setup median -0.190. Seeds failing: M 3, C 2, H 2, E 1, L 1 (the -0.687), Q 1. Hold passes on 8 of 8, worst +0.144 | **Seed 8 passed the hardware test and is the live core since 2026-12-30.** 50 starts with a 68030 without a crash, alternating with row 72's seed 4, which crashed in 9 of 50. SysInfo speeds, five CD32 games, a cold save-state restore and ADF, IPF and SCP floppy images also pass. As with row 73, this clears one build, not the design |

### The build date is a seed

sys/build_id.tcl writes today's date into build_id.v before every compile and
AmigaCD.sv puts it in the OSD config string, so the netlist differs from one
day to the next and the fitter places everything differently. Rows 26 and 27
are row 23's sources fitted on 2026-10-22 (build date 261022); row 23 was
fitted on 2026-10-20 (261020):

| | row 23 (261020) | rows 26/27 (261022) |
|---|---:|---:|
| median | -0.496 | -0.737 |
| best | 27, -0.039 | 34, -0.320 |
| seed 27 | -0.039 | -1.429 |
| D / G median | -0.344 / -0.405 | -0.707 / -0.614 |

Proven, not inferred: four seeds of today's sources refitted with the date
pinned to 261020 (run 39769895205, 18ad6597) reproduce row 23's run
39417638838 to the picosecond -- seed 22 -0.185 / +0.240, 27 -0.039 / +0.205,
30 -1.128 / +0.173, 42 -1.331 / +0.125 (setup / hold). The fit is
deterministic; the date is the whole difference.

So a panel run on a different day from the one it is compared with carries a
date term of up to ~0.25 ns on the median, as large as most rows here. Rows
compared across days (any row whose panel and its baseline's ran on different
dates) are weaker evidence than the table makes them look. From now on a
comparison pins the date: fit.yml's `build_date` input (scripts/ci-fit.sh),
recorded in each seed's fit.json. It also means a release bitstream's timing
depends on the day it is built.

### SEED 20, after the 2026-10-24 sync

AmigaCD.qsf's seed moves from 22 to 20, the best of row 35's two closes:
setup +0.035, hold +0.241 at the slow 100 C gate, on a94ed0c4's RTL built
with BUILD_DATE 261024 (run 40145486459, artifact fit-seed-20, id
12582040563, zip sha256
45fdb4859ea1138cd6903727a8bad02d21429466099616853fb47c97f6fc701d). As with
SEED 22 below, the close holds for that build date only: a push build fits
SEED 20 with its own date and is not expected to close; rebuild with
fit.yml's build_date set to 261024. The margin is thin (+0.035) and the
wall under it, Q.rdgate_to_cpu, fails on 17 of 20 seeds.

### SEED 22, and the release candidate of 2026-10-22

AmigaCD.qsf's seed moves from 47 to 22, the best of row 31's four closes:
setup +0.103, hold +0.250 at the slow 100 C gate, on 09a2f928 built with
BUILD_DATE 261022 (run 39828635926). The fit is deterministic, so that
seed's artifact IS the release candidate a pinned rebuild would produce:
sha256 86873d43edbeffa7ea2e18c459dfbf49fa2ab582927cb5fda06a51163f116bf0.

Two things follow from "The build date is a seed" above:

- A push build fits SEED 22 with the date it runs on, which is a different
  netlist; it is not expected to close, and saying it did not is not news.
  Rebuild a closing bitstream with fit.yml's build_date input set to 261022.
- A release on another day either ships this bitstream (its OSD says
  261022) or runs a fresh seed panel pinned to that day's date.

Not yet measured: what the read gate costs real software (about half of
TG68K RAM reads and writes take a clk_sys more, by rtl/sim/rdgate's count),
and the candidate on hardware at all.

Ideas recorded and not done, with the reason:
- [Done as row 21, 2026-10-19, with no added latency: the set/clear select
  loads on the array read's edge rather than behind it.] Registering
  ss_regshadow's rd_data (its set/clear mux) on clk_sys: the RTL
  alternative to row 18's multicycle. ss_ctrl's 6-cycle wait would cover the
  extra stage, and the replay walk would not see it (it reads mem_q, not
  rd_data; d6f02c61's message wrongly says otherwise). Not done because the
  multicycle states the same fact without adding a register; try it if row 18
  is reverted for anything other than "no change".
- Checking a MAX_FANOUT assignment took effect: the map report's "Registers
  Duplicated to Honor Maximum Fanout Requirements" table lists the copies. On
  the 0a8fe3b7 netlist it lists only sdram_ctrl's write_req (3 copies): row 1's
  freeze and peek_scan and row 4's st0_cpu and sdr_read_req created none, so
  they are no longer doing anything (freeze's loads moved to port_own in
  e20bf7c4). Harmless, but not to be counted on. [Removed from AmigaCD.qsf
  2026-10-20 after the same table on run 39341492928 (row 21's netlist) still
  listed only write_req.]
- Registering CIA-B's pins plainly. That makes drive select one 7 MHz cycle
  late, which is not cycle-exact; row 2 did it with a lookahead instead.
- A timing exception on the CIA timer outputs. They are real single-cycle
  paths.
- Moving sdram_ctrl's chip slot later in its 16-state schedule. That is an
  upstream redesign.
- Restructuring the restore request (`load_req_rise`) into ss_ctrl's FSM.
  Rows 14 and 16 took every restore compare off load_reject's fan-out and
  bought 0.08 and 0.10 ns: L is not held down by the compares, so this one
  is not expected to help either. Before a third L attempt, read the paths
  left on a netlist that carries row 16's flags (0a8fe3b7): what remains
  after the compares -- load_reject's own fan-out (a dozen registers, the
  state register among them) or the placement of ss_ctrl against the DDR3
  read port -- is the thing to change, not another compare.

## What was found

Parsing the 58 failing seeds of the 59-seed sweep: one family -- clk_sys
chipset registers into `sdram_ctrl`'s `sd_addr` I/O registers, inside half a
7 MHz cycle -- was negative in 54 seeds and the worst path in 47. Its longest
form ran CIA-B timer -> port B -> Paula floppy DMA request -> Agnus -> blitter
pointer -> Gary -> `row_new` -> `sd_addr`, 16 logic levels, the last hop a
fixed ~5 ns route: the SDRAM address pins sit on three edges of the die
(X8/X32/X56/X62/X84 on the bottom, X89 on the right, X40 at the top), so no
placement is near all of them.

The two-cycle budget on that path is real: the chipset's registers update on
the same 28 MHz edge where `c1` rises, which the SDC already shows is exactly
two clk_114 cycles before the SDRAM samples the row.

## What was changed, and the panels

Every RTL change is cycle-exact, proven by an equivalence bench against a
frozen copy of the previous module and falsified by mutation.

| panel | change | median setup | close |
|---|---|---|---|
| 1 | baseline (885b8d51) | -0.854 | 1/20 (seed 39) |
| 2 | drive_sounds DDR3 data register; `MAX_FANOUT` on freeze / peek_scan | -0.990 | 0/20 |
| 3 | CIA-B port B lookahead register; false paths on reset-only config | -0.540 | 0/20 |
| 4 | (experiment) `MISTER_DISABLE_ADAPTIVE` -- reverted | -0.526 | 0/20 |
| 5 | `MAX_FANOUT` on sdram_ctrl's CPU activate select | -0.418 | 2/20 |
| 6 | save-state port claim as a lookahead register (`port_own`) | -0.280 | 2/20 (10, 14) |

- **drive_sounds** (`rtl/sim/dsnd`): the HPS read data is registered before
  the 4:1 sample select. One clock more per DDR3 read; the bench proves the
  module identical to the previous one behind a port one clock slower.
- **CIA-B port B** (`rtl/sim/ciab`): the pins (drive select, motor) come off
  a register loaded with their next value, computed from the next-state logic
  of DDRB, PRB, both timers and amiga_clk's eclk. Identical on every clock.
  This took the chipset family from -0.99 to +0.08 median.
- **USERIO config** (`AmigaCD.sdc`): `chipset_config` and `memory_config`
  (not bit 6) are latched only while reset is held, like `cpu_config`.
- **ss_ctrl port_own** (`rtl/sim/ssown`): `freeze | peek_scan` as a register
  loaded from both registers' next values. B.ss_ctrl went from -0.42 to +0.32.
- **Not kept:** dropping ascal's adaptive filter moved only ascal's own family
  and freed ~160 ALMs.
- **Not done:** registering CIA-B's pins plainly (one 7 MHz cycle late on
  drive select), a timing exception on the CIA timer outputs, and moving the
  SDRAM controller's chip slot later in its 16-state schedule (an upstream
  redesign).

## Where it stands

Seed 14 of panel 6: setup +0.130, hold +0.243, every corner positive. The
lottery is better odds, not gone: 2 seeds in 20 against 1 in 59, with two
more within 0.12 ns. The walls left are many and small -- ss_ctrl's own state
machine (L, -0.09 median), the residual chipset cone (USERIO host address and
external floppy map, Agnus BPLCON0), sdram_ctrl's CPU select, ddram_ctrl and
ascal at -40 C -- each between -0.6 and 0 ns in a minority of seeds.

## After the 2026-10-17 upstream sync

Minimig-AGA `26eb46a..0bf2ab1` (all ten commits) re-rolled the netlist and
made it worse: 1 of 60 seeds closes (56: setup +0.008, hold +0.246 at the gate
corner; -0.110 at slow -40 C in ddram_ctrl), median about -0.42 ns against
-0.28 before the sync. Seed 14 went from +0.130 to -0.346.

The new wall is upstream's TG68K work, mostly the 68030 bus error frame
(`3afc8170`) and the address-error PC (`15a9bce9`): cache read data
(`cpu_dat_r`, clk_114) through cpu_wrapper's `ramdat` / `cpu_din` muxes and the
kernel's `data_read` into a five-level `data_write_tmp` mux, and `write_ena`
into `ae_pc`, inside one 8.8 ns clk_114 -> clk_sys relationship. It is the
worst family (D/G) on about half the seeds. The families this document fixed
stay fixed. Taking that path off is the next piece of work.


### cpu_rdq (fb9559cc): the CPU input wall moves, the total does not improve

`rtl/cpu_rdq.v` registers the ram1/ram2 return mux at clk_114 from the ports'
next-state outputs, taking a level off the cache -> TG68K hop. Same panel
(seeds 21-38, 41, 42), before -> after:

| family | median before | median after | failing |
|---|---|---|---|
| D/G cache data into the CPU | -0.317 / -0.223 | S +0.079, G +0.933 | 18, 17 -> 6 |
| H.ddram_ctrl | -0.204 | -0.426 | 14 -> 20 |
| L.ss_ctrl_internal | -0.011 | -0.338 | 11 -> 19 |
| F.ddram_cache | +0.027 | -0.224 | 7 -> 15 |
| C.sdram_cache | +0.404 | +0.131 | 1 -> 8 |
| A_sys_to_sd_addr | +0.480 | -0.120 | 7 -> 14 |
| all_setup | -0.524 | -0.661 | 20 -> 20 |

0/20 close before and after. The family it was aimed at is fixed (D folds into
S, which now goes through cpu_rdq). C and F lost what the register's D input
added to the caches' output cones -- the expected cost. A and L moved by more
than the ~0.3 ns placement noise measured earlier, so this is not only
re-placement. Unless the next panel says otherwise, the change does not pay
for itself as it stands.

### Review fixes on top of cpu_rdq (20dd657c): worse again

Same panel. The review fixes (CIA-B reset lookahead, ss_ctrl fast_ena hold,
save-state refusals and halted restore) are behaviour fixes, small in logic,
yet the panel moved a long way:

| family | baseline | cpu_rdq | + review fixes |
|---|---|---|---|
| S / D+G (CPU input) | -0.317 | +0.079 (6/20) | -0.007 (10/20) |
| C.sdram_cache | +0.404 | +0.131 | -0.208 (18/20) |
| F.ddram_cache | +0.027 | -0.224 | -0.431 (19/20) |
| H.ddram_ctrl | -0.204 | -0.426 | -0.619 (20/20) |
| L.ss_ctrl_internal | -0.011 | -0.338 | -0.578 (18/20) |
| M.ascal | -0.073 | -0.086 | -0.272 (19/20) |
| all_setup | -0.524 | -0.661 | -1.069 |

Best seed 31 at -0.190; 0/20 close. Every family that is not the one
cpu_rdq targets drifts the same way at each step, which reads as the fitter
running out of room (83% ALMs before cpu_rdq) rather than as any one path.
cpu_rdq's own register is the change with a direct cost on C and F, and its
gain on S has already halved.

### cpu_rdq reverted (1a6aea8e): back to the baseline

Same panel, with the review fixes and SFC/DFC kept:

| family | baseline (04f7c750) | cpu_rdq | + review fixes | reverted |
|---|---|---|---|---|
| D sdram data into the CPU | -0.317 (18/20) | (S) +0.079 | (S) -0.007 | -0.198 (18/20) |
| G ddram data into the CPU | -0.223 (17/20) | +0.933 | +1.240 | -0.063 (15/20) |
| C.sdram_cache | +0.404 | +0.131 | -0.208 | +0.176 (7/20) |
| F.ddram_cache | +0.027 | -0.224 | -0.431 | +0.150 (6/20) |
| H.ddram_ctrl | -0.204 | -0.426 | -0.619 | -0.009 (10/20) |
| L.ss_ctrl_internal | -0.011 | -0.338 | -0.578 | -0.239 (13/20) |
| M.ascal | -0.073 | -0.086 | -0.272 | -0.079 (12/20) |
| A_sys_to_sd_addr | +0.480 | -0.120 | n/a | +0.328 (4/20) |
| all_setup median | -0.524 | -0.661 | -1.069 | **-0.465** |

0/20 close; best seeds 42 (-0.049) and 28 (-0.054). The revert recovers the
baseline and a little more, so the review fixes and SFC/DFC cost nothing
measurable on their own: the drift in the previous panel was cpu_rdq's.
D and G are the CPU input wall again, as before cpu_rdq.

### YC sync + Flink sprite fix (f9399d6c)

Same panel (run 39140295506), on top of the revert. It adds the Template_MiSTer
sys/ sync (1219ec87) and the AGA sprite fine-start fix (f9399d6c). The fix is
three extra clk of serial pipeline per sprite, with a tap mux.

| family | reverted (1a6aea8e) | + YC sync + sprite fix |
|---|---|---|
| D sdram data into the CPU | -0.198 (18/20) | -0.174 (16/20) |
| G ddram data into the CPU | -0.063 (15/20) | -0.164 (16/20) |
| C.sdram_cache | +0.176 (7/20) | +0.324 (3/20) |
| F.ddram_cache | +0.150 (6/20) | -0.088 (12/20) |
| H.ddram_ctrl | -0.009 (10/20) | -0.188 (15/20) |
| L.ss_ctrl_internal | -0.239 (13/20) | -0.222 (15/20) |
| M.ascal | -0.079 (12/20) | -0.060 (12/20) |
| A_sys_to_sd_addr | +0.328 (4/20) | -0.136 (15/20) |
| all_setup median | -0.465 | **-0.539** |

0/20 close. The best seed is 27 at -0.014 (hold +0.167), which the pick job
took; next is 28 at -0.146. A_sys_to_sd_addr is the one family that moved
well beyond seed noise. Its subfamilies AGNUS (-0.035, 11/20) and USERIO
(+0.064, 10/20) carry it. Denise has no path in A itself, so the likely cause is
placement pressure from the sprite pipeline in the chipset region rather than a
new path. Not yet split: a panel of each change alone would say which.

Seed 22 fails hold at -0.355, from clk_114 to clk_sys, on a2065
`csr0_out` -> `csr_shadow`. That seed's clk_sys tree reaches the capture flop
0.75 ns late, and the fitter did not pad the path enough to cover it. No other
seed has a negative hold (worst otherwise +0.143). The pick job rejects any
seed with negative hold, so it cannot ship, but it is recorded here in case the
same path recurs.

### The split: sprite fix alone, sys sync alone

Same panel, each change applied on its own to the reverted head a53d83cd:
debug/split-sprite-only (bdd507bf, run 39146038697) and debug/split-sys-only
(1219ec87, run 39146041521).

| family | reverted | sprite fix only | sys sync only | both (f9399d6c) |
|---|---|---|---|---|
| A_sys_to_sd_addr | +0.328 (4/20) | -0.024 (11/20) | +0.171 (7/20) | -0.136 (15/20) |
| A.AGNUS | n/a | +0.062 (9/20) | +0.487 (4/20) | -0.035 (11/20) |
| A.USERIO | n/a | +0.199 (6/20) | +0.588 (4/20) | +0.064 (10/20) |
| D sdram data into the CPU | -0.198 | -0.287 | -0.093 | -0.174 |
| G ddram data into the CPU | -0.063 | -0.268 | -0.127 | -0.164 |
| H.ddram_ctrl | -0.009 | -0.157 | -0.150 | -0.188 |
| L.ss_ctrl_internal | -0.239 | -0.238 | -0.280 | -0.222 |
| M.ascal | -0.079 | -0.023 | -0.199 (19/20) | -0.060 |
| all_setup median | -0.465 | -0.4625 | **-0.3735** | -0.539 |
| best seed | 42 -0.049 | 32 -0.202 | 22 -0.124 | 27 -0.014 |

A follows the sprite fix. It is negative in both panels that carry the fix and
positive in both that don't. Agnus and user I/O move with it, though Denise has
no path in A, so this is placement pressure in the chipset region, not a new
path. The sys sync alone leaves A positive and is the best median of the four.
It costs ascal (M, 19/20 seeds negative), which sits next to the video
output it changes.

The two changes do not add. Together they are worse than either alone, by
more than the sum of their single-change shifts on the median. That reads as
placement interaction, not as a path either change creates. Per-change median
shifts of about 0.1 ns are within what one netlist change moves a panel, so
only A's sign flip, consistent across all four panels, is a finding.

Hold: 3 of the 60 fits fail hold, all on the same structure. Seed 22 of the
combined panel fails on a2065 `csr0_out` -> `csr_shadow`. Seeds 29 and 24 of the
sys-only panel fail on `a2065_int2` -> `int2_s1` and `csr0_out` -> `csr_shadow`. Each
is a clk_114 register in a2065_ddr3_mailbox captured on clk_sys, with
0.73-0.76 ns of clock skew. None is in AmigaCD.sdc's a2065 false-path list (the
cmd_* and bram_* handshakes are). `int2_s1` is the first flop of a 2-FF
synchronizer, and csr_shadow is a free-running sample of quasi-static status.
The sprite-only panel's worst hold is +0.013.

### Family A off the blitter pointer read (e88e57ba)

The diagnostic fits of 088710e5 (family_paths_<seed>.rpt) showed every family A
path ending in one structure: Agnus's DMA arbitration -> the blitter pointer
bank's read select -> the bank -> address_out -> Gary -> row_new -> sd_addr.
The bank is now read at ptrsel (rtl/sim/bltrd proves agnus identical on every
clock). Same panel, run 39160702587:

| family | both (f9399d6c) | + pointer read at ptrsel |
|---|---|---|
| A_sys_to_sd_addr | -0.136 (15/20) | **+0.845 (0/20)** |
| A.AGNUS | -0.035 (11/20) | +1.214 (0/20) |
| A.USERIO | +0.064 (10/20) | +1.232 (0/20) |
| A.CIAB | +0.258 (6/20) | +1.289 (0/20) |
| A.cpu_wrapper | +0.186 (4/20) | +0.891 (0/20) |
| B_114_to_sd_addr | +0.326 (4/20) | +0.288 (3/20) |
| C.sdram_cache | +0.324 (3/20) | +0.267 (5/20) |
| D sdram data into the CPU | -0.174 (16/20) | -0.205 (15/20) |
| F.ddram_cache | -0.088 (12/20) | -0.185 (14/20) |
| G ddram data into the CPU | -0.164 (16/20) | -0.099 (12/20) |
| H.ddram_ctrl | -0.188 (15/20) | -0.254 (15/20) |
| L.ss_ctrl_internal | -0.222 (15/20) | -0.247 (17/20) |
| M.ascal | -0.060 (12/20) | -0.017 (11/20) |
| all_setup median | -0.539 | **-0.372** |

Family A is closed on every seed. Its worst case over 20 seeds is +0.230, and
no sub-family fails anywhere. That includes the CPU address path through
cpu_wrapper, which shared the Gary/row_new tail. The panel median is the best
measured since the 10-17 upstream sync. Worst hold is +0.132, so no hold
failures in 20 fits.

Still 0/20 close. Best seed 25 at -0.243, then 41 (-0.259) and 26 (-0.271): a
tighter spread, with no lucky near-miss like the previous panel's 27
(-0.014). The walls left are the four that predate this work, each failing in
three quarters of the seeds:
- L, ss_ctrl's own state machine;
- H, ddram_ctrl;
- D and F/G, the cache data into the CPU.

### Family L from registered compares (da9174e6) -- reverted

ss_ctrl's restore decisions (pay_idx against four constants, crc against
want_crc) became flags loaded with pay_idx and a registered crc_eq. Same
panel, run 39169155300:

| family | e88e57ba | + registered compares |
|---|---|---|
| L.ss_ctrl_internal | -0.247 (17/20) | -0.163 (15/20) |
| D sdram data into the CPU | -0.205 (15/20) | -0.301 (18/20) |
| F.ddram_cache | -0.185 (14/20) | -0.095 (12/20) |
| G ddram data into the CPU | -0.099 (12/20) | -0.297 (17/20) |
| H.ddram_ctrl | -0.254 (15/20) | -0.248 (17/20) |
| M.ascal | -0.017 (11/20) | -0.093 (15/20) |
| all_setup median | **-0.372** | -0.549 |

L moved 0.08 ns, under the noise line. The median fell by 0.18, carried by D
and G, which the change does not touch: a placement re-roll, but no gain to
set against it. Reverted in c4e0507e. Worst hold +0.199; best seed 22 at
-0.132.

### Cache read request off the state decode (c496d5b1)

The diagnostic fits of 3dbfa5a1 showed H's worst path was not inside
ddram_ctrl: on seeds 31 and 22 it was F's path, ram2's D-cache tag RAM -> the
18-bit tag compare -> the cache state machine's next-state decode ->
sdr_read_req (-0.331 on seed 31, where sdr_read_req ended 6 of the 10 worst
H paths). ddram_ctrl's own paths came second (wq_a -> sp_conf_r, -0.002 on
seed 35). sdr_read_req now has its own expression; rtl/sim/cachereq proves the
module identical on every clock. The module is shared with ram1. Same panel,
run 39175622637:

| family | e88e57ba | + cache request off the decode |
|---|---|---|
| A_sys_to_sd_addr | +0.845 (0/20) | +0.486 (2/20, A.cpu_wrapper) |
| B_114_to_sd_addr | +0.288 (3/20) | +0.173 (5/20) |
| C.sdram_cache | +0.267 (5/20) | +0.380 (1/20) |
| D sdram data into the CPU | -0.205 (15/20) | 0.000 (10/20) |
| F.ddram_cache | -0.185 (14/20) | **+0.135 (4/20)** |
| G ddram data into the CPU | -0.099 (12/20) | +0.062 (7/20) |
| H.ddram_ctrl | -0.254 (15/20) | -0.052 (11/20) |
| L.ss_ctrl_internal | -0.247 (17/20) | -0.285 (19/20) |
| M.ascal | -0.017 (11/20) | -0.063 (16/20) |
| all_setup median | -0.372 | **-0.355** |

Seed 35 closes (setup +0.051, hold +0.234): the first seed to close since the
10-17 sync. Worst hold +0.174. Kept. L is now the widest wall, failing in 19
of 20 seeds with a worst of -1.083.

### Family L from every refusal as a flag (0a8fe3b7) -- reverted

Every restore refusal gate (magic, version, length, core_words, fingerprint,
payload CRC) read a flag loaded with its operand, where c496d5b1's panel had
the compares in front of load_busy on seeds 29, 42, 37 and 31. Same panel,
run 39181718397:

| family | c496d5b1 | + refusals from flags |
|---|---|---|
| L.ss_ctrl_internal | -0.285 (19/20) | -0.189 (17/20) |
| D sdram data into the CPU | 0.000 (10/20) | -0.175 (16/20) |
| F.ddram_cache | +0.135 (4/20) | -0.145 (15/20) |
| G ddram data into the CPU | +0.062 (7/20) | -0.099 (14/20) |
| H.ddram_ctrl | -0.052 (11/20) | -0.247 (18/20) |
| M.ascal | -0.063 (16/20) | -0.023 (11/20) |
| all_setup median | **-0.355** | -0.459 |

L moved 0.10 ns, under the noise line, the families the change does not touch
re-rolled worse, and seed 35 no longer closes (best seed 24, -0.017).
Reverted in 5029a4a3. Worst hold +0.192.

F's swing between these two panels (+0.135 -> -0.145) on an unchanged cache
is the noise line at work: c496d5b1's gain on F and H is real only as far as
it holds on the next panel that does not touch them.

### MAX_FANOUT on ddram_ctrl's ss_port_own (2b894af6) -- reverted

Run 39186900101. The duplicates were made (8 per seed) and the ss_port_own ->
d_address paths that were seed 33's -1.386 are gone, but the panel did not
move: H -0.055 (11/20), median -0.393, 0/20 close (best seed 38, -0.093). One
seed's outlier is not what the panel measures. Reverted in 85328d13.

Two things this panel showed that the next attempts take up:

- Two hold failures, both 114 MHz -> clk_sys crossings: seed 30 a2065
  mailbox csr0_out -> regfile csr_shadow (-0.325; the crossing row 12 keeps
  timed on purpose) and seed 34 ss_ctrl pay_idx -> AmigaCD.sv's ss_dbg_meta
  (-0.289), the first stage of the diagnostics' 2-FF synchroniser, which is
  not constrained as one.
- L's worst path of the panel, seed 35, -2.960: ss_ctrl's shadow_rd_addr ->
  the shadow register file -> shadow_rd_data -> sh_low / crc_shift, a
  combinational round trip out of ss_ctrl and back in one clk_114 cycle. The
  same round trip was seed 32's L worst on the 0a8fe3b7 panel (-0.488).

### Shadow readback multicycle and the diagnostics synchroniser (d6f02c61) -- kept

Run 39192993535. Both exceptions matched: the fit log's only 332174 warnings
are the four of every run (AmigaCD.sdc 167 and 169, z3sdr_* and sdram_dual*,
from upstream 26eb46a; synthesis folds those registers, so the false paths have
nothing to attach to). No shadow_rd_addr path is left in L.

| family | c496d5b1 | 2b894af6 (same RTL) | + rows 18, 19 |
|---|---|---|---|
| L.ss_ctrl_internal | -0.285 (19/20), worst -1.083 | -0.316 (18/20), worst -2.960 | **-0.159 (14/20), worst -0.696** |
| D sdram data into the CPU | 0.000 (10/20) | -0.260 (15/20) | -0.255 (20/20) |
| F.ddram_cache | +0.135 (4/20) | +0.099 (8/20) | -0.005 (10/20) |
| G ddram data into the CPU | +0.062 (7/20) | -0.192 (17/20) | -0.211 (15/20) |
| H.ddram_ctrl | -0.052 (11/20) | -0.055 (11/20) | -0.105 (14/20) |
| M.ascal | -0.063 (16/20) | -0.110 (14/20) | -0.198 (16/20) |
| all_setup median | -0.355 | -0.393 | -0.519 |
| hold failures | 0 | 2 | 0 |

Kept, against the median. The rule exists to stop a placement re-roll being
read as a gain; here the change is two timing exceptions that state checked
facts, so keeping them cannot make the hardware worse, and removing them
would put false violations back in the gate. Their own family improved on
all three measures against both baselines. D, G and M, which they do not
reach, moved by the amounts rows 16 and 17 showed on unchanged RTL. Best
seed 37 at -0.075.

D (20/20) and G (15/20) -- the cache's data into TG68K -- are now the widest
walls.

### Where each family stands after row 19

What is left, and why each is or is not worth another attempt within the
rules (cycle-exact, nothing upstream changed):

- **D, G -- cache data into TG68K (20/20, 15/20).** A true single-cycle path:
  the cache loads cpu_dat_r on the edge it raises cpu_ack, cpu_ack is ramready,
  ramready opens the CPU's clock enable, and TG68K consumes the word on the
  next edge. The data cannot arrive earlier (the tag and data RAMs answer in
  READ), so no exception applies -- unlike the CPU -> RAM direction, which the
  SDC's first lines make multicycle. cpu_wrapper's own mux in front is two
  levels; the other 10-25 are inside TG68KdotC_Kernel, which is upstream. The
  only lever left is row 6's registered return (cpu_rdq). Row 6 was judged on a
  single panel before the noise line was measured (D/G better, C/F/H/L worse,
  median -0.524 -> -0.661).
  [Corrected 2026-10-19: an earlier version of this note said cpu_rdq costs a
  clk_114 cycle on every RAM read. It does not. It is a lookahead register --
  each port hands over the value its return registers take at the next clock
  -- and on every clk_sys edge, the only edges the CPU samples, it equals the
  mux it replaces, which its bench checks. It changes no CPU-visible timing.]
- **M -- ascal (16/20).** sys/ascal.vhd, the framework's scaler. Not ours to
  change; row 3 (disabling the adaptive filter) is the only lever and was
  rejected as a feature loss.
- **L -- ss_ctrl (14/20, -0.159).** After rows 14, 16 and 18 its paths are
  diffuse: the scan timeout counter into load_busy, the state register's own
  decode, shadow-free CLUT reads. No cone dominates.
- **H -- ddram_ctrl (14/20, -0.105).** Also diffuse: the request select chain
  into the speculative ram_addr register (wq_n, stg_v, sdr_read_req,
  dma_read_ack all appear), sp_n -> sp_conf_r, the tag RAM into cpu_dat_r.
  Each appears on one or two seeds.
- **F, C, B, K, N, E, A, P** median positive.

### Stopped here (2026-10-19)

The owner chose to stop after row 19. Row 6's registered RAM return (the only
lever left on D/G) was offered for a re-run under the noise-line rules and
first declined on the strength of that wrong cost note (corrected above); the
owner then asked for it anyway, which is row 20.

The one closing build since the 10-17 sync is seed 35 of c496d5b1's panel
(run 39175622637, setup +0.051, hold +0.234), the `core` artifact
AmigaCD_20261019.rbf. Its RTL is the current RTL: everything after c496d5b1
is either reverted or SDC/bench only (d6f02c61), so that bitstream is the
present design without rows 18 and 19's timing exceptions, which only change
what STA reports.

Copied into `releases/AmigaCD_20261019.rbf` (sha256 fe70569f904e8bdf28211aab3fa262e1835194a4e5dd6473bd7cb8f791cc5e8b),
since the CI artifact expires on 2026-11-02. Its fit.json reports all_setup
-0.101: the family report takes the minimum over every corner (the slow -40 C
one here), while the gate is the slow 100 C corner only, where it is +0.051.
Not yet run on hardware.

### cpu_rdq again (ad8aa2a7, row 20) -- reverted

Run 39335315169, seeds 21-38, 41, 42, against d6f02c61's panel (run
39192993535) on the same list:

| family | d6f02c61 | + cpu_rdq |
|---|---|---|
| D / S (sdram data into the CPU) | -0.255 (20/20) | S +0.101 (6/20) |
| G ddram data into the CPU | -0.211 (15/20) | +1.139 (0/20) |
| C.sdram_cache | +0.510 | -0.129 (12/20) |
| F.ddram_cache | -0.005 | -0.399 (20/20) |
| H.ddram_ctrl | -0.105 | -0.596 (20/20) |
| L.ss_ctrl_internal | -0.159 | -0.323 (19/20) |
| M.ascal | -0.198 | -0.127 (12/20) |
| all_setup median | -0.519 | **-0.728** |

0/20 close; best seed 35 at -0.366. This is row 6's panel again, nearly
family for family: the CPU input wall goes, and C, F and H -- the caches'
output cones, which now also feed cpu_rdq's D input, and the DDR3 controller
beside them -- each lose more than the 0.3 ns noise line. The median is worse
by 0.21. Reverted in cf8f795c. Two fits of the
same idea on two netlists agree, so this is not placement luck: do not try the
registered RAM return a third time without a change that also takes load off
the cache outputs.

### Registered shadow readback (89e08f32, row 21) -- kept on the owner's call

Run 39341492928 on 9bd03194 (row 20 reverted, with the 68030-no-MMU save
state change, which is small and on the CPU side), seeds 21-38, 41, 42,
against d6f02c61's panel:

| family | d6f02c61 | row 21 |
|---|---|---|
| L.ss_ctrl_internal | -0.159 (14/20) | -0.275 (17/20) |
| D sdram data into the CPU | -0.255 (20/20) | -0.243 (18/20) |
| G ddram data into the CPU | -0.211 (15/20) | -0.279 (16/20) |
| H.ddram_ctrl | -0.105 (14/20) | -0.292 (17/20) |
| F.ddram_cache | -0.005 (10/20) | -0.147 (13/20) |
| C.sdram_cache | +0.510 | +0.131 (6/20) |
| M.ascal | -0.198 (16/20) | -0.047 (11/20) |
| all_setup median | -0.519 | -0.582 |

0/20 close; best seed 31 at -0.290. Every move is inside the 0.3 ns noise
line, L's included, so by the rule this is "no change" and would be
reverted. Kept because it replaces row 18's multicycle with registers: the
readback no longer depends on a timing exception being right, and the
equivalence is a bench (rtl/sim/regshadow, falsified four ways) rather than
an argument in the SDC.

### 40-seed sweep on c8103f94 (item 1) -- no seed closes; row 22's baseline

Run 39375965435: the netlist with the 68030 MMU save state (format 1.5), row
21 kept and the dead MAX_FANOUT lines removed, seeds 21-38, 41-62. No seed
closes. Nearest: seed 47 at -0.009 (hold +0.155) and seed 61 at -0.072;
then 31 (-0.226), 33 (-0.269), 56 (-0.308). Seeds 24 and 55 also failed hold
(-0.559, -0.435), the first hold failures since row 19.

| family | median | worst | seeds < 0 (of 40) |
|---|---|---|---|
| D sdram data into the CPU | -0.344 | -1.422 | 38 |
| G ddram data into the CPU | -0.363 | -1.615 | 37 |
| H.ddram_ctrl | -0.275 | -0.784 | 37 |
| F.ddram_cache | -0.206 | -0.501 | 30 |
| L.ss_ctrl_internal | -0.225 | -0.763 | 30 |
| M.ascal | -0.025 | -0.502 | 22 |
| C.sdram_cache | +0.348 | -0.362 | 4 |
| all_setup | -0.518 | -1.615 | 40 |

On the fixed panel list alone (seeds 21-38, 41, 42) the all_setup median is
-0.556, 0/20 close: the figure row 22 is judged against. D and G are the
CPU input wall again and the target of row 22. No QSF seed was set from this
sweep, since row 22 changes the netlist.

### Read gate and fast cache hits (d7823233, row 22) -- reverted

Run 39383054413, seeds 21-38, 41, 42, against the same seeds of the c8103f94
sweep (run 39375965435):

| family | c8103f94 | row 22 |
|---|---|---|
| D sdram data into the CPU | -0.344 | -0.310 (16/20) |
| G ddram data into the CPU | -0.363 | -0.233 (18/20) |
| C.sdram_cache | +0.348 | -0.335 (19/20) |
| F.ddram_cache | -0.206 | -0.520 (20/20) |
| H.ddram_ctrl | -0.275 | -0.605 (20/20) |
| L.ss_ctrl_internal | -0.225 | -0.448 (20/20) |
| M.ascal | -0.025 | -0.345 (17/20) |
| all_setup median | -0.556 | **-0.877** |

0/20 close; best seed 23 at -0.450; seed 22 failed hold (-0.387). Reverted
in the commit after this section's: every RTL, SDC and CI file is
byte-identical to c8103f94 again.

[Corrected 2026-10-20, from the artifacts: the multicycle DID apply -- no new
332174 warnings, and on row 22's seed 34 the cpu_dat_r launches are gone from
D/G, leaving only cpu_ack / cpu_ack_l paths at -0.015 / -0.009. On c8103f94,
109 of the 120 worst D/G paths start at cpu_dat_r. So the gate worked; the
panel was lost to the fast hit's cost in C, F, H and to placement, and with
D/G set aside every c8103f94 seed is still 0.34-0.54 ns short in some other
family. The paragraph below is the guess this replaces.]

Two things went wrong. D and G hardly improved, which says the multicycle
took little of them: what remains of D and G on this netlist was not the
cpu_dat_r launches it names -- most likely the ack -> ready -> TG68K clock
enable paths, which stayed single-cycle by design -- and that was not
checked before building it (the family report puts every ram1/ram2 cache
register into D/G, not only the data). And the fast hit put the tag compare
into IDLE's next-state and cpu_dat_r's load enable, the same cache output
cones cpu_rdq loaded (rows 6, 20), and C, F and H paid as they did then.

Before trying the CPU input path again: split D and G by launch register
(cpu_dat_r vs cpu_ack vs the rest) on a fit's family_paths report, so the
change is aimed at what actually fails. The bench (rtl/sim/rdgate) and the
module are in d7823233 for reuse.

### Item 1 closed: SEED 47

The netlist is c8103f94's again, so its 40-seed sweep stands: no seed
closes, and seed 47 is the nearest at setup -0.009, hold +0.155. AmigaCD.qsf's
SEED goes from 56 (-0.308 on this netlist) to 47. A local build with it
misses timing by 9 ps at the slow 100 C corner -- not a closing build.
releases/AmigaCD_20261019.rbf (seed 35 of c496d5b1, +0.051) remains the only
closing bitstream; it predates the 68030 save states.

### 85 C measurement (policy, not a design change) -- not adopted

Run 39394305042: c8103f94's netlist with `MAX_CORE_JUNCTION_TEMP 85` instead
of the device's 100 (1093bb7d, reverted straight after), seeds 21-38, 41, 42,
against the same seeds at 100 C in run 39375965435:

| | 100 C | 85 C |
|---|---|---|
| all_setup median | -0.556 | -0.402 |
| best seed | 31, -0.226 | 21, -0.130 |
| close | 0/20 | 0/20 |
| D / G (CPU input) | -0.344 / -0.363 | -0.164 / -0.324 |
| H.ddram_ctrl | -0.275 | -0.273 |
| L.ss_ctrl_internal | -0.225 | -0.155 |

The cooler corner buys about 0.15 ns of median (the fit also re-places, so
family figures mix both effects), and no seed closes with it either. With
seed 47 at -0.009 on the 100 C sweep, an 85 C bar would very likely pass
that seed -- but adopting it means signing off on a junction never above
85 C on every board, which is the owner's call, and on its own it does not
make the design close. Left at 100 C.

### Five save-state retiming banks removed (b80fca71, row 23) -- kept

Run 39417638838, seeds 21-38, 41, 42, against the same seeds of the
c8103f94 sweep:

| family | c8103f94 | row 23 |
|---|---|---|
| D sdram data into the CPU | -0.344 (38/40) | -0.344 (19/20) |
| G ddram data into the CPU | -0.363 | -0.405 (18/20) |
| H.ddram_ctrl | -0.275 | -0.177 (17/20) |
| F.ddram_cache | -0.206 | -0.100 (15/20) |
| L.ss_ctrl_internal | -0.225 | -0.054 (11/20) |
| M.ascal | -0.025 | -0.017 (10/20) |
| C.sdram_cache | +0.348 | +0.379 (2/20) |
| all_setup median | -0.556 | **-0.496** |

0/20 close; best seed 27 at -0.039, then 22 (-0.185) and 41 (-0.259). No
hold failures (worst +0.115), so the existing false paths do cover the
crossings the banks used to re-time; the only 332174 warnings are the two
pre-existing ones. Seed 27's fit: 48,441 registers (was 52,321) but
34,913 ALMs (was 35,075, 83%) -- the flops were packed into ALMs that also
carry logic, so the logic footprint barely moved. Removing registers is not
the area lever this design needs; ALM-level logic is.

Kept by the rule (median and H, L, F better, nothing clearly worse), with
the caveat that each shift is inside the 0.3 ns placement noise. D and G
are the wall again and untouched: row 22's gate is the proven fix for them,
and its fast-hit half is what has to change.

### The read gate, two ways (rows 24 and 25) -- both reverted

Runs 39444091321 (row 24, 04926004) and 39445766384 (row 25, 406e0a62),
seeds 21-38, 41, 42, against row 23 (run 39417638838). Medians are over the
gate's per-seed setup figures.

| | row 23 | row 24: gate only | row 25: gate + lean fast hit |
|---|---|---|---|
| median | -0.496 | -0.493 | -0.764 |
| close | 0/20 | 0/20 | 0/20 |
| best seed | 27, -0.039 | 38, -0.200 | 36, -0.236 |
| D (sdram data into CPU) | -0.344 (19/20) | -0.100 (14/20) | -0.574 (19/20) |
| G (ddram data into CPU) | -0.405 (18/20) | -0.026 (11/20) | -0.637 (19/20) |
| C.sdram_cache | +0.379 | +0.100 | +0.176 |
| F.ddram_cache | -0.100 | -0.087 | -0.058 |
| H.ddram_ctrl | -0.177 | -0.209 | -0.265 |
| L.ss_ctrl_internal | -0.054 | -0.096 | -0.231 |
| TG68K reads a clk_sys later | -- | 44% (every hit) | ~9.5% |

Row 24 does what it was built for -- D and G move by +0.24 and +0.38 ns --
and the median does not move: with the CPU input wall down, each seed is held
by H, L, F or M at about the same depth, as the D/G split predicted. Row 25's
fast hit, even lean, puts D and G back behind where they started, so the
early ack itself (tag compare -> ack -> the CPU's clock enable) is on the
critical path, not only the loads row 22 gated. Neither closes a seed.

Both reverted on the owner's call (2026-10-20): every RTL, SDC, QSF and CI
file is byte-identical to row 23 (f8a30137) again. The gate (cpu_rdgate) and
its bench stay in 04926004 / 406e0a62 for reuse; it is the proven fix for
D and G, and worth bringing back only once the families behind them (H, L,
F, M) have moved, since on its own it buys D and G but not a closing seed.
