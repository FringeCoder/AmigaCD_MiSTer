// paula_floppy: a virtual (IPF/SCP) floppy must not mix the two disk sides.
//
// The flux FIFO runs ahead of the drive, so on a side change it still holds
// data of the old side, and the block the HPS is sending may be for the old
// side as well. Upstream Minimig-AGA cd7b8c1 (#316) empties the FIFO on a side
// change and takes a block only if its request was for the current track. This
// fork's paula_floppy.v differs from upstream around that code, so this checks
// the merged result. Fails on the version before the sync.
//
// The motor stays off, so the drive itself takes at most one word.

`timescale 1ns/1ps

module tb_floppy_side;
	reg         clk = 0, clk7_en = 0, reset = 1;
	reg  [3:0]  _sel = 4'b1111;
	reg         side = 1'b1;
	reg         ena = 0, strobe = 0;
	reg  [15:0] din = 0;
	wire        io_wait;
	integer     errors = 0;

	always #1 clk = ~clk;
	reg [1:0] phase = 0;
	always @(posedge clk) begin
		phase   <= phase + 2'd1;
		clk7_en <= (phase == 2'd0);
	end

	paula_floppy dut (
		.clk(clk), .clk7_en(clk7_en), .clk7n_en(1'b0), .reset(reset),
		.ntsc(1'b0), .sof(1'b0),
		.enable(1'b0), .reg_address_in(8'h00), .data_in(16'h0000), .data_out(),
		.dmal(), .dmas(),
		._step(1'b1), .direc(1'b0), ._sel(_sel), .side(side), ._motor(1'b1),
		._track0(), ._change(), ._ready(), ._wprot(),
		.index(), .blckint(), .syncint(), .wordsync(1'b0),
		.IO_ENA(ena), .IO_STROBE(strobe), .IO_WAIT(io_wait), .IO_DIN(din), .IO_DOUT(),
		.fdd_led(), .floppy_drives(2'd0), .floppy_none(1'b0), .floppy_no_port(1'b0),
		.floppy_ext_drive(12'd0), .floppy_speed_allowed(1'b0), .floppy_speed(),
		.enable_mister_floppy(1'b0),
		.trackdisp(), .secdisp(), .floppy_fwr(), .floppy_frd(),
		.precomp(2'b00), .USER_IN(7'h7F), .USER_OUT(), .mister_floppy_status()
	);

	task word(input [15:0] w);
		begin
			@(negedge clk); din = w; strobe = 1;
			@(negedge clk); strobe = 0;
			while (io_wait) @(negedge clk);
			repeat (8) @(negedge clk);
		end
	endtask
	task open(input [15:0] cmd);
		begin @(negedge clk); ena = 1; word(cmd); end
	endtask
	task close;
		begin repeat (8) @(negedge clk); ena = 0; repeat (8) @(negedge clk); end
	endtask
	task data(input integer n);
		integer i;
		for (i = 0; i < n; i = i + 1) word(16'h5539);
	endtask
	task check(input ok, input [8*48-1:0] what);
		begin
			if (!ok) errors = errors + 1;
			$display("%s %0s (fifo %0d)", ok ? "ok  " : "FAIL", what, dut.fifo_cnt);
		end
	endtask

	initial begin
		// The head position has no reset; an FPGA powers it up as 0, Icarus as X.
		dut.dsktrack[0] = 7'd0;
		repeat (40) @(negedge clk); reset = 0; repeat (20) @(negedge clk);
		open(16'h1111); close;              // drive 0: disk present, flux image
		open(16'h2001); close;              // with density words (IPF)
		_sel = 4'b1110; repeat (20) @(negedge clk);

		open(16'h0000); data(2); data(8); close;
		check(dut.fifo_cnt >= 7, "a block for this side is buffered");

		side = 0; repeat (20) @(negedge clk);
		check(dut.fifo_empty, "a side change empties the FIFO");

		open(16'h0000); data(2);
		side = 1; repeat (20) @(negedge clk);
		data(8); close;
		check(dut.fifo_empty, "a block for the old side is not taken");

		open(16'h0000); data(2); data(8); close;
		check(dut.fifo_cnt >= 7, "the next block is taken again");

		$display("RUN: %s", errors ? "FAIL" : "PASS");
		$finish;
	end
	initial begin #2000000 $display("RUN: FAIL (timeout)"); $finish; end
endmodule
