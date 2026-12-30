// tb_ss_quiesce_skew.sv
//
// ss_quiesce's `quiet` comes from clk_sys logic that need not have settled on
// the first clk edge after it changes, and both freeze and quiesced are loaded
// from it. On an edge where freeze takes it and quiesced does not, quiesced has
// to follow anyway: before 2026-12-23 it stayed down for as long as the request
// was up, because the block only looked while freeze was low. As in
// ../cachereq/tb_cache_clear_skew.sv, the late sample is put in by hand; the
// frozen ss_quiesce_ref.v must fail it, or the bench is not looking.

`timescale 1ns/1ps

module tb_ss_quiesce_skew;

reg clk = 0;
always #5 clk = ~clk;

reg  rst_n = 0, req = 0, busy = 1;
wire d_frz, d_q, d_to, r_frz, r_q, r_to;

ss_quiesce     dut   (.clk(clk), .rst_n(rst_n), .req(req), .frame_limit(8'd4), .blit_busy(busy), .disk_busy(1'b0),
	.audio_busy(1'b0), .cpu_boundary(1'b1), .frame_tick(1'b0), .freeze(d_frz), .freeze_n(), .quiesced(d_q), .timeout(d_to));
ss_quiesce_ref ref_i (.clk(clk), .rst_n(rst_n), .req(req), .frame_limit(8'd4), .blit_busy(busy), .disk_busy(1'b0),
	.audio_busy(1'b0), .cpu_boundary(1'b1), .frame_tick(1'b0), .freeze(r_frz), .quiesced(r_q), .timeout(r_to));

integer n, d_bad = 0, r_bad = 0;

initial begin
	repeat (3) @(posedge clk);
	#1 rst_n = 1;
	for (n = 0; n < 20; n = n + 1) begin
		#1 req = 1; busy = 1;
		repeat (5) @(posedge clk);
		#1 busy = 0;
		@(posedge clk);
		// every other round, quiesced took the old value on this edge
		#1 if (n & 1) begin dut.quiesced = 0; ref_i.quiesced = 0; end
		repeat (5) @(posedge clk);
		#1 if (!d_frz || !d_q || d_to) d_bad = d_bad + 1;
		if (!r_frz || !r_q || r_to) r_bad = r_bad + 1;
		req = 0;
		repeat (3) @(posedge clk);
	end
	$display("rounds %0d; stuck without quiesced: DUT %0d, reference %0d", n, d_bad, r_bad);
	if (d_bad == 0 && r_bad == 10) $display("RUN: PASS");
	else $display("RUN: FAIL");
	$finish;
end

endmodule
