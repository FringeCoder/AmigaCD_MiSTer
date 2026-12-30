// tb_ddram_equiv.sv
//
// ddram_ctrl, with its cpu_cache_new, against a frozen copy of the pair as it
// was before two timing changes (docs/seed-lottery.md, 2026-12-22):
//   - a write that hits a stream buffer line is remembered in drop_r and
//     applied at the start of the next clock (sb_v_e and friends);
//   - the cache's read data mux sits behind its registers.
// Both are retimings, so every output has to be identical on every clock.
//
// One stimulus drives both, taken from the DUT's own outputs where it needs a
// handshake: a CPU that walks up and down through a few lines, so the stream
// buffer starts, hits, is taken and refilled, with posted writes, long reads
// and writes and Zorro shared accesses into the same lines; bridge DMA reads
// and writes to them; the second memory port; save-state ownership; blitter
// barriers; resets. The DDR3 model has random latency and random BUSY.
//
// Fails on a mismatch, a hang, or zero count of any case the two changes
// touch -- above all a drop with a beat owed (kill), a drop from each source,
// and a CPU read, a cache take or a new drop on the clock a drop is applied.
// The take is rare (a queued write to the second line has to leave on the one
// clock between the cache's decision and its take), so run.sh asks for it over
// all seeds together.
`timescale 1ns/1ps
`ifndef SEED
`define SEED 1
`endif
`ifndef NCLK
`define NCLK 400000
`endif
module tb_ddram_equiv;

reg clk = 0;
always #5 clk = ~clk;
integer seed = `SEED;
function integer rnd(input integer n); rnd = $unsigned($urandom(seed)) % n; endfunction

reg         reset_n = 0, cache_rst = 1, cache_inhibit = 0, dsw = 1;
reg   [3:0] cctl = 4'b0001;
reg         BUSY = 0, DRDY = 0;
reg  [63:0] DOUT = 0;
reg  [28:0] m2a = 0;  reg [7:0] m2bc = 1; reg m2rd = 0, m2we = 0; reg [63:0] m2wd = 0; reg [7:0] m2be = 0;
reg         bar = 0;
reg         ss_frz = 0, ss_ld = 0, ss_wr = 0, ss_rd = 0, ss_park = 0;
reg  [28:0] ss_a = 0; reg [63:0] ss_wd = 0; reg [7:0] ss_be = 0;
reg  [28:1] ca = 0; reg cs = 0; reg [1:0] cst = 2'd2; reg cl = 0, cu = 0, shared = 0, lng = 0, lng1 = 0;
reg  [15:0] cwd = 0, cwl = 0;
reg  [28:1] da = 0; reg dcs = 0, dwe = 0, dl = 0, du = 0; reg [15:0] dwd = 0;

