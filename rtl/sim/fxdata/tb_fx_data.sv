// tb_fx_data.sv
//
// The fx68k takes its read data two clk_114 periods or more after the RAM
// controller loaded it, whatever clk_114 edge that was. AmigaCD.sdc times
// cpu_dat_r into the fx68k's Irc and dbin as a two-clock path on the strength
// of this.
//
// Why it holds: rDtack samples DTACK on enPhi2, and the word a bus cycle keeps
// is captured on the enPhi2 after the one that saw DTACK low, a whole CPU clock
// (16 clk_114) later. Irc and dbin also capture on the enPhi2s before that,
// while the cycle waits, and those can catch the data the moment it changes;
// each is overwritten before anything reads it.
//
// So two real fx68k run the same random code from the same RAM. The RAM port
// is AmigaCD.sv's: ram_cs registered on clk_114, an ack that rises on a random
// clk_114 edge with the data loaded on that same edge (what rtl/sim/rdgate
// proves of both real controllers), and falls with the select. The second CPU
// is given garbage while the data is younger than AGE clk_114. If either
// ever used a word that young, their pins would part. Memory is random, so the
// code is every instruction, exception and addressing error the decoder
// has; random interrupts end STOPs, and a new seed and reset every so often
// gets out of a double fault.
//
// AGE=2 must pass, with garbage really captured (n_young). AGE=20 is the
// control: longer than the CPU clock, so it must fail.
`timescale 1ns/1ps
module tb_fx_data #(parameter AGE = 2, parameter SEED = 1, parameter integer RUNS = 40) ();

reg clk_114 = 0, clk_sys = 0;
initial forever begin
	#4 clk_114 = 1; clk_sys = 1;
	#4 clk_114 = 0; #4 clk_114 = 1; #4 clk_114 = 0; clk_sys = 0;
	#4 clk_114 = 1; #4 clk_114 = 0; #4 clk_114 = 1; #4 clk_114 = 0;
end

// AmigaCD.sv's CPU phases, clk_114
reg        rst = 1;
reg  [3:0] div = 0;
reg        ph1 = 0, ph2 = 0;
always @(posedge clk_114) begin
	div <= div + 1'd1;
	if (rst) begin ph1 <= 0; ph2 <= 0; end
	else if (div[1] & ~div[0]) begin
		ph1 <= 0; ph2 <= 0;
		case (div[3:2])
			0: ph2 <= 1;
			2: ph1 <= 1;
			default: ;
		endcase
	end
end

wire        as_a, uds_a, lds_a, rw_a, as_b, uds_b, lds_b, rw_b;
wire  [2:0] fc_a, fc_b;
wire [23:1] a_a, a_b;
wire [15:0] do_a, do_b;
reg   [2:0] ipl = 3'b111;
reg         ack = 0;
reg  [15:0] q = 0;
integer     age = 100;
wire        iack  = &fc_a;
wire        sel   = ~as_a & ~(uds_a & lds_a) & ~iack;
wire        dtack = sel ? ~ack : 1'b1;
wire [15:0] q_b   = (age < AGE) ? ~q ^ 16'h1248 : q;

fx68k cpu_a (.clk(clk_sys), .HALTn(1'b1), .extReset(rst), .pwrUp(rst), .enPhi1(ph1), .enPhi2(ph2),
	.eRWn(rw_a), .ASn(as_a), .LDSn(lds_a), .UDSn(uds_a), .E(), .VMAn(), .FC0(fc_a[0]), .FC1(fc_a[1]), .FC2(fc_a[2]),
	.BGn(), .oRESETn(), .oHALTEDn(), .DTACKn(dtack), .VPAn(~&fc_a), .BERRn(1'b1), .BRn(1'b1), .BGACKn(1'b1),
	.IPL0n(ipl[0]), .IPL1n(ipl[1]), .IPL2n(ipl[2]), .iEdb(q), .oEdb(do_a), .eab(a_a));
fx68k cpu_b (.clk(clk_sys), .HALTn(1'b1), .extReset(rst), .pwrUp(rst), .enPhi1(ph1), .enPhi2(ph2),
	.eRWn(rw_b), .ASn(as_b), .LDSn(lds_b), .UDSn(uds_b), .E(), .VMAn(), .FC0(fc_b[0]), .FC1(fc_b[1]), .FC2(fc_b[2]),
	.BGn(), .oRESETn(), .oHALTEDn(), .DTACKn(dtack), .VPAn(~&fc_b), .BERRn(1'b1), .BRn(1'b1), .BGACKn(1'b1),
	.IPL0n(ipl[0]), .IPL1n(ipl[1]), .IPL2n(ipl[2]), .iEdb(q_b), .oEdb(do_b), .eab(a_b));

// ---- RAM port ----
reg [15:0] mem [0:32767];
reg        ram_cs = 0, served = 0;
integer    lat = 0;

always @(posedge clk_114) begin
	ram_cs <= sel;
	if (age < 1000) age <= age + 1;
	if (!ram_cs) begin
		ack <= 0; served <= 0;
		// mostly quick, now and then many CPU clocks
		lat <= ($urandom % 8 == 0) ? $urandom % 80 : $urandom % 20;
	end
	else if (!served) begin
		if (lat != 0) lat <= lat - 1;
		else begin
			ack <= 1; served <= 1;
			if (rw_a) begin q <= mem[a_a[15:1]]; age <= 0; end
			else begin
				if (!uds_a) mem[a_a[15:1]][15:8] <= do_a[15:8];
				if (!lds_a) mem[a_a[15:1]][7:0]  <= do_a[7:0];
			end
		end
	end
end

// ---- checks, on every clk_sys edge ----
integer mism = 0, n_cyc = 0, n_young = 0, n_iack = 0, n_wr = 0, n_rd = 0, n_rmw = 0, n_late = 0;
reg as_q = 1, ds_q = 1, wr_in = 0, rd_in = 0;
wire cap = ph2 & (cpu_b.excUnit.dataIo.xToIrc | cpu_b.excUnit.dataIo.xToDbin);
always @(posedge clk_sys) if (!rst) begin
	if ({as_a, uds_a, lds_a, rw_a, fc_a, a_a, do_a} !== {as_b, uds_b, lds_b, rw_b, fc_b, a_b, do_b}) mism <= mism + 1;
	if (cap && sel && age < AGE) n_young <= n_young + 1;
	if (cap && sel && ack && age >= AGE) n_late <= n_late + 1;
	as_q <= as_a; ds_q <= uds_a & lds_a;
	if (as_q & ~as_a) begin n_cyc <= n_cyc + 1; if (iack) n_iack <= n_iack + 1; rd_in <= 0; end
	if (ds_q & ~(uds_a & lds_a)) begin
		if (rw_a) begin n_rd <= n_rd + 1; rd_in <= 1; end
		else begin n_wr <= n_wr + 1; if (rd_in) n_rmw <= n_rmw + 1; end
	end
	if ($urandom % 2000 == 0) ipl <= $urandom;
	else if (iack) ipl <= 3'b111;
end

integer r, i;
initial begin
	for (r = 0; r < RUNS; r = r + 1) begin
		rst = 1;
		for (i = 0; i < 32768; i = i + 1) mem[i] = $urandom;
		// vectors: even addresses; a stack that is even
		for (i = 0; i < 256; i = i + 2) begin mem[i] = 0; mem[i+1] = mem[i+1] & 16'hFFFE; end
		// a good share of TAS (An), the one read-modify-write cycle
		for (i = 256; i < 32768; i = i + 1) if ($urandom % 40 == 0) mem[i] = 16'h4AD0 | ($urandom % 8);
		repeat (200) @(posedge clk_114);
		rst = 0;
		repeat (400000) @(posedge clk_114);
	end
	$display("AGE=%0d seed %0d: %0d bus cycles (%0d reads, %0d writes, %0d read-modify-write, %0d interrupt acks), %0d captures of garbage, %0d of settled data, %0d mismatches",
		AGE, SEED, n_cyc, n_rd, n_wr, n_rmw, n_iack, n_young, n_late, mism);
	if (mism == 0 && n_young > 0 && n_late > 0 && n_rmw > 0 && n_iack > 0 && n_wr > 0) $display("RUN: PASS");
	else $display("RUN: FAIL");
	$finish;
end
endmodule
