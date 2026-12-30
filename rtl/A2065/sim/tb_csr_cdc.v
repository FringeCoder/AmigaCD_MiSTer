// The A2065 regfile's CSR shadow against a crossing with no timing at all: each
// bit of a new mailbox value reaches the regfile at its own moment, up to 30 ns
// apart (routing gives a few; the filter needs less than a clk_sys period, 35 ns). The CPU reads the four CSRs all the time.
// Every word it gets must be one the mailbox published, never older than the
// last one it got, and a value that has stood for five clocks must be the one
// read. The mailbox needs a DDR3 read between two values: 10 clk_ddr at least.
`timescale 1ns/1ps
module tb_csr_cdc;
reg clk = 0; always #17.6 clk = ~clk;
reg rst_n = 0; initial #100 rst_n = 1;
reg  [63:0] pub = 0, at_in = 0;
reg  [1:0]  rd = 0;
reg         as_n = 1, rw = 1;
reg  [23:0] addr = 24'hEA4002;
reg  [15:0] wdat = 0;
wire [15:0] q;
a2065_regfile dut (.clk(clk), .rst_n(rst_n), .cpu_addr(addr), .cpu_rw(rw), .cpu_as_n(as_n), .cpu_ds_n(as_n),
	.cpu_data_in(wdat), .cpu_data_out(q), .regs_nrdy(), .card_base(8'hEA), .card_configured(1'b1),
	.cmd_pending(), .cmd_rap(), .cmd_data(), .cmd_clear(1'b0),
	.csr0_in(at_in[15:0]), .csr1_in(at_in[31:16]), .csr2_in(at_in[47:32]), .csr3_in(at_in[63:48]));

// the last four values published per register, newest first
reg [15:0] h [0:3][0:3];
integer seen [0:3];       // how old a value the last read was allowed to be
integer i, k, reads = 0, bad = 0, stale = 0, torn_in = 0, pubs = 0, hit, run;
time    t_pub = 0;
genvar g;
generate for (g = 0; g < 64; g = g + 1) begin : bits
	always @(pub[g]) at_in[g] <= #($urandom_range(30000) / 1000.0) pub[g];
end endgenerate

initial begin
	for (i = 0; i < 4; i = i + 1) begin seen[i] = 3; for (k = 0; k < 4; k = k + 1) h[i][k] = 0; end
	#1000;
	repeat (40000) begin
		#(88 + $urandom_range(500));
		for (i = 0; i < 4; i = i + 1) begin
			for (k = 3; k > 0; k = k - 1) h[i][k] = h[i][k-1];
			h[i][0] = $urandom;
			if (seen[i] < 3) seen[i] = seen[i] + 1;
		end
		pubs = pubs + 1; t_pub = $time;
		pub = {h[3][0], h[2][0], h[1][0], h[0][0]};
	end
	#1000;
	$display("published %0d, reads %0d, torn at the input %0d, wrong %0d, stale %0d", pubs, reads, torn_in, bad, stale);
	if (bad == 0 && stale == 0 && reads > 50000 && torn_in > 5000) $display("RUN: PASS"); else $display("RUN: FAIL");
	$finish;
end

always @(posedge clk) if (at_in != pub) torn_in = torn_in + 1;

// write RAP, then read RDP a few times
always begin
	@(posedge clk); #1 rd = $urandom; addr = 24'hEA4002; wdat = rd; rw = 0; as_n = 0;
	@(posedge clk); #1 as_n = 1; rw = 1; addr = 24'hEA4000;
	repeat (6) begin
		as_n = 0; @(negedge clk);
		if ($time > 900) begin
			reads = reads + 1; hit = -1;
			for (k = 3; k >= 0; k = k - 1) if (q === h[rd][k]) hit = k;
			if (hit < 0 || hit > seen[rd]) bad = bad + 1;
			else begin
				seen[rd] = hit;
				if (hit != 0 && $time - t_pub > 5 * 36 + 40) stale = stale + 1;
			end
		end
		@(posedge clk); #1;
	end
	as_n = 1;
end
endmodule