`define PORTS(P) \
	.sysclk(clk), .reset_n(reset_n), .cache_rst(cache_rst), .cache_inhibit(cache_inhibit), \
	.cpu_cache_ctrl(P``ctl), .dcache_sw_en(dsw), .DDRAM_CLK(), .DDRAM_BUSY(BUSY), \
	.DDRAM_BURSTCNT(P``bc), .DDRAM_ADDR(P``a), .DDRAM_DOUT(DOUT), .DDRAM_DOUT_READY(DRDY), \
	.DDRAM_RD(P``rd), .DDRAM_DIN(P``din), .DDRAM_BE(P``be), .DDRAM_WE(P``we), \
	.mem2_address(m2a), .mem2_burstcount(m2bc), .mem2_read(m2rd), .mem2_readdata(P``m2q), \
	.mem2_readdatavalid(P``m2v), .mem2_writedata(m2wd), .mem2_byteenable(m2be), .mem2_write(m2we), \
	.mem2_waitrequest(P``m2w), .blt_barrier_req(bar), .blt_barrier_ack(P``barack), \
	.ss_freeze(ss_frz), .ss_load_busy(ss_ld), .ss_address(ss_a), .ss_writedata(ss_wd), \
	.ss_byteenable(ss_be), .ss_write(ss_wr), .ss_read(ss_rd), .ss_readdata(P``ssq), \
	.ss_readdatavalid(P``ssv), .ss_waitrequest(P``ssw), .ss_ram_idle(P``ssi), .ss_cpu_parked(ss_park), \
	.cpuAddr(ca), .cpuCS(cs), .cpustate(cst), .cpuL(cl), .cpuU(cu), .cpuWR(cwd), .cpuRD(P``q), \
	.ramshared(shared), .cpuLong(lng), .ramready(P``rdy), .cpuLong1(lng1), .cpuWR_lo(cwl), \
	.cpuRD_hi(P``qh), .ramready_l(P``rdyl), .dmaAddr(da), .dmaCS(dcs), .dmaWE(dwe), .dmaL(dl), \
	.dmaU(du), .dmaWR(dwd), .dmaRD(P``dq), .dmaACK(P``dack), .dbg(P``dbg), .dbg_hps(P``dbgh)
`define WIRES(P) \
	wire [7:0] P``bc, P``be; wire [28:0] P``a; wire P``rd, P``we, P``m2v, P``m2w, P``barack, P``ssv, P``ssw, P``ssi; \
	wire [63:0] P``din, P``m2q, P``ssq; wire [15:0] P``q, P``qh, P``dq; wire P``rdy, P``rdyl, P``dack; \
	wire [39:0] P``dbg; wire [127:0] P``dbgh;
