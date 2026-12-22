// Every gate a restore passes before it touches the machine, in lockstep with
// the frozen ss_ctrl_ref: magic, version, length, core_words, payload CRC and
// the Kickstart fingerprint. ss_ctrl decides them from flags registered beside
// the data (rd_ne_*, hdr_len_bad, crc_ne, kick_ne) instead of 32-bit compares in
// front of load_busy. tb_ss_port_own feeds random DDR3 data, so its loads all
// stop at the magic and none of the later gates runs there.
//
// The bench makes a real file: a save into a DDR3 model. Then it loads that file
// again and again, with nothing changed or with exactly one thing: a random bit
// of the magic, the version, core_words, the stored CRC or the payload, a length
// just inside or outside its limits, or one bit of the ROM in the machine. Each
// load must end as the change demands, and every output must equal the
// reference's on every clock. The ports come from tb_ss_port_own.sv.
`timescale 1ns/1ns
module tb_ss_load_gates;
parameter LOADS = 160;

reg clk = 0, rst_n = 0;
always #4 clk = ~clk;

reg [28:0] slot_base = 0;
reg  save_req = 0;
wire  d_save_busy, r_save_busy;
wire  d_save_ok, r_save_ok;
wire  d_save_fail, r_save_fail;
reg  load_req = 0;
wire  d_load_busy, r_load_busy;
wire  d_load_ok, r_load_ok;
wire  d_load_fail, r_load_fail;
wire [3:0] d_load_fail_code, r_load_fail_code;
reg [64-1:0] state_in = 0;
wire [64-1:0] d_state_out, r_state_out;
wire  d_state_we, r_state_we;
reg  blit_busy = 0;
reg  disk_busy = 0;
reg  audio_busy = 0;
reg  cpu_boundary = 0;
reg  frame_tick = 0;
wire  d_freeze, r_freeze;
reg [24:1] chip_base = 0;
reg  fast_ena = 0;
reg [24:1] kick_base = 0;
wire  d_rom_scan, r_rom_scan;
wire  d_cache_flush, r_cache_flush;
wire  d_clut_active, r_clut_active;
wire [7:0] d_clut_addr, r_clut_addr;
reg [31:0] clut_rd_data = 0;
wire  d_clut_wr_en, r_clut_wr_en;
wire [31:0] d_clut_wr_data, r_clut_wr_data;
wire [8:0] d_shadow_rd_addr, r_shadow_rd_addr;
reg [15:0] shadow_rd_data = 0;
wire  d_shadow_ld_we, r_shadow_ld_we;
wire [8:0] d_shadow_ld_addr, r_shadow_ld_addr;
wire [15:0] d_shadow_ld_data, r_shadow_ld_data;
wire  d_replay_start, r_replay_start;
reg  replay_done = 0;
wire [24:1] d_sd_addr, r_sd_addr;
wire  d_sd_cs, r_sd_cs;
wire [1:0] d_sd_state, r_sd_state;
wire  d_sd_uds_n, r_sd_uds_n;
wire  d_sd_lds_n, r_sd_lds_n;
wire  d_sd_cache_inhibit, r_sd_cache_inhibit;
wire [15:0] d_sd_wr, r_sd_wr;
wire [15:0] sd_rd;
reg  sd_ready = 0;
wire [28:0] d_ddr_address, r_ddr_address;
wire [63:0] d_ddr_writedata, r_ddr_writedata;
wire [7:0] d_ddr_byteenable, r_ddr_byteenable;
wire  d_ddr_write, r_ddr_write;
wire  d_ddr_read, r_ddr_read;
reg [63:0] ddr_readdata = 0;
reg  ddr_readdatavalid = 0;
reg  ddr_waitrequest = 0;
wire [5:0] d_dbg_state, r_dbg_state;
wire [23:0] d_dbg_idx, r_dbg_idx;
wire  d_dbg_kick_warn, r_dbg_kick_warn;
wire  d_dbg_kick_unstable, r_dbg_kick_unstable;
reg  peek_req = 0;
reg [24:1] peek_addr = 0;
wire [127:0] d_peek_data, r_peek_data;
wire  d_peek_valid, r_peek_valid;
wire  d_peek_busy, r_peek_busy;
wire  d_peek_scan, r_peek_scan;
wire  d_port_own;
reg [31:0] cpu_pc = 0;
wire [127:0] d_pc_snapshot, r_pc_snapshot;
wire [63:0] d_kick_pair, r_kick_pair;
wire [7:0] d_peek_acks, r_peek_acks;
wire  d_peek_timeout, r_peek_timeout;

localparam [7:0] FR = 8'd3;

ss_ctrl #(.SAVE_FRAMES(FR), .LOAD_FRAMES(FR), .SCAN_TIMEOUT(24'd300),
          .CHIP_WORDS(24'h40), .SLOW_WORDS(24'h20), .FAST_BEATS(24'h10),
          .KICK_WORDS(24'h40), .SHADOW_ENTRIES(9'd8)) dut (
	.clk(clk),
	.rst_n(rst_n),
	.slot_base(slot_base),
	.save_req(save_req),
	.save_busy(d_save_busy),
	.save_ok(d_save_ok),
	.save_fail(d_save_fail),
	.load_req(load_req),
	.load_busy(d_load_busy),
	.load_ok(d_load_ok),
	.load_fail(d_load_fail),
	.load_fail_code(d_load_fail_code),
	.state_in(state_in),
	.state_out(d_state_out),
	.state_we(d_state_we),
	.blit_busy(blit_busy),
	.disk_busy(disk_busy),
	.audio_busy(audio_busy),
	.cpu_boundary(cpu_boundary),
	.frame_tick(frame_tick),
	.freeze(d_freeze),
	.chip_base(chip_base),
	.fast_ena(fast_ena),
	.kick_base(kick_base),
	.rom_scan(d_rom_scan),
	.cache_flush(d_cache_flush),
	.clut_active(d_clut_active),
	.clut_addr(d_clut_addr),
	.clut_rd_data(clut_rd_data),
	.clut_wr_en(d_clut_wr_en),
	.clut_wr_data(d_clut_wr_data),
	.shadow_rd_addr(d_shadow_rd_addr),
	.shadow_rd_data(shadow_rd_data),
	.shadow_ld_we(d_shadow_ld_we),
	.shadow_ld_addr(d_shadow_ld_addr),
	.shadow_ld_data(d_shadow_ld_data),
	.replay_start(d_replay_start),
	.replay_done(replay_done),
	.sd_addr(d_sd_addr),
	.sd_cs(d_sd_cs),
	.sd_state(d_sd_state),
	.sd_uds_n(d_sd_uds_n),
	.sd_lds_n(d_sd_lds_n),
	.sd_cache_inhibit(d_sd_cache_inhibit),
	.sd_wr(d_sd_wr),
	.sd_rd(sd_rd),
	.sd_ready(sd_ready),
	.ddr_address(d_ddr_address),
	.ddr_writedata(d_ddr_writedata),
	.ddr_byteenable(d_ddr_byteenable),
	.ddr_write(d_ddr_write),
	.ddr_read(d_ddr_read),
	.ddr_readdata(ddr_readdata),
	.ddr_readdatavalid(ddr_readdatavalid),
	.ddr_waitrequest(ddr_waitrequest),
	.dbg_state(d_dbg_state),
	.dbg_idx(d_dbg_idx),
	.dbg_kick_warn(d_dbg_kick_warn),
	.dbg_kick_unstable(d_dbg_kick_unstable),
	.peek_req(peek_req),
	.peek_addr(peek_addr),
	.peek_data(d_peek_data),
	.peek_valid(d_peek_valid),
	.peek_busy(d_peek_busy),
	.peek_scan(d_peek_scan),
	.port_own(d_port_own),
	.cpu_pc(cpu_pc),
	.pc_snapshot(d_pc_snapshot),
	.kick_pair(d_kick_pair),
	.peek_acks(d_peek_acks),
	.peek_timeout(d_peek_timeout)
);

ss_ctrl_ref #(.SAVE_FRAMES(FR), .LOAD_FRAMES(FR), .SCAN_TIMEOUT(24'd300),
          .CHIP_WORDS(24'h40), .SLOW_WORDS(24'h20), .FAST_BEATS(24'h10),
          .KICK_WORDS(24'h40), .SHADOW_ENTRIES(9'd8)) ref_i (
	.clk(clk),
	.rst_n(rst_n),
	.slot_base(slot_base),
	.save_req(save_req),
	.save_busy(r_save_busy),
	.save_ok(r_save_ok),
	.save_fail(r_save_fail),
	.load_req(load_req),
	.load_busy(r_load_busy),
	.load_ok(r_load_ok),
	.load_fail(r_load_fail),
	.load_fail_code(r_load_fail_code),
	.state_in(state_in),
	.state_out(r_state_out),
	.state_we(r_state_we),
	.blit_busy(blit_busy),
	.disk_busy(disk_busy),
	.audio_busy(audio_busy),
	.cpu_boundary(cpu_boundary),
	.frame_tick(frame_tick),
	.freeze(r_freeze),
	.chip_base(chip_base),
	.fast_ena(fast_ena),
	.kick_base(kick_base),
	.rom_scan(r_rom_scan),
	.cache_flush(r_cache_flush),
	.clut_active(r_clut_active),
	.clut_addr(r_clut_addr),
	.clut_rd_data(clut_rd_data),
	.clut_wr_en(r_clut_wr_en),
	.clut_wr_data(r_clut_wr_data),
	.shadow_rd_addr(r_shadow_rd_addr),
	.shadow_rd_data(shadow_rd_data),
	.shadow_ld_we(r_shadow_ld_we),
	.shadow_ld_addr(r_shadow_ld_addr),
	.shadow_ld_data(r_shadow_ld_data),
	.replay_start(r_replay_start),
	.replay_done(replay_done),
	.sd_addr(r_sd_addr),
	.sd_cs(r_sd_cs),
	.sd_state(r_sd_state),
	.sd_uds_n(r_sd_uds_n),
	.sd_lds_n(r_sd_lds_n),
	.sd_cache_inhibit(r_sd_cache_inhibit),
	.sd_wr(r_sd_wr),
	.sd_rd(sd_rd),
	.sd_ready(sd_ready),
	.ddr_address(r_ddr_address),
	.ddr_writedata(r_ddr_writedata),
	.ddr_byteenable(r_ddr_byteenable),
	.ddr_write(r_ddr_write),
	.ddr_read(r_ddr_read),
	.ddr_readdata(ddr_readdata),
	.ddr_readdatavalid(ddr_readdatavalid),
	.ddr_waitrequest(ddr_waitrequest),
	.dbg_state(r_dbg_state),
	.dbg_idx(r_dbg_idx),
	.dbg_kick_warn(r_dbg_kick_warn),
	.dbg_kick_unstable(r_dbg_kick_unstable),
	.peek_req(peek_req),
	.peek_addr(peek_addr),
	.peek_data(r_peek_data),
	.peek_valid(r_peek_valid),
	.peek_busy(r_peek_busy),
	.peek_scan(r_peek_scan),
	.cpu_pc(cpu_pc),
	.pc_snapshot(r_pc_snapshot),
	.kick_pair(r_kick_pair),
	.peek_acks(r_peek_acks),
	.peek_timeout(r_peek_timeout)
);

// load_busy falls one clock after the reference's (load_fall in ss_ctrl.v), and
// dbg_idx, which it steers, is not compared on that clock. Everything else is
// compared on every clock.
reg  r_lb_q = 0;
always @(posedge clk) r_lb_q <= rst_n & r_load_busy;
wire lb_tail = r_lb_q & ~r_load_busy;
wire [8191:0] outs_d = {d_save_busy, d_save_ok, d_save_fail, d_load_busy, d_load_ok, d_load_fail, d_load_fail_code, d_state_out, d_state_we, d_freeze, d_rom_scan, d_cache_flush, d_clut_active, d_clut_addr, d_clut_wr_en, d_clut_wr_data, d_shadow_rd_addr, d_shadow_ld_we, d_shadow_ld_addr, d_shadow_ld_data, d_replay_start, d_sd_addr, d_sd_cs, d_sd_state, d_sd_uds_n, d_sd_lds_n, d_sd_cache_inhibit, d_sd_wr, d_ddr_address, d_ddr_writedata, d_ddr_byteenable, d_ddr_write, d_ddr_read, d_dbg_state, d_dbg_idx, d_dbg_kick_warn, d_dbg_kick_unstable, d_peek_data, d_peek_valid, d_peek_busy, d_peek_scan, d_pc_snapshot, d_kick_pair, d_peek_acks, d_peek_timeout};
wire [8191:0] outs_r = {r_save_busy, r_save_ok, r_save_fail, (r_load_busy | lb_tail), r_load_ok, r_load_fail, r_load_fail_code, r_state_out, r_state_we, r_freeze, r_rom_scan, r_cache_flush, r_clut_active, r_clut_addr, r_clut_wr_en, r_clut_wr_data, r_shadow_rd_addr, r_shadow_ld_we, r_shadow_ld_addr, r_shadow_ld_data, r_replay_start, r_sd_addr, r_sd_cs, r_sd_state, r_sd_uds_n, r_sd_lds_n, r_sd_cache_inhibit, r_sd_wr, r_ddr_address, r_ddr_writedata, r_ddr_byteenable, r_ddr_write, r_ddr_read, r_dbg_state, (lb_tail ? d_dbg_idx : r_dbg_idx), r_dbg_kick_warn, r_dbg_kick_unstable, r_peek_data, r_peek_valid, r_peek_busy, r_peek_scan, r_pc_snapshot, r_kick_pair, r_peek_acks, r_peek_timeout};

// ---- memories. SDRAM: contents are a function of the address, plus one bit of
// ROM that can be flipped. DDR3: the slot and the fast RAM window.
reg         rom_flip = 0;
reg  [24:1] flip_a = 0;
reg  [3:0]  flip_b = 0;
wire [15:0] h = r_sd_addr[16:1] * 16'h9E37 ^ {r_sd_addr[8:1], r_sd_addr[24:17]};
assign sd_rd = h ^ ((rom_flip && r_sd_addr == flip_a) ? (16'd1 << flip_b) : 16'd0);
reg [63:0] slot [0:1023];
reg [63:0] fast [0:63];
reg        rq = 0;
reg [63:0] rq_d;
integer    lat = 0, k;

integer cyc = 0, mism = 0, wrong = 0, saves = 0, loads = 0, kind, n, bitn;
integer cnt [0:9];
reg [3:0] want;
reg        tail = 0;     // the last phase, where the two part by design
integer    tails = 0, tail_bad = 0;
reg [63:0] keep;
integer    keep_a;

always @(negedge clk) begin
	cyc = cyc + 1;
	if (!tail && outs_d !== outs_r) begin
		if (mism < 5) $display("MISMATCH cyc %0d, load kind %0d: an output differs from ss_ctrl_ref", cyc, kind);
		mism = mism + 1;
	end
end

task step;
begin
	@(posedge clk);
	if (r_ddr_write && !ddr_waitrequest)
		for (k = 0; k < 8; k = k + 1) if (r_ddr_byteenable[k]) begin
			if (r_ddr_address >= 29'h06000000) fast[r_ddr_address[5:0]][8*k +: 8] = r_ddr_writedata[8*k +: 8];
			else                               slot[r_ddr_address[9:0]][8*k +: 8] = r_ddr_writedata[8*k +: 8];
		end
	if (r_ddr_read && !ddr_waitrequest) begin
		rq = 1; lat = $urandom % 4;
		rq_d = (r_ddr_address >= 29'h06000000) ? fast[r_ddr_address[5:0]] : slot[r_ddr_address[9:0]];
	end
	#1;
	ddr_readdatavalid = 0; ddr_readdata = {$urandom, $urandom};
	if (rq) begin
		if (lat == 0) begin ddr_readdatavalid = 1; ddr_readdata = rq_d; rq = 0; end
		else lat = lat - 1;
	end
	ddr_waitrequest = ($urandom % 4 == 0);
	sd_ready    = ($urandom % 2 == 0);
	frame_tick  = ($urandom % 100 == 0);
	replay_done = ($urandom % 8 == 0);
	save_req = 0; load_req = 0;
end
endtask

task run_save;
begin
	save_req = 1; step; n = 0;
	while (!(r_save_ok | r_save_fail) || r_save_busy || n < 5) begin step; n = n + 1; if (n > 60000) begin $display("save hangs, state %0d", r_dbg_state); $finish; end end
	if (!r_save_ok) begin wrong = wrong + 1; $display("save failed"); end
	saves = saves + 1;
end
endtask

initial begin
	for (k = 0; k < 10; k = k + 1) cnt[k] = 0;
	for (k = 0; k < 64; k = k + 1) fast[k] = {$urandom, $urandom};
	slot_base = 29'h0100000; kick_base = 24'h7C0000; cpu_boundary = 1;
	state_in = {$urandom, $urandom}; kind = 0;
	repeat (4) step;
	rst_n = 1; repeat (4) step;
	for (loads = 0; loads < LOADS; loads = loads + 1) begin
		if (loads % 20 == 0) begin
			fast_ena = loads / 20; repeat (4) step;
			run_save; repeat (10) step;
		end
		// the early gates are cheap, the CRC and ROM ones walk the payload
		kind = (loads % 3 == 0) ? 5 + (loads / 3) % 5 : $urandom % 5;
		bitn = $urandom % 32; keep_a = 1; want = 0; rom_flip = 0;
		case (kind)
		0: begin want = 1; keep_a = 1; end                       // magic
		1: begin want = 2; keep_a = 1; bitn = bitn + 32; end     // version
		2: begin want = 3; keep_a = 2; end                       // core_words
		3: begin want = 3; keep_a = 0; end                       // length just too short / too long
		4: begin want = 3; keep_a = 0; end                       // length far out
		5: begin want = 0; keep_a = 0; end                       // nothing (the counter)
		6: begin want = 4; keep_a = 3; end                       // stored CRC
		7: begin want = 4; keep_a = 4 + $urandom % (dut.core_words / 2); bitn = $urandom % 64; end // payload
		8: begin want = 5; rom_flip = 1; flip_a = kick_base + $urandom % 64; flip_b = $urandom; end
		9: begin want = 0; keep_a = 0; end                       // length at its limits
		endcase
		keep = slot[keep_a];
		case (kind)
		3: slot[0][63:32] = ($urandom % 2) ? 32'd5 + dut.core_words : 32'h2FFFFF;
		4: slot[0][63:32] = ($urandom % 2) ? $urandom % 32'd6 : $urandom | 32'h00400000;
		9: slot[0][63:32] = (cnt[9] % 2) ? 32'd6 + dut.core_words : 32'h2FFFFE;
		8: ;
		default: slot[keep_a][bitn] = ~slot[keep_a][bitn];
		endcase
		load_req = 1; step; n = 0;
		while (!(r_load_ok | r_load_fail) || r_load_busy || n < 5) begin step; n = n + 1; if (n > 60000) begin $display("load hangs, kind %0d state %0d", kind, r_dbg_state); $finish; end end
		if (want == 0 ? !(d_load_ok && !d_load_fail) : !(d_load_fail && d_load_fail_code == want)) begin
			wrong = wrong + 1;
			if (wrong < 5) $display("WRONG load %0d, kind %0d bit %0d: ok %b fail %b code %0d, wanted %0d", loads, kind, bitn, d_load_ok, d_load_fail, d_load_fail_code, want);
		end
		cnt[kind] = cnt[kind] + 1;
		slot[keep_a] = keep; rom_flip = 0;
		repeat (5) step;
	end
	// A request that rises on the very clock load_busy still trails: ss_ctrl
	// must see it one clock later, with load_busy down for a clock in between, so
	// that AmigaCD.sv sees it rise. The reference takes it at once, so the two
	// part here and only ss_ctrl is watched.
	for (loads = 0; loads < 8; loads = loads + 1) begin
		rst_n = 0; tail = 1; repeat (4) step; rst_n = 1; repeat (4) step;
		keep = slot[1]; slot[1][3:0] = ~slot[1][3:0];
		load_req = 1; step; n = 0;
		while (!dut.load_fall && n < 60000) begin step; n = n + 1; end
		load_req = 1; @(posedge clk); #1;
		if (d_load_busy !== 1'b0) tail_bad = tail_bad + 1;
		@(posedge clk); #1;
		if (d_load_busy !== 1'b1 || d_load_fail !== 1'b0) tail_bad = tail_bad + 1;
		tails = tails + 1; slot[1] = keep; load_req = 0;
	end
	loads = LOADS;
	$display("requests on load_busy's last clock %0d, missed or merged %0d", tails, tail_bad);
	$display("cycles %0d, saves %0d, loads %0d (magic %0d version %0d core %0d length %0d+%0d intact %0d crc %0d payload %0d rom %0d length ok %0d), wrong %0d, output mismatches %0d",
		cyc, saves, loads, cnt[0], cnt[1], cnt[2], cnt[3], cnt[4], cnt[5], cnt[6], cnt[7], cnt[8], cnt[9], wrong, mism);
	n = 0; for (k = 0; k < 10; k = k + 1) if (cnt[k] < 3) n = n + 1;
	if (wrong == 0 && mism == 0 && n == 0 && tail_bad == 0) $display("RUN: PASS"); else $display("RUN: FAIL");
	$finish;
end
endmodule
