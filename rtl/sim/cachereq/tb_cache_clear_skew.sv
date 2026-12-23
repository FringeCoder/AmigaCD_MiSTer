// tb_cache_clear_skew.sv
//
// The CACR clear bit reaches cpu_cache_new from the CPU's clock, and on the
// first clk edge after it changes its logic may not have settled: each register
// that looks at it takes the old value or the new one, whichever its own wires
// make of it. An RTL simulation gives all of them the same value, so the loss
// this looks for cannot show in the other benches, nor in a timing report that
// allows the path two clocks.
//
// So the late samples are put in by hand. On every clock where the bit
// differs from the clock before, each register fed by it is given, by a coin
// toss, what it would have loaded from the old value:
//   the DUT   cc_clr_s, the only register that looks at the bit
//   the REF   cc_clr_d and cc_clr, each with its own toss, as before 2026-12-23
// Every rise of the bit must start a clear (SDR_SM_INIT0). The DUT may not lose
// one; the reference has to lose some, or this bench is not looking.
//
// Found while looking for why e600e63 seed 4 hangs at boot. It is NOT the cause:
// the 68030's cache enable is forced on (cacr_m in cpu_wrapper.v), so writes
// update cached lines and a lost clear leaves nothing stale. 261,000 rounds of
// write, clear and read back on that very build found no stale read.

`timescale 1ns/1ps

module tb_cache_clear_skew;

reg clk = 0;
always #5 clk = ~clk;

reg rst = 1;
reg clr = 0;

cpu_cache_new #(.LINE_TAKE(0)) dut (
	.clk(clk), .rst(rst), .cpu_cache_ctrl({clr, 3'b001}), .ext_clear(1'b0), .dcache_sw_en(1'b1),
	.cache_inhibit(1'b0), .cpu_cs(1'b0), .cpu_adr(28'd0), .cpu_bs(2'b11),
	.cpu_we(1'b0), .cpu_ir(1'b0), .cpu_dr(1'b0), .cpu_dat_w(16'd0),
	.cpu_dat_r(), .cpu_ack(), .wb_en(), .cpu_idle(),
	.sdr_dat_r(16'd0), .sdr_read_req(), .sdr_read_ack(1'b0),
	.snoop_act(1'b0), .snoop_adr(28'd0), .snoop_dat_w(16'd0), .snoop_bs(2'b11),
	.buf_ok(1'b0), .buf_dat(64'd0), .buf_take(),
	.cpu_long(1'b0), .cpu_dat_w_lo(16'd0), .cpu_dat_hi(), .cpu_ack_l());

cpu_cache_new_ref #(.LINE_TAKE(0)) ref_i (
	.clk(clk), .rst(rst), .cpu_cache_ctrl({clr, 3'b001}), .ext_clear(1'b0), .dcache_sw_en(1'b1),
	.cache_inhibit(1'b0), .cpu_cs(1'b0), .cpu_adr(28'd0), .cpu_bs(2'b11),
	.cpu_we(1'b0), .cpu_ir(1'b0), .cpu_dr(1'b0), .cpu_dat_w(16'd0),
	.cpu_dat_r(), .cpu_ack(), .wb_en(), .cpu_idle(),
	.sdr_dat_r(16'd0), .sdr_read_req(), .sdr_read_ack(1'b0),
	.snoop_act(1'b0), .snoop_adr(28'd0), .snoop_dat_w(16'd0), .snoop_bs(2'b11),
	.buf_ok(1'b0), .buf_dat(64'd0), .buf_take(),
	.cpu_long(1'b0), .cpu_dat_w_lo(16'd0), .cpu_dat_hi(), .cpu_ack_l());

integer seed = 3;
integer n = 0, d_lost = 0, r_lost = 0, d_late = 0, i;
reg     d_seen, r_seen, prev, td, tc;

// one clk edge with the bit already at its new value
task edge_with_skew;
	begin
		@(posedge clk);
		#1;
		if (clr !== prev) begin
			td = $urandom(seed); tc = $urandom(seed);
			if ($urandom(seed) & 1) begin dut.cc_clr_s = prev; d_late = d_late + 1; end
			if (td)       ref_i.cc_clr_d = prev;
			if (clr & tc) ref_i.cc_clr   = 1'b0;   // a rise taken as "still low"
			prev = clr;
		end
		if (dut.sdr_sm_state   == 4'd0) d_seen = 1;
		if (ref_i.sdr_sm_state == 4'd0) r_seen = 1;
	end
endtask

initial begin
	prev = 0;
	repeat (4) @(posedge clk);
	#1 rst = 0;
	repeat (700) @(posedge clk);
	for (n = 0; n < 400; n = n + 1) begin
		d_seen = 0; r_seen = 0;
		// TG68K holds the 68030's pulse 31 clk_sys, 124 of these clocks
		#1 clr = 1;
		for (i = 0; i < 124; i = i + 1) edge_with_skew;
		#1 clr = 0;
		for (i = 0; i < 300; i = i + 1) edge_with_skew;
		if (!d_seen) d_lost = d_lost + 1;
		if (!r_seen) r_lost = r_lost + 1;
	end
	$display("clears: %0d; late samples in the DUT: %0d; lost: DUT %0d, reference %0d", n, d_late, d_lost, r_lost);
	if (d_lost == 0 && r_lost > 0 && d_late > 100) $display("RUN: PASS");
	else $display("RUN: FAIL");
	$finish;
end

endmodule