// The address is compared while a command is up: ddram_ctrl leaves it free
// otherwise (ra_rest in ddram_ctrl.v), and so are dbg_hps's words 4 and 5.
`define ALL(P) {P``bc, P``be, (P``a & {29{P``rd | P``we}}), P``rd, P``we, P``m2v, P``m2w, P``barack, P``ssv, P``ssw, P``ssi, \
	P``din, P``m2q, P``ssq, P``q, P``qh, P``dq, P``rdy, P``rdyl, P``dack, P``dbg, \
	(P``dbgh & ((P``rd | P``we) ? {128{1'b1}} : {32'hFFFFFFFF, 16'h0000, 16'hE000, 64'hFFFFFFFFFFFFFFFF}))}
`WIRES(d_)
`WIRES(r_)
// The clear bit goes through one more register in the DUT's cache (cc_clr_s,
// 2026-12-23), so the reference gets it a clock later.
wire [3:0] d_ctl = cctl;
reg        clr_q = 0;
wire [3:0] r_ctl = {clr_q, cctl[2:0]};
always @(posedge clk) clr_q <= (!reset_n || !cache_rst) ? 1'b0 : cctl[3];
ddram_ctrl     dut   (`PORTS(d_));
ddram_ctrl_ref ref_i (`PORTS(r_));

// ---- DDR3 model: reads queued, one beat a clock after a random latency ----
integer beats = 0, lat = 0;
reg [7:0] qb [0:63]; integer qh = 0, qt = 0, qn = 0;
always @(posedge clk) begin
	BUSY <= (rnd(4) == 0);
	DRDY <= 0;
	if (!reset_n) begin qh = 0; qt = 0; qn = 0; beats = 0; lat = 0; end
	else begin
		if (d_rd && !BUSY) begin qb[qt] = d_bc; qt = (qt + 1) % 64; qn = qn + 1; end
		if (beats == 0 && qn != 0) begin beats = qb[qh]; qh = (qh + 1) % 64; qn = qn - 1; lat = 1 + rnd(14); end
		else if (lat != 0) lat = lat - 1;
		else if (beats != 0 && rnd(5) != 0) begin
			DRDY <= 1; DOUT <= {$urandom(seed), $urandom(seed)}; beats = beats - 1;
		end
	end
end

// ---- CPU, DMA, second port, save state, barrier ----
integer gap = 0, hold = 0, dgap = 20, dhold = 0, sst = 0, ssn = 0, ssout = 0, dir = 1, bhold = 0;
integer n_tmo = 0, n_acc = 0, phase = 0;
reg [28:1] walk = 28'h8100040;
reg [28:1] nxt;
integer    aimat = 1, pair = 0, stall = 0, m2out = 0;
reg        aim = 0, lohalf = 0;
reg [28:1] hi_a = 0;
reg        quiet = 0;    // the CPU parks for a restore or save, or a reset
always @(posedge clk) if (reset_n) begin
	// CPU
	if (cs) begin
		hold = hold + 1;
		if (hold > 6000) n_tmo = n_tmo + 1;
		if (d_rdy || hold > 6000) begin cs <= 0; gap = (pair != 0) ? rnd(2) : rnd(4); end
	end
	else if (gap != 0) gap = gap - 1;
	else if ((lohalf || (!quiet && !bar)) && (lohalf || pair != 0 || rnd(3) != 0)) begin
		hold = 0; n_acc = n_acc + 1;
		if (rnd(40) == 0) dir = -dir;
		if (rnd(60) == 0) walk = 28'h8100000 + 4 * rnd(64);
		if (rnd(3) != 0) walk = walk + dir * (1 + rnd(4));
		nxt = walk;
		if (rnd(6) == 0) nxt = walk + 4 * (rnd(5) - 2);
		cs <= 1; ca <= nxt;
		cst <= (rnd(4) == 0) ? 2'd3 : (rnd(5) == 0) ? 2'd0 : 2'd2;
		{cu, cl} <= (rnd(5) == 0) ? 2'b01 : 2'b00;
		shared <= (rnd(25) == 0);
		cache_inhibit <= (rnd(20) == 0);
		lng1 <= 0; lng <= 0;
		if (!nxt[1] && rnd(3) == 0) begin lng <= 1; lng1 <= rnd(2); {cu, cl} <= 2'b00; end
		cwd <= $urandom(seed); cwl <= $urandom(seed);
		// a posted write to the second buffered line, then at once a read of
		// the first: the drop lands around the cache's take
		if (lohalf) begin
			// the second half of a long write the bus sends as two words: the
			// controller holds the first half until this arrives
			lohalf = 0; ca <= hi_a | 28'd1; cst <= 2'd3; {cu, cl} <= 0; shared <= 0; lng <= 0; lng1 <= 0;
		end
		else if (pair != 0) begin
			pair = 0; ca <= {dut.sb_a, 2'b00}; cst <= 2'd2; shared <= 0; cache_inhibit <= 0; {cu, cl} <= 0; lng <= 0; lng1 <= 0;
		end
		else if (dut.sb_v && dut.sc_v && rnd(3) == 0) begin
			pair = 1; stall = 1; ca <= {dut.sc_a, 2'b01}; cst <= 2'd3; shared <= 0; lng <= 0; lng1 <= 0;
		end
	end
	if (cs && d_rdy && cst == 2'd3 && lng && !lng1 && !ca[1] && !shared) begin lohalf = 1; hi_a = ca; gap = rnd(2); end
	if (!cs && rnd(4000) == 0) cctl[0] <= ~cctl[0];
	if (!cs && rnd(4000) == 0) dsw <= ~dsw;
	cctl[3] <= (rnd(6000) == 0) ? 1'b1 : (rnd(40) == 0) ? 1'b0 : cctl[3];

	// bridge DMA into the lines the CPU is walking, now and then timed to
	// arrive with a CPU read of the line the stream buffer holds
	aim = 0;
	if (!dcs && !d_dack && cs && hold == aimat && cst == 2 && dut.sb_v && dut.sb_a == ca[28:3]) begin aim = 1; aimat = 1 + rnd(4); end
	if (dcs) begin
		dhold = dhold + 1;
		if (dhold > 6000) n_tmo = n_tmo + 1;
		if (d_dack || dhold > 6000) begin dcs <= 0; dgap = 4 + rnd(60); end
	end
	else if (aim) begin dcs <= 1; dhold = 0; dwe <= 1; da <= ca; {du, dl} <= 0; dwd <= $urandom(seed); end
	else if (dgap != 0) dgap = dgap - 1;
	else if (!d_dack) begin
		dcs <= 1; dhold = 0; dwe <= (rnd(3) != 0);
		da <= walk + 4 * (rnd(5) - 2); {du, dl} <= rnd(3); dwd <= $urandom(seed);
	end

	// second port: one read at a time, as the arbiter counts only master 0's
	// overlapping reads
	if (d_m2v) m2out = m2out - 1;
	if ((m2rd | m2we) && !d_m2w) begin
		if (m2rd) m2out = m2out + m2bc;
		m2rd <= 0; m2we <= 0;
	end
	else if (!(m2rd | m2we) && m2out == 0 && (stall != 0 || rnd(40) == 0)) begin
		m2a <= {3'b001, 26'(rnd(4096))}; m2bc <= 1 + rnd(2); m2wd <= {$urandom(seed), $urandom(seed)};
		m2be <= $urandom(seed);
		if (stall != 0 || rnd(2)) m2rd <= 1; else begin m2we <= 1; m2bc <= 1; end
		stall = 0;
	end

	// save state: ask, wait for the grant, a few reads and writes, let go
	if (d_ssv) ssout = ssout - 1;
	case (sst)
		0: if (!bar && rnd(3000) == 0) begin
				if (rnd(2)) begin ss_ld <= 1; sst = 1; end
				else begin quiet <= 1; sst = 2; end
				ssn = 3 + rnd(6); ssout = 0;
			end
		1: begin quiet <= 1; if (quiet && !cs && !lohalf) begin ss_park <= 1; sst = 3; end end
		// ss_quiesce freezes only on an edge where the port was idle
		2: if (quiet && !cs && !lohalf && d_ssi) begin ss_park <= 1; ss_frz <= 1; sst = 3; end
		3: if (ss_rd | ss_wr) begin
				if (!d_ssw) begin
					if (ss_rd) ssout = ssout + 1;
					ss_rd <= 0; ss_wr <= 0;
				end
			end
			else if (dut.ss_port_own) begin
				if (ssn == 0) sst = 4;
				else if (rnd(2)) begin
					ssn = ssn - 1; ss_a <= {3'b001, 26'(rnd(4096))}; ss_wd <= {$urandom(seed), $urandom(seed)};
					ss_be <= 8'hFF; if (rnd(2)) ss_rd <= 1; else ss_wr <= 1;
				end
			end
		4: if (ssout == 0 && !ss_rd && !ss_wr) begin ss_ld <= 0; ss_frz <= 0; sst = 5; end
		5: begin ss_park <= 0; quiet <= 0; sst = 0; end
	endcase

	// blitter barrier (its cache clear drops the buffers)
	if (bar) begin
		bhold = bhold + 1;
		if (d_barack) bar <= 0;
		if (bhold > 20000) begin bar <= 0; n_tmo = n_tmo + 1; end
	end
	else if (sst == 0 && !quiet && rnd(2500) == 0) begin bar <= 1; bhold = 0; end
end

// ---- checks and coverage, on the clock's quiet half ----
integer cyc = 0, mism = 0, n_x = 0, n_st = 0;
integer c_dq = 0, c_dd = 0, c_db = 0, c_k0 = 0, c_k1 = 0, c_v = 0, c_v1 = 0, c_hit = 0, c_take = 0, c_offer = 0,
        c_req = 0, c_dd2 = 0, c_own = 0, c_strm = 0, c_ret = 0, c_alltake = 0;
reg p_wq = 0, p_dw = 0;
always @(negedge clk) begin
	cyc = cyc + 1;
	if (reset_n) begin
		if (`ALL(d_) !== `ALL(r_)) begin
			mism = mism + 1;
			if (mism < 6) $display("MISMATCH at %0d: q %h/%h qh %h/%h rdy %b/%b rd %b/%b we %b/%b a %h/%h idle %b/%b",
				cyc, d_q, r_q, d_qh, r_qh, d_rdy, r_rdy, d_rd, r_rd, d_we, r_we, d_a, r_a, d_ssi, r_ssi);
		end
		// The buffers' own state, a pending drop applied, is the old one's. Not
		// everything in it shows at the outputs soon, or at all.
		if ({dut.sb_v_e, dut.sb_wait, dut.sb_kill_e, dut.sc_v_e, dut.sc_wait, dut.sc_kill_e, dut.strm_on_e} !==
		    {ref_i.sb_v, ref_i.sb_wait, ref_i.sb_kill, ref_i.sc_v, ref_i.sc_wait, ref_i.sc_kill, ref_i.strm_on}) n_st = n_st + 1;
		if (^{d_rd, d_we, d_rdy, d_dack, d_ssi, d_m2v} === 1'bx) n_x = n_x + 1;
		if (dut.drop_r) begin
			if (p_wq) c_dq = c_dq + 1;
			if (p_dw) c_dd = c_dd + 1;
			if (!p_wq && !p_dw) c_db = c_db + 1;
			if (dut.sb_wait) c_k0 = c_k0 + 1;
			if (dut.sc_wait) c_k1 = c_k1 + 1;
			if (dut.sb_v) c_v = c_v + 1;
			if (dut.sc_v) c_v1 = c_v1 + 1;
			// the clock on which reading the raw bit instead would show
			if (dut.sb_v && dut.sb_on_cpu && !shared && dut.cache_req) c_hit = c_hit + 1;
			if (dut.sb_v && dut.sb_a == ca[28:3] && cs && cst == 2 && !shared) c_offer = c_offer + 1;
			if (dut.kept_take) c_take = c_take + 1;
			if (dut.cache_req) c_req = c_req + 1;
			if (dut.strm_on) c_strm = c_strm + 1;
			if (dut.ram_dout_ready && (dut.sb_wait | dut.sc_wait)) c_ret = c_ret + 1;
			if (dut.wq_pop || (dut.dw_sel && !dut.ram_busy)) c_dd2 = c_dd2 + 1;
		end
		if (dut.kept_take) c_alltake = c_alltake + 1;
		if (dut.ss_port_own) c_own = c_own + 1;
		p_wq = dut.wq_pop; p_dw = dut.dw_sel & ~dut.ram_busy;
	end
end

initial begin
	repeat (20) @(posedge clk);
	reset_n <= 1;
	repeat (`NCLK) @(posedge clk);
	// and once more through a reset in the middle of traffic
	reset_n <= 0; cs <= 0; dcs <= 0; m2rd <= 0; m2we <= 0; ss_rd <= 0; ss_wr <= 0; ss_ld <= 0; ss_frz <= 0;
	ss_park <= 0; bar <= 0; quiet <= 0; sst = 0; m2out = 0; lohalf = 0; pair = 0; stall = 0;
	repeat (20) @(posedge clk);
	reset_n <= 1;
	repeat (`NCLK / 4) @(posedge clk);
	$display("seed %0d: %0d clocks, %0d accesses, %0d mismatches, %0d state, %0d X, %0d timeouts, owned %0d, cache takes %0d", `SEED, cyc, n_acc, mism, n_st, n_x, n_tmo, c_own, c_alltake);
	$display("drops: queue %0d dma %0d barrier %0d; killing sb %0d sc %0d; over valid sb %0d sc %0d; while streaming %0d",
		c_dq, c_dd, c_db, c_k0, c_k1, c_v, c_v1, c_strm);
	$display("on the apply clock: would-be hit %0d, would-be offer %0d, take %0d, request %0d, beat back %0d, another write %0d",
		c_hit, c_offer, c_take, c_req, c_ret, c_dd2);
	if (mism == 0 && n_st == 0 && n_x == 0 && n_tmo == 0 && c_own > 0 && c_dq > 0 && c_dd > 0 && c_db > 0 && c_k0 > 0 && c_k1 > 0 &&
	    c_v > 0 && c_v1 > 0 && c_strm > 0 && c_offer > 0 && c_req > 0 && c_ret > 0 && c_dd2 > 0)
		$display("RUN: PASS");
	else $display("RUN: FAIL");
	$finish;
end
endmodule
