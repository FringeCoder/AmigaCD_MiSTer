//--------------------------------------------------------------------------//
//--------------------------------------------------------------------------//
//                                                                          //
// Copyright (c) 2009-2011 Tobias Gubener                                   //
// Copyright (c) 2017-2019 Alexey Melnikov                                  //
// Subdesign fAMpIGA by TobiFlex                                            //
//                                                                          //
// This is the cpu wrapper to generate 68K Bus signals                      //
// and configure Zorro cards                                                //
//                                                                          //
// This source file is free software: you can redistribute it and/or modify //
// it under the terms of the GNU General Public License as published        //
// by the Free Software Foundation, either version 3 of the License, or     //
// (at your option) any later version.                                      //
//                                                                          //
// This source file is distributed in the hope that it will be useful,      //
// but WITHOUT ANY WARRANTY; without even the implied warranty of           //
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the            //
// GNU General Public License for more details.                             //
//                                                                          //
// You should have received a copy of the GNU General Public License        //
// along with this program.  If not, see <http://www.gnu.org/licenses/>.    //
//                                                                          //
//--------------------------------------------------------------------------//
//--------------------------------------------------------------------------//

module cpu_wrapper
(
	input             reset,
	output reg        reset_out,

	input             clk,
	input             ph1,
	input             ph2,

	input       [4:0] cpucfg,
	input             ntsc,
	input       [2:0] fastramcfg,
	input       [2:0] cachecfg,
	input             bootrom,

	// Park request. While high the CPU is allowed to finish whatever bus
	// cycle it is in and is then held at the next busstate == 1 boundary --
	// the same "no memaccess" point ss_quiesce calls cpu_boundary. It has to
	// be a request that lands *before* the freeze rather than a consequence
	// of it: ss_serdes samples the whole state vector on the single cycle
	// ss_ctrl asserts save_start, one clock after quiesced, and the register
	// file has only one read port, so the sixteen-cycle sweep that fills
	// ss_cpu_d0..a7 must already have finished by then. Driven from
	// ss_ctrl's save_busy, which rises the moment a save is requested and
	// stays high until it completes, so this also holds the CPU for the
	// whole dump. AmigaCD.sv ORs load_busy and the restore fan-out's busy
	// into it as well, so the same park covers a restore -- including the
	// window in which the fan-out is writing the register file, which must
	// not overlap the CPU executing again.
	input             ss_arm,

	// Save state export. Read-only view of the TG68K architectural
	// registers, valid while the CPU is parked by ss_arm.
	input       [3:0] ss_reg_index,
	output     [31:0] ss_reg_data,
	// ss_pc is TG68_PC, the FETCH pointer: mid-instruction it points at an
	// operand word, so it is not what a savestate should record. ss_exe_pc is
	// the architectural PC -- the address of the instruction being executed --
	// and ss_at_boundary says when the CPU is sitting on one having executed
	// none of it. ss_pc is still exported because the diagnostics sample it.
	output     [31:0] ss_pc,
	output     [31:0] ss_exe_pc,
	output            ss_at_boundary,
	output      [9:0] ss_trap_vector,
	output            ss_trap_active,
	// High when no CPU bus cycle is outstanding -- either the CPU is not
	// asking for one or the memory has answered. Parking at ~cpu_req used to
	// give this for free; parking at an instruction boundary does not, and the
	// freeze must not be taken with a cache fill half done, because it hands
	// the SDRAM CPU port to ss_dma. AmigaCD.sv latches this into cpu_boundary.
	output            ss_bus_settled,
	output     [15:0] ss_sr,
	output     [31:0] ss_usp,
	output            ss_mstack_used,  // TG68K: master stack used since reset
	output            ss_halted,       // TG68K: halted on a double address error
	output     [31:0] ss_vbr,
	output      [3:0] ss_cacr,
	output      [2:0] ss_sfc,          // TG68K SFC/DFC (68010+), for MOVES
	output      [2:0] ss_dfc,
	output      [6:0] ss_cacr_hi,      // TG68K: CACR's other bits, see the kernel port
	output     [31:0] ss_mmu_tc,       // TG68K: the 68030's MMU registers
	output     [31:0] ss_mmu_tt0,
	output     [31:0] ss_mmu_tt1,
	output     [63:0] ss_mmu_crp,
	output     [63:0] ss_mmu_srp,
	output     [15:0] ss_mmu_sr,

	// Save state restore. Write side of the same TG68K architectural
	// registers, taken on the CPU clock while the core is parked by ss_arm.
	// Inside the kernel these writes deliberately bypass the CPU clock
	// enable, which is held low for the whole restore window (see
	// ss_cpu_hold below). ss_wr_index follows the export mapping:
	// 0-7 = D0-D7, 8-15 = A0-A7. ss_wr_data carries SR in [15:0].
	input       [3:0] ss_wr_index,
	input      [31:0] ss_wr_data,
	input             ss_wr_en,
	input             ss_pc_wr,
	input             ss_sr_wr,
	input             ss_usp_wr,
	// VBR and CACR are exported above (from vbr_p / cacr_p) and are part of
	// the state vector, so they need a write side as well. Both take their
	// data from ss_wr_data; CACR uses [3:0], which is all the vector carries.
	input             ss_vbr_wr,
	input             ss_cacr_wr,
	// The MMU registers, index in ss_wr_index[2:0]; staged in the kernel and
	// applied on ss_resume (see the ss_mmu_wr port there).
	input             ss_mmu_wr,
	// Sequencer re-seed, pulsed once after the writes above and before the
	// hold is released. The architectural registers on their own are not a
	// restore -- see the ss_resume comment in TG68KdotC_Kernel.vhd.
	input             ss_resume,

	output reg [23:1] chip_addr,
	input      [15:0] chip_dout,
	output reg [15:0] chip_din,
	output reg        chip_as,
	output reg        chip_uds,
	output reg        chip_lds,
	output reg        chip_rw,
	input             chip_dtack,
	input       [2:0] chip_ipl,
	input             chip32_en,
	output reg        chip_long,
	output reg [15:0] chip_din2,
	input      [15:0] chip_dout2,

	input      [15:0] fastchip_dout,
	output reg        fastchip_sel,
	output            fastchip_lds,
	output            fastchip_uds,
	output            fastchip_rnw,
	output reg        fastchip_lw,
	input             fastchip_selack,
	input             fastchip_ready,

	output            ramsel,
	output     [28:1] ramaddr,
	output     [15:0] ramdin,
	input      [15:0] ramdout,
	input             ramready,       // the TG68K's (cpu_rdgate: registered terms)
	input             ramready_fx,    // the fx68k's, raw: its DTACK only
	output            ramlds,
	output            ramuds,
	output            ramshared,

	output            toccata_ena,
	output reg  [7:0] toccata_base,

	output            a2065_ena,
	output reg  [7:0] a2065_base,

	// The CD32 FMV board (rtl/fmv, FringeCoder/AmigaCD docs/fmv-contract.md).
	// Present when status[64] is on and Main has raised ALIVE, sampled at
	// reset. It goes first in the chain, so it is given $200000, the base its
	// ROM expects. Its autoconfig nibbles come from the ROM image Main loaded.
	input             fmv_present,
	input       [3:0] fmv_nib,
	output      [5:0] fmv_nib_addr,
	output            fmv_ena,
	output reg  [7:0] fmv_base,

	// CDTV mode. When 1, the CDTV DMAC card joins the autoconfig chain
	// ahead of Toccata/Z2 fastram with the WinUAE-canonical ROM bytes
	// from cdtv.cpp cdtv_init.
	input             cdtv_mode,

	// A CD32 has no Zorro slots: when 1, Toccata and the A2065 are left out
	// of the autoconfig chain. The FMV cartridge and fast RAM are unaffected.
	input             no_zorro,

	input             ar_on,         // the Action Replay is fitted ($A80000-$AFFFFF through the chip bus)
	output reg        ar_fetch = 0,  // an instruction fetch outside $A80000-$AFFFFF (one clock)

	// CDTV bridge data path. After autoconfig at $E80000, the BIOS talks
	// to the bridge at $E90000-$E9FFFF (DMAC/TPI/CR-511) and $DC8000-
	// $DCFFFF (NVRAM). Both windows are decoded in gary.v (sel_cdtv +
	// sel_cdtv_nvram) and the bridge / NVRAM module drive cdtv_din +
	// cdtv_selack to short-circuit cpu_din the same cycle — no DTACK wait,
	// the same pattern as fastchip_selack / fastchip_dout.
	input      [15:0] cdtv_din,
	input             cdtv_selack,

	// Autoconfig-assigned base for the CDTV bridge window. gary.v decodes
	// $xx0000 from this instead of the hard-wired $E9.
	output reg  [7:0] cdtv_base,


	output reg  [1:0] cpustate,
	output reg  [3:0] cacr,
	output reg [31:0] nmi_addr,

	// AC-config state exported for chipdma_arb's memory_router
	// instance. Same registers that drive cpu_wrapper's own decode at
	// lines 553-625; routing the bridge DMA through the same view keeps
	// CPU and DMA in lockstep on which Zorro window is live.
	output            z2ram_ena_out,
	output      [4:0] z3ram_base0_out,
	output            z3ram_ena0_out,
	output      [3:0] z3ram_base1_out,
	output            z3ram_ena1_out,

	// The RTG Zorro III board's register window, board+$800000..+$80FFFF,
	// for fastchip (upstream Minimig-AGA 3ea7f0e).
	output            rtg_reg_sel,

	output            ramlong1,
	output     [15:0] ramdin_lo,
	input      [15:0] ramdout_hi,
	input             ramready_l,

	// Always 1 since upstream 26eb46a: the data cache is on where the CPU has
	// one. Kept as a port so the cache keeps its gate.
	output            dcache_sw_en,

	// MEASUREMENT ONLY (ARM-CPU plan, step 2): a 68k on the ARM, through
	// armcpu_bridge. While px_own is high the fx68k is held in reset and
	// proxy68k drives its pins; only the 68000 path (cpucfg[1:0] == 0) has
	// the mux, and the bridge only raises px_own with that CPU selected.
	input             px_own,
	input             px_fast,
	input             px_fastw,
	input             px_reset,       // the ARM's RESET instruction (armcpu_bridge)
	input             px_tgl,
	input             px_rw,
	input      [23:1] px_addr,
	input             px_uds_n,
	input             px_lds_n,
	input      [15:0] px_wdata,
	output            px_ack_tgl,
	output     [15:0] px_rdata
);

assign dcache_sw_en = 1'b1;

assign z2ram_ena_out   = z2ram_ena;
assign z3ram_base0_out = z3ram_base0;
assign z3ram_ena0_out  = z3ram_ena0;
assign z3ram_base1_out = z3ram_base1;
assign z3ram_ena1_out  = z3ram_ena1;

wire        ec020      = (cpucfg[1:0] == 2'b11) & cpucfg[2];
wire        ec030      = (cpucfg[1:0] == 2'b10) & cpucfg[2];
// The CPUs with a 32-bit bus: the ones offered Zorro III boards.
wire        z3cpu      = cpucfg[1] & ~ec020;
wire [31:0] cpu_addr_m = ec020 ? {8'd0, cpu_addr_p[23:0]} : cpu_addr_p;

wire   ramsel_i     = cpu_req & ~sel_nmi_vector & (sel_zram | sel_chipram | sel_kickram | sel_dd | sel_rtg);
assign ramsel       = ramsel_i & ~req_gate;
assign ramshared    = sel_dd;

// NMI
always @(posedge clk) nmi_addr <= vbr + 32'h7c;
reg [31:0] nmi_addr2;
always @(posedge clk) nmi_addr2 <= vbr + 32'h7e;

// Address decode + ramaddr remap factored into shared module so chipdma_arb
// can apply the same authenticity bridge for Akiko/CDTV DMA.
wire sel_chipram;
wire sel_kickram;
wire sel_kicklower;
wire sel_z2ram;
wire sel_z3ram0;
wire sel_z3ram1;
wire sel_zram;
wire sel_dd;
wire sel_rtg;

// The RTG board (upstream Minimig-AGA 3ea7f0e): one 16 MB Zorro III board,
// manufacturer $139C product $30, as the Maximig core presents it. The
// framebuffer is its lower 8 MB (memory_router) and the registers a 64 KB
// window at +$800000 (fastchip). The fixed $B80100/$02000000 decode stays
// beside it, so a MiSTer.card older than 0.2 keeps working.
reg         rtg_ena;
reg   [7:0] rtg_base;
assign rtg_reg_sel = rtg_ena & (cpu_addr_m[31:24] == rtg_base) & cpu_addr_m[23] & ~|cpu_addr_m[22:16];

memory_router u_memory_router
(
	.cpu_addr      (cpu_addr      ),
	.cchip         (cchip         ),
	.ckick         (ckick         ),
	.wr            (wr            ),
	.bootrom       (bootrom       ),
	.cdtv_mode     (cdtv_mode     ),
	.ar_on         (ar_on         ),
	.z2ram_ena     (z2ram_ena     ),
	.z3ram_base0   (z3ram_base0   ),
	.z3ram_ena0    (z3ram_ena0    ),
	.z3ram_base1   (z3ram_base1   ),
	.z3ram_ena1    (z3ram_ena1    ),
	.rtg_ena       (rtg_ena       ),
	.rtg_base      ({rtg_base, 1'b0}),
	.sel_chipram   (sel_chipram   ),
	.sel_kickram   (sel_kickram   ),
	.sel_kicklower (sel_kicklower ),
	.sel_z2ram     (sel_z2ram     ),
	.sel_z3ram0    (sel_z3ram0    ),
	.sel_z3ram1    (sel_z3ram1    ),
	.sel_zram      (sel_zram      ),
	.sel_dd        (sel_dd        ),
	.sel_rtg       (sel_rtg       ),
	.ramaddr       (ramaddr       ),
	.zram_sel      (              )  // unused at CPU side; AmigaCD.sv recomputes per port
);


// we route everything hrtmon related through cart.v (needs a couple of signals to
// decide what to do, would not be good style to replicate that here).
wire sel_nmi_vector = ((cpu_addr[31:1] == nmi_addr[31:1]) || (cpu_addr[31:1] == nmi_addr2[31:1])) && (cpustate == 2);

wire [15:0] ramdat;

assign ramlds = sel_rtg ? uds_in : lds_in;
assign ramuds = sel_rtg ? lds_in : uds_in;
assign ramdin = sel_rtg ? {cpu_dout[7:0],cpu_dout[15:8]} : cpu_dout;
assign ramdat = sel_rtg ? {ramdout[7:0], ramdout[15:8]}  : ramdout;

assign fastchip_lds = lds_in | req_gate;
assign fastchip_uds = uds_in | req_gate;
assign fastchip_rnw = wr;

reg  [31:0] cpu_addr;
reg  [15:0] cpu_dout;
// CDTV bridge slots in alongside fastchip in the cpu_din mux. Spec section 1:
// $E90000-$E9FFFF (DMAC/TPI/CR-511) + $DC8000-$DCFFFF (NVRAM) live on the
// chip bus, but the bridge fires cdtv_selack the same cycle as sel so the
// CPU does not wait on chip-bus DTACK — same short-circuit as fastchip uses.
wire [15:0] cpu_din = ramsel_i ? ramdat :
                      fastchip_selack ? fastchip_dout :
                      cdtv_selack ? cdtv_din :
                      {sel_autoconfig ? autocfg_data : chip_data[15:12], chip_data[11:0]};
reg         wr;
reg         uds_in;
reg         lds_in;
reg  [15:0] chip_data;
reg  [31:0] vbr;

// Akiko for the ARM CPU's proxy: see px_akiko below. Declared here, ahead of
// the CPU mux that uses them.
wire        px_akiko;
wire        px_fc_sel;
reg         px_fc_done;
reg  [15:0] px_fc_data;

always @* begin
	if(cpucfg[1:0]) begin
		cpu_dout     = cpu_dout_p;
		cpu_addr     = cpu_addr_m;
		cpustate     = cpustate_p;
		cacr         = cacr_m;
		vbr          = vbr_p;
		wr           = wr_p;
		uds_in       = uds_p;
		lds_in       = lds_p;
		reset_out    = reset_out_p;
		chip_as      = c_as;
		chip_rw      = c_rw;
		chip_uds     = c_uds;
		chip_lds     = c_lds;
		// if_x: an FMV ROM fill reads the word asked for first (below), so
		// its first address is the CPU's own and nothing moves as AS falls.
		chip_addr    = ((c_long | w32_fl) & ~c_rw) ? {w32_adr, 1'b0} : if_go ? {if_a, if_lo ^ if_x} : cpu_addr_m[23:1];
		chip_din     = ((c_long | w32_fl) & ~c_rw) ? w32_hi : cpu_dout_p;
		chip_long    = c_long;
		chip_din2    = cpu_dout_p;
		chip_data    = chipdout_i;
		fastchip_sel = cpu_req & (!cpu_addr_m[31:24] | rtg_reg_sel) & ~req_gate;
		fastchip_lw  = longword;
	end
	else begin
		cpu_dout     = cpu_dout_x;
		cpu_addr     = {cpu_addr_x,1'b0};
		cpustate     = as_x ? 2'b01 : ~{wr_x,wr_x};
		cacr         = 1;
		vbr          = 0;
		wr           = wr_x;
		uds_in       = uds_x;
		lds_in       = lds_x;
		reset_out    = reset_out_x;
		chip_as      = ramsel | as_x | px_akiko;
		chip_rw      = wr_x;
		chip_uds     = uds_x;
		chip_lds     = lds_x;
		chip_addr    = cpu_addr_x[23:1];
		chip_din     = cpu_dout_x;
		chip_long    = 0;
		chip_din2    = 0;
		chip_data    = chip_dout;
		fastchip_sel = px_fc_sel;
		fastchip_lw  = 0;
	end
end

wire [15:0] cpu_dout_p;
wire [31:0] cpu_addr_p;
wire  [1:0] cpustate_p;
wire  [3:0] cacr_p;
wire  [3:0] cacr_m = {cacr_p[3:1], cacr_p[0] | ec020 | (cpucfg[1:0] == 2'b10)};
wire [31:0] vbr_p;
wire        wr_p;
wire        uds_p;
wire        lds_p;
wire        reset_out_p;
wire        longword;
wire        opc_start;
wire [15:0] opc_out;
wire        opc_cond;
wire [15:0] opc_snd;
wire        opc_dbx;
wire [13:0] cacr_x;
wire        mmu_busy;
wire        s21_en;
wire        long_cand;
wire [15:0] cpu_dout_lo_p;
wire        long_ack;
wire        skipfetch;
wire  [2:0] fc_p;
wire        cacr_wr;
wire  [5:0] caar;

TG68KdotC_Kernel
#(
	.sr_read(2),        // 0=>user,   1=>privileged,    2=>switchable with CPU(0)
	.vbr_stackframe(2), // 0=>no,     1=>yes/extended,  2=>switchable with CPU(0)
	.extaddr_mode(2),   // 0=>no,     1=>yes,           2=>switchable with CPU(1)
	.mul_mode(2),       // 0=>16Bit,  1=>32Bit,         2=>switchable with CPU(1),  3=>no MUL,
	.div_mode(2),       // 0=>16Bit,  1=>32Bit,         2=>switchable with CPU(1),  3=>no DIV,
	.bitfield(2)        // 0=>no,     1=>yes,           2=>switchable with CPU(1)
)
cpu_inst_p
(
  .clk(clk),
  .nreset(reset),
  .clkena_in(clkena_p_throttled),
  .data_in(cpu_din),
  .ipl(cpu_ipl),
  .ipl_autovector(1),
  .regin_out(),
  .addr_out(cpu_addr_p),
  .data_write(cpu_dout_p),
  .nwr(wr_p),
  .nuds(uds_p),
  .nlds(lds_p),
  .nresetout(reset_out_p),
  .longword(longword),
  .s21_en(s21_en),
  .long_cand(long_cand),
  .long_ack(long_ack),
  .data_in_hi(ramdout_hi),
  .data_write_lo(cpu_dout_lo_p),
  
  .cpu({cpucfg[1], cpucfg[1] | cpucfg[0]}),
  .cpu030(cpu030),
  .ec030(ec030),
  .opc_start(opc_start),
  .opc_out(opc_out),
  .opc_cond(opc_cond),
  .opc_snd(opc_snd),
  .opc_dbx(opc_dbx),
  .opc_cacr(cacr_x),
  .opc_cacr_wr(cacr_wr),
  .opc_caar(caar),
  .fc(fc_p),
  .mmu_busy(mmu_busy),
  .skipfetch(skipfetch),
  .busstate(cpustate_p),		// 0: fetch code, 1: no memaccess, 2: read data, 3: write data
  .cacr_out(cacr_p),
  // The D-cache software toggle is gone since upstream 26eb46a.
  .d_cache_out(),
  .vbr_out(vbr_p),

  .ss_reg_index(ss_reg_index),
  .ss_reg_data(ss_reg_data),
  .ss_pc(ss_pc),
  .ss_exe_pc(ss_exe_pc),
  .ss_at_boundary(ss_at_boundary),
  .ss_trap_vector(ss_trap_vector),
  .ss_trap_active(ss_trap_active),
  .ss_sr(ss_sr),
  .ss_usp(ss_usp),
  .ss_mstack_used(ss_mstack_used),
  .ss_halted(ss_halted),
  .ss_sfc(ss_sfc),
  .ss_dfc(ss_dfc),
  .ss_cacr_hi(ss_cacr_hi),
  .ss_mmu_tc(ss_mmu_tc),
  .ss_mmu_tt0(ss_mmu_tt0),
  .ss_mmu_tt1(ss_mmu_tt1),
  .ss_mmu_crp(ss_mmu_crp),
  .ss_mmu_srp(ss_mmu_srp),
  .ss_mmu_sr(ss_mmu_sr),

  // Restore path -- TG68K only. fx68k has no equivalent write port and is
  // locked out of the savestate path in AmigaCD.sv.
  .ss_wr_index(ss_wr_index),
  .ss_wr_data(ss_wr_data),
  .ss_wr_en(ss_wr_en),
  .ss_pc_wr(ss_pc_wr),
  .ss_sr_wr(ss_sr_wr),
  .ss_usp_wr(ss_usp_wr),
  .ss_vbr_wr(ss_vbr_wr),
  .ss_cacr_wr(ss_cacr_wr),
  .ss_mmu_wr(ss_mmu_wr),
  .ss_resume(ss_resume)
);

// VBR and CACR are already brought out of the kernel for the memory map, so
// the savestate view reuses them rather than adding ports.
assign ss_vbr  = vbr_p;
assign ss_cacr = cacr_p;

wire [15:0] cpu_dout_o;
wire [23:1] cpu_addr_o;
wire  [2:0] fc_o;
wire        wr_o;
wire        as_o;
wire        uds_o;
wire        lds_o;
wire        reset_out_o;

// The 68000's pins, from the fx68k or, while the ARM owns the bus, from the
// proxy (MEASUREMENT ONLY, see proxy68k.v).
// px_own and px_fast come from the bridge's clock (clk_100m), asynchronous
// to this one
reg px_own_m, px_own_s, px_fast_m, px_fast_s, px_fastw_m, px_fastw_s, px_reset_m, px_reset_s;
always @(posedge clk) begin
	{px_reset_s, px_reset_m} <= {px_reset_m, px_reset};
	{px_own_s, px_own_m}     <= {px_own_m, px_own};
	{px_fast_s, px_fast_m}   <= {px_fast_m, px_fast};
	{px_fastw_s, px_fastw_m} <= {px_fastw_m, px_fastw};
end

// Which reads the SDRAM CPU port answers once turbo chip/kick is on (below):
// the same decode as u_memory_router, on the request's held address, so the
// proxy knows before it starts a cycle whether it can skip the 68000 phases.
wire px_sel_chip, px_sel_kick, px_sel_zram, px_sel_dd, px_sel_rtg;
memory_router u_px_router
(
	.cpu_addr      ({8'd0, px_addr, 1'b0}),
	.cchip         (1'b1          ),
	.ckick         (1'b1          ),
	.wr            (1'b1          ),
	.bootrom       (bootrom       ),
	.cdtv_mode     (cdtv_mode     ),
	.z2ram_ena     (z2ram_ena     ),
	.z3ram_base0   (z3ram_base0   ),
	.z3ram_ena0    (z3ram_ena0    ),
	.z3ram_base1   (z3ram_base1   ),
	.z3ram_ena1    (z3ram_ena1    ),
	// 24-bit: the proxy cannot reach Zorro III space, and it only runs
	// with the 68000 selected, which is never offered the board.
	.rtg_ena       (1'b0          ),
	.rtg_base      (9'd0          ),
	.sel_chipram   (px_sel_chip   ),
	.sel_kickram   (px_sel_kick   ),
	.sel_kicklower (              ),
	.sel_z2ram     (              ),
	.sel_z3ram0    (              ),
	.sel_z3ram1    (              ),
	.sel_zram      (px_sel_zram   ),
	.sel_dd        (px_sel_dd     ),
	.sel_rtg       (px_sel_rtg    ),
	.ramaddr       (              ),
	.zram_sel      (              )
);
wire px_fast_cand  = px_sel_chip | px_sel_kick | px_sel_zram | px_sel_dd | px_sel_rtg;
// a write never goes to the Kickstart copy
wire px_fastw_cand = px_sel_chip | px_sel_zram | px_sel_dd | px_sel_rtg;

wire [15:0] px_dout;
wire [23:1] px_addr_o;
wire        px_as, px_rw_o, px_uds, px_lds;

proxy68k proxy
(
	.clk(clk),
	.reset_n(reset),
	.ph1(ph1),
	.ph2(ph2),
	.own(px_own_s),
	.fast_en(px_fast_s),
	.fast_cand(px_fast_cand),
	.fastw_en(px_fastw_s),
	.fastw_cand(px_fastw_cand),
	.req_tgl(px_tgl),
	.req_rw(px_rw),
	.req_addr(px_addr),
	.req_uds_n(px_uds_n),
	.req_lds_n(px_lds_n),
	.req_wdata(px_wdata),
	.ack_tgl(px_ack_tgl),
	.rdata(px_rdata),
	.as_n(px_as),
	.rw(px_rw_o),
	.uds_n(px_uds),
	.lds_n(px_lds),
	.addr(px_addr_o),
	.dout(px_dout),
	.dtack_n(px_akiko ? ~px_fc_done : ramsel ? ~ramready_fx : chip_dtack),
	.din(px_akiko ? px_fc_data : cpu_din)
);

wire [15:0] cpu_dout_x  = px_own_s ? px_dout   : cpu_dout_o;
wire [23:1] cpu_addr_x  = px_own_s ? px_addr_o : cpu_addr_o;
wire        as_x        = px_own_s ? px_as     : as_o;
wire        wr_x        = px_own_s ? px_rw_o   : wr_o;
wire        uds_x       = px_own_s ? px_uds    : uds_o;
wire        lds_x       = px_own_s ? px_lds    : lds_o;
// the fx68k's oRESETn, or the ARM's RESET instruction while it owns the bus
wire        reset_out_x = px_own_s ? ~px_reset_s : reset_out_o;

// Akiko ($B800xx) lives in fastchip, which only the 68020 path selected: on
// the 68000 path fastchip_sel was 0, so the ARM CPU's cd.device found no
// Akiko and a CD32 never read its disc. While the ARM owns the bus, an
// access there goes to fastchip instead of the chip bus. Akiko acts on its
// chip select every clk_sys cycle (the C2P buffer steps its pointer, the
// PIO port takes an edge), and a 68000 cycle holds AS for many, so the
// select is one clock long, once the data strobes are down (a write's come
// a phase after AS), and the read word is kept for the proxy until AS rises.
// The fx68k's own cycles are not touched: px_own_s is low for them.
assign px_akiko  = px_own_s & ~as_x & (cpu_addr_x[23:8] == 16'hB800);
assign px_fc_sel = px_akiko & ~(uds_x & lds_x) & ~px_fc_done;
always @(posedge clk) begin
	if (!px_akiko) px_fc_done <= 1'b0;
	else if (px_fc_sel) begin
		px_fc_done <= 1'b1;
		px_fc_data <= fastchip_dout;
	end
end

fx68k cpu_inst_o
(
	.clk(clk),
	.enPhi1(ph1),
	.enPhi2(ph2),

	.extReset(~reset | px_own_s),
	.pwrUp(~reset),
	.oRESETn(reset_out_o),
	.HALTn(1),

	.eRWn(wr_o),
	.ASn(as_o),
	.LDSn(lds_o),
	.UDSn(uds_o),
	.DTACKn(ramsel ? ~ramready_fx : chip_dtack),

	.FC0(fc_o[0]),
	.FC1(fc_o[1]),
	.FC2(fc_o[2]), 

	.VPAn(~&fc_o),
	.BERRn(1),
	.BRn(1),
	.BGACKn(1),
	.IPL0n(chip_ipl[0]),
	.IPL1n(chip_ipl[1]),
	.IPL2n(chip_ipl[2]),
	.iEdb(cpu_din),
	.oEdb(cpu_dout_o),
	.eab(cpu_addr_o)
);

wire cpu_req = (cpustate != 1);

// The proxy's FASTW writes take chip RAM through the SDRAM CPU port too
// (proxy68k.v); turbo chip on its own only ever sends reads there.
wire cchip = (turbochip_d & !cpustate) | (px_own_s & px_fastw_s & (cpustate == 2'b11));
wire ckick = turbokick_d & !cpustate;

reg turbochip_d;
reg turbokick_d;
reg ic_ena;
reg ic_fmv;
always @(posedge clk) begin
	if (~reset | ~reset_out) begin
		turbochip_d <= 0;
		turbokick_d <= 0;
		ic_ena <= 0;
		ic_fmv <= 0;
	end
	else if (~cpu_req) begin	// No mem access, so safe to switch chipram access mode
		// the proxy's FAST reads (proxy68k.v) take the same route. Not the
		// 68EC020's own chip RAM accesses any more (Minimig-AGA 09226f7): it
		// fetches code over the chip bus through its instruction cache (ic_ena)
		// as the real one does.
		turbochip_d <= (cachecfg[0] & cpucfg[1] & ~ec020) | (px_own_s & px_fast_s);
		turbokick_d <= (cachecfg[1] & cpucfg[1]) | (px_own_s & px_fast_s);
		ic_ena <= cachecfg[0] & ec020;
		// The CD32 FMV board's ROM, on either 68020: see fmv_rom_a below.
		ic_fmv <= (cpucfg[1:0] == 2'b11);
	end
end

// CPU model and speed (upstream c55ecd91, ec1353dc). cpucfg[1:0] is the CPU:
// 00 68000, 01 68010, 10 68030, 11 68020 -- the 68EC020 when cpucfg[2] is
// set, cycle exact at the speed of a stock A1200 and with 24-bit addresses.
// The 68030 always has its MMU; cpucfg[4:3] picks its speed (01 40MHz,
// 10 50MHz, 00 Fast). cpu_cycles below replaces the 4-sysclk cooldown this
// fork used as the stock-speed throttle.
//
// clkena gates the CPU pipeline forward-tick. The bridge fires cdtv_selack
// combinationally with sel, so the data is available on the same cycle --
// equivalent to fastchip_ready being asserted "immediately" alongside
// fastchip_selack. We treat cdtv_selack as the bridge's "ready" signal.
wire cpu030        = (cpucfg[1:0] == 2'b10);
wire stock_speed   = cpucfg[2] & (cpucfg[1:0] == 2'b11);

// ss_arm parks the CPU on an instruction boundary: ss_at_boundary, the cycle
// the kernel has decoded an opcode and executed none of it.
//
// The park has to be LATCHED, not read live. ss_at_boundary is decodeOPC, and
// the ss_resume re-seed clears decodeOPC (TG68KdotC_Kernel.vhd:1423) -- so the
// instant the restore re-seeds the sequencer the boundary goes false and a
// live-gated hold releases the CPU. It would start executing at the restored
// PC while ss_ctrl is still writing chip RAM, because the state vector is
// restored BEFORE memory (S_L_ST_FETCH, then S_L_SH_FETCH, then S_L_CH_FETCH).
// A CPU running against half-rewritten memory is indistinguishable from the
// mid-instruction restore this park exists to prevent. Latched, the hold
// survives the re-seed and lasts until ss_arm drops at S_L_RELEASE, by which
// point memory and the chipset replay are both in place.
//
// This deliberately does NOT also wait for cpu_req to drop, which is what it
// used to do. Measured in tg68k_ss_tb: over 1060 instruction boundaries, not
// one had an idle bus, so a park waiting for both would never fire and every
// save would time out. Parking with a fetch outstanding is safe here because
// the cycle is allowed to settle -- clkena is already low until the memory
// answers -- and the CPU simply never consumes the word; ss_resume re-fetches
// from the restored PC. Parking at ~cpu_req instead is not safe: it is
// mid-instruction, and restoring from there scores 66/80 in that bench
// against 80/80 here.

reg ss_parked;
always @(posedge clk) begin
	if (~reset | ~ss_arm) ss_parked <= 1'b0;
	// A CPU halted on a double address error never reaches a boundary; its
	// clock is off until reset, so it is as parked as it will ever be. The
	// latch is what keeps it held once the restore's re-seed clears the halt.
	else if (ss_at_boundary | ss_halted) ss_parked <= 1'b1;
end
wire ss_cpu_hold   = ss_arm & (ss_at_boundary | ss_parked);

assign ss_bus_settled = ~cpu_req | chipready | ramready | fastchip_ready | cdtv_selack;

// From the 68010 on, CLR and Scc write their operand without reading it
// first; TG68K flags that read with skipfetch. It must not reach the chip
// bus, where reading a write-only register writes $FFFF into it (CLR.W
// INTREQ raised every interrupt request -- Pierre le Chef, CD32). It is
// acknowledged at once and kept out of chipreq. Minimig-AGA f1af4fe; the
// CDTV bridge is excluded as fastchip is, since it serves its own reads.
wire skip_rd       = skipfetch & (cpustate_p == 2) & ~ramsel_i & ~fastchip_selack & ~cdtv_selack;

wire cyc_hold;
cpu_cycles cycles
(
	.clk(clk),
	.reset(reset),
	.ntsc(ntsc),
	.mode({cpu030 & |cpucfg[4:3], stock_speed | (cpu030 & cpucfg[4])}),
	.opc_start(opc_start),
	.opc(opc_out),
	.opc_cond(opc_cond),
	.opc_snd(opc_snd),
	.opc_dbx(opc_dbx),
	.cpu_ena(clkena_p_throttled & ~mmu_busy),
	.bus_ack(clkena_p_throttled & cpu_req & ~skip_rd),
	.bus_state(cpustate_p),
	.bus_addr(cpu_addr_m),
	.bus_long(longword),
	.bus_l1(clkena_p_throttled & long_ack),
	.cacr(cacr_x),
	.cacr_clr(ec020 ? cacr_wr & cacr_x[3] : cacr_p[3]),
	.hold(cyc_hold)
);

// the Action Replay hides at the first instruction fetched from outside it:
// a fetch the CPU takes (TG68K: busstate 0 acknowledged; the 68000: AS with
// FC program space)
reg as_o_d = 1;
always @(posedge clk) begin
	as_o_d <= as_o;
	if (cpucfg[1:0]) ar_fetch <= clkena_p_throttled & (cpustate_p == 0) & ~skip_rd & ~req_gate &
	                             ~(cpu_addr_m[31:19] == {8'h00, 5'b10101});
	else             ar_fetch <= as_o_d & ~as_o & (fc_o[1:0] == 2'b10) & ~(cpu_addr_o[23:19] == 5'b10101);
end

reg inflight;
always @(posedge clk) begin
	if (~reset)                   inflight <= 0;
	else if (clkena_p_throttled)  inflight <= cpu_req & longword & ~long_ack;
	else if (cpu_req & ~cyc_hold) inflight <= 1;
end

wire req_gate = cyc_hold & ~inflight;
// The RAM controllers' readies arrive last at the TG68K enable (Minimig-AGA
// 897af79): the rest of it -- the throttle, no memory wait, the chip bus,
// fastchip and the CDTV bridge, and this fork's save state park -- is computed
// apart, and ramready meets it at the end. Same function as
// ss_bus_settled & ~ss_cpu_hold & (cpu_req ? ~req_gate : ~cyc_hold).
(* keep *) wire clkena_p_thr;
(* keep *) wire clkena_p_rest;
assign clkena_p_thr  = (cpu_req ? ~req_gate : ~cyc_hold) & ~ss_cpu_hold;
assign clkena_p_rest = (~cpu_req | chipready | fastchip_ready | cdtv_selack) & clkena_p_thr;
wire clkena_p_throttled = clkena_p_rest | (ramready & clkena_p_thr);

assign s21_en    = cpu030;
assign ramlong1  = long_cand & s21_en & sel_zram & ~sel_rtg & ~sel_dd & ~req_gate;
assign ramdin_lo = cpu_dout_lo_p;
assign long_ack  = ramlong1 & ramready_l;

reg       chipreq;
reg [2:0] cpu_ipl;
always @(posedge clk) begin
	// chipreq drives the chip-bus DTACK handshake. Gate off the CDTV bridge
	// the same way fastchip is gated — when cdtv_selack fires, the bridge
	// is serving the access and the chip bus must stay idle.
	chipreq <= cpu_req & ~ramsel_i & ~fastchip_selack & ~cdtv_selack & ~req_gate & ~skip_rd & ~ic_nq;
	cpu_ipl <= ipl_i;
end

reg ph1n, ph2n;
always @(posedge clk) begin
	ph1n <= ph1;
	ph2n <= ph2;
end

wire c32 = chip32_en & longword & ~uds_in & ~lds_in & ~|cpu_addr_m[1:0] & ~|cpu_addr_m[31:21] &
           ~sel_nmi_vector & ~ramsel_i & ~fastchip_selack & ~cdtv_selack;

reg        chipready;
reg [15:0] chipdout_i;
reg  [2:0] ipl_i;
reg        c_as,c_rw,c_uds,c_lds;
reg        c_long;
reg        w32;
reg [23:2] w32_adr;
reg [15:0] w32_hi;
reg        w32_fl;
reg        r32;
reg [23:2] r32_adr;
reg [15:0] r32_lo;
reg [15:0] chip_dout2_p;
always @(posedge clk) chip_dout2_p <= chip_dout2;

// The CD32 FMV board's ROM (rtl/fmv): the first 256 KB of its 1 MB, once
// autoconfig has placed it. Code runs from it over the chip bus bridge, and
// upstream's cache takes only chip RAM fetches, since everything else that
// holds code is on the fast path: so every fetch of the FMV driver was a
// chip bus cycle. Its copy loop (move.w (a1)+,(a3) / dbf at 0x203b5a) then
// took about 5 us a word, 32 % of the 68k's time, and the stream played at
// 0.865 of real time (FringeCoder/AmigaCD docs/fmv-plan.md, run v31). A real
// 68EC020 runs it from its cache. The ROM is read only (fmv_bus drops
// writes), so a line can only go stale if the ROM itself changes, which
// happens with the board off and the CPU reset. Its fills are two 16-bit
// reads, as without AGA: fmv_bus answers 16 bits, never a long chip read.
// The registers and RAM above the ROM are not cached.
reg         fmv_cfgd;      // the board is configured (autoconfig, below)
wire        fmv_rom_a = fmv_cfgd & ~|cpu_addr_m[31:24] & (cpu_addr_m[23:20] == fmv_base[7:4]) &
                        (cpu_addr_m[19:18] == 2'b00);
wire        ifch = ~|cpustate_p & ((ic_ena & ~|cpu_addr_m[23:21]) | (ic_fmv & fmv_rom_a));
reg  [16:0] ic_tag[64];
reg  [31:0] ic_dat[64];
reg  [63:0] ic_val;
reg  [16:0] ic_tq;
reg  [31:0] ic_dq;
reg         ic_vq, ic_qv;
reg  [23:2] ic_qa;
reg         ic_we, ic_clr, ic_clre, ic_nq;
reg   [5:0] ic_wa;
reg  [16:0] ic_wt;
reg  [31:0] ic_wd;
reg         ih_v;
reg  [23:2] ih_a;
reg  [31:0] ih_d;
reg         if_go, if_lo, if_dn, if_l, if_a1, if_s;
// An FMV ROM fill started by a fetch of a long word's low half reads that
// half first, then the high one. A fill switching the address as AS falls
// (if_go) is read wrongly by fmv_bus, which takes the bridge's address
// register, a clock late, on the first clock of AS: run v32 crashed on
// exactly that (a Line F alert), the line's high half holding the low
// word. e3819f9 showed the aligned address early instead, a decode of the
// CPU's address into chip_addr, and cost 0.24 ns on the CPU read path
// (seed-lottery row 56); this costs one register. Chip RAM keeps upstream's
// order: its SRAM bridge samples the address later.
reg         if_x;
reg  [23:2] if_a;
reg  [15:0] if_hi, if_lw;
reg         nf_v, nf_s;
reg  [23:2] nf_a;

wire        ih_hit  = ih_v & (ih_a == cpu_addr_m[23:2]);
wire        ic_rdy  = ic_qv & (ic_qa == cpu_addr_m[23:2]);
wire        ic_hit  = ic_rdy & cacr_x[0] & ic_vq & (ic_tq == {fc_p[2], cpu_addr_m[23:8]});
wire [31:0] ic_q    = ih_hit ? ih_d : ic_dq;
wire        ic_take = ifch & ~req_gate & ~if_go & ~cacr_wr & ~nf_v & (ih_hit | ic_hit);
wire        if_ok   = ~cacr_wr & ~nf_v & (~cacr_x[0] | ic_rdy);
wire [15:0] if_lw2  = if_l ? chip_dout2_p : if_lw;

always @(posedge clk) begin
	if (ic_we) begin
		ic_tag[ic_wa] <= ic_wt;
		ic_dat[ic_wa] <= ic_wd;
	end
	ic_tq <= ic_tag[cpu_addr_m[7:2]];
	ic_dq <= ic_dat[cpu_addr_m[7:2]];
end

always @(posedge clk) begin
	ic_vq <= ic_val[cpu_addr_m[7:2]];
	ic_qa <= cpu_addr_m[23:2];
	ic_qv <= ~clkena_p_throttled & ~ic_we & ~ic_clr & ~ic_clre;
	nf_v  <= ec020 & clkena_p_throttled & ~|cpustate_p & |cpu_addr_m[23:21] & ~(ic_fmv & fmv_rom_a);
	nf_a  <= cpu_addr_m[23:2];
	nf_s  <= fc_p[2];
	if (~reset) ic_val <= 0;
	else begin
		if (ic_we) ic_val[ic_wa] <= 1'b1;
		if (ic_clre) ic_val[caar] <= 1'b0;
		if (ic_clr) ic_val <= 0;
		// A save state restore rewrites chip RAM under the cache: whatever it
		// holds is the code of the machine that was running before, not of
		// the one restored. Upstream clears it only at reset. ss_resume comes
		// at S_L_RELEASE, after memory is back and after any fetch that was
		// in flight when the CPU parked has settled (and filled its line).
		if (ss_resume) ic_val <= 0;
	end
end

always @(negedge clk, negedge reset) begin
	reg [1:0] stage;
	reg waitm;
	reg ready;
	reg now;

	if(~reset) begin
		stage <= 0;
		c_as <= 1;
		c_rw <= 1;
		c_uds <= 1;
		c_lds <= 1;
		c_long <= 0;
		ready <= 0;
		w32 <= 0;
		w32_fl <= 0;
		r32 <= 0;
		ih_v <= 0;
		if_go <= 0;
		if_lo <= 0;
		if_dn <= 0;
		ic_we <= 0;
		ic_clr <= 0;
		ic_clre <= 0;
		ic_nq <= 0;
	end
	else begin
		if (ph2n) begin
			waitm <= chip_dtack;
			if(~stage[0]) ipl_i <= chip_ipl;
		end

		ic_we <= 0;
		ic_clr <= 0;
		ic_clre <= 0;
		ic_nq <= 0;
		if (ss_resume) ih_v <= 0;   // the same, for the line held for the next word
		if (cacr_wr) begin
			ih_v <= 0;
			ic_clr <= cacr_x[3];
			ic_clre <= cacr_x[2];
		end
		if (nf_v) begin
			ih_v <= 0;
			ic_we <= cacr_x[0] & ~cacr_x[1];
			ic_wa <= nf_a[7:2];
			ic_wt <= {nf_s, nf_a[23:8]};
		end

		now = 0;
		if (~|stage & cpu_req & ~req_gate) begin
			if (skip_rd) now = 1;
			else if (r32 & wr & (cpu_addr_m[23:2] == r32_adr) & cpu_addr_m[1]) begin
				chipdout_i <= r32_lo;
				r32 <= 0;
				now = 1;
			end
			else if (c32 & ~wr & ~w32) begin
				w32 <= 1;            // w32_adr, w32_hi: below
				now = 1;
			end
		end
		if ((stage == 0 || stage == 3) && ic_take) begin
			chipdout_i <= cpu_addr_m[1] ? ic_q[15:0] : ic_q[31:16];
			ih_v <= 1;
			ih_a <= cpu_addr_m[23:2];
			ih_d <= ic_q;
			ic_nq <= 1;
			now = 1;
		end

		chipready <= now;
		if (ph1n) begin
			chipready <= now | ready;
			ready <= 0;
			case (stage)
				0: if (chipreq & ~now & (~ifch | if_ok)) begin
						c_as <= 0;
						if (w32 & (wr | (cpu_addr_m[23:2] != w32_adr) | ~cpu_addr_m[1] | uds_in | lds_in)) begin
							c_rw <= 0;
							c_uds <= 0;
							c_lds <= 0;
							c_long <= 0;
							w32_fl <= 1;
						end
						else if (ifch) begin
							c_rw <= 1;
							c_uds <= 0;
							c_lds <= 0;
							c_long <= chip32_en & ~if_go & ~fmv_rom_a;
							if (~if_go) begin
								if_go <= 1;    // if_a and the rest: below
							end
						end
						else begin
							c_rw <= wr;
							c_uds <= uds_in;
							c_lds <= lds_in;
							c_long <= w32 | (c32 & wr);
						end
						r32 <= 0;
						stage <= 1;
					end
				1: stage <= 2;
				2: begin
						chipdout_i <= chip_dout;
						if (~waitm) begin
							c_as <= 1;
							c_rw <= 1;
							c_uds <= 1;
							c_lds <= 1;
							c_long <= 0;
							w32 <= 0;
							if (c_long & c_rw & ~if_go) begin
								r32     <= 1;
								r32_adr <= cpu_addr_m[23:2];
							end
							ready <= ~w32_fl;
							if (if_go) begin
								// if_x: the low half first, the high second, and
								// the CPU's word (the low) is the first read's
								if (~if_lo) begin
									if (if_x) if_lw <= chip_dout;
									else      if_hi <= chip_dout;
								end
								else if (if_x) begin
									if_hi <= chip_dout;
									chipdout_i <= if_lw;
								end
								else begin
									if_lw <= chip_dout;
									if (~if_a1) chipdout_i <= if_hi;
								end
								if_dn <= if_l | if_lo;
								if (~if_l & ~if_lo) begin
									if_lo <= 1;
									ready <= 0;
								end
								if (if_l & if_a1) ready <= 0;
							end
							w32_fl <= 0;
							stage <= 3;
						end
					end
				3: begin
						r32_lo <= chip_dout2_p;
						if (if_dn) begin
							ih_v <= 1;
							ih_a <= if_a;
							ih_d <= {if_hi, if_lw2};
							ic_we <= cacr_x[0] & ~cacr_x[1];
							ic_wa <= if_a[7:2];
							ic_wt <= {if_s, if_a[23:8]};
							ic_wd <= {if_hi, if_lw2};
							if (if_l & if_a1) begin
								chipdout_i <= chip_dout2_p;
								chipready <= 1;
							end
							if_go <= 0;
							if_lo <= 0;
							if_dn <= 0;
						end
						stage <= 0;
					end
			endcase
		end
	end
end

// What a line fill (if_go) and a held long write (w32) were started with.
// Nobody reads these unless their flag is up, so they follow the CPU while it
// is down and stop on the edge that raises it: the same values as loading them
// on that edge. Loading them there put the whole request decision (register
// file, PMMU, cpustate, skip_rd) on some 90 clock enables, -0.57 ns at worst.
always @(negedge clk) begin
	if (~w32) begin
		w32_adr <= cpu_addr_m[23:2];
		w32_hi  <= cpu_dout_p;
	end
	if (~if_go) begin
		if_l  <= chip32_en & ~fmv_rom_a;
		if_a  <= cpu_addr_m[23:2];
		if_a1 <= cpu_addr_m[1];
		if_x  <= fmv_rom_a & cpu_addr_m[1];
		if_s  <= fc_p[2];
	end
end

///////////////////// AUTOCONFIG ////////////////////////////

reg       ac_toccata;
reg       ac_a2065;
reg       ac_cdtv;
reg       ac_fmv;
reg       ac_rtg;
reg [2:0] ac_memcard;
reg [3:0] autocfg_data;


always @(*) begin
	autocfg_data = 4'b1111;

	// The CD32 FMV board, first in the chain: its nibbles as the ROM holds
	// them (nibble n = the high nibble of ROM byte 2n).
	if (ac_fmv) begin
		autocfg_data = fmv_nib;
	end
	else
	// CDTV DMAC — first in the chain when cdtv_mode is on. ROM image is
	// the WinUAE cdtv.cpp dmacmemory[] (cdtv_init: ew(0x00,0xC1),
	// ew(0x04,0x03), ew(0x08,0x40), ew(0x10,0x02), ew(0x14,0x02), serial
	// 0). Nibbles below are what the CPU reads as the high half of each
	// byte at offsets 0,2,...,3E inside the $E80000 window. chip_addr[6:1]
	// is the upper 6 bits of the byte address inside the autoconfig page,
	// matching the existing fastram case statement convention.
	if (ac_cdtv) begin
		case (chip_addr[6:1])
			6'h00: autocfg_data = 4'b1100; // byte 0x00: 0xC1 high nibble (NOT inv) -> 0xC
			6'h01: autocfg_data = 4'b0001; // byte 0x02: 0xC1 low nibble (NOT inv)  -> 0x1
			// All other registers below are inverted-nibble. Defaults to 4'b1111
			// (= NOT 0x0) for serial/reserved bytes, set explicitly only where the
			// underlying nibble is non-zero.
			6'h03: autocfg_data = 4'b1100; // byte 0x06: NOT(0x03 lo nibble) = NOT 0x3 = 0xC (product number)
			6'h04: autocfg_data = 4'b1011; // byte 0x08: NOT(0x40 hi nibble) — CANT_SHUTUP
			6'h09: autocfg_data = 4'b1101; // byte 0x12: NOT(0x02 lo nibble) = NOT 0x2 = 0xD (manuf hi)
			6'h0B: autocfg_data = 4'b1101; // byte 0x16: NOT(0x02 lo nibble) = NOT 0x2 = 0xD (manuf lo)
			default: autocfg_data = 4'b1111;
		endcase
	end
	// Zorro II RAM (Up to 8 meg at 0x200000). It has a fixed base, so it must be first in the chain.
	// Match the WinUAE fastmem PIC bytes exactly so the CD32 BIOS
	// links Z2 into the system memory free list. Previously the PIC advertised
	// pid=0x00 (invalid per Z2 spec) and manuf=0x139c; CD32 BIOS rejected the card,
	// AllocMem fell back to chip RAM, and the CD command buffer landed at $1FE400
	// (top of chip) instead of Z2 $2xxxxx. WinUAE reference (CD32-Z2-test.uae log):
	//   Card 01: 'Z2 Fast RAM'  e0.51.00.00.07.db.00.00.00.01.00.00.00.00.00.00
	//   MID 2011 (07db) PID 81 (51) SER 00000001
	// Stored as Z2-inverted nibbles for offsets >= $04.
	else if (~ac_memcard[2] && ac_memcard[1:0]) begin
		case (chip_addr[6:1])
			6'b000000: autocfg_data = 4'b1110;	// type byte $00 hi = 0xE (Z2 + add_mem, not-inverted)
			6'b000001:                                  // type byte $00 lo = size code (not-inverted)
				case (ac_memcard[1:0])
							1: autocfg_data = 4'b0110; // 2MB
							2: autocfg_data = 4'b0111; // 4MB
					default: autocfg_data = 4'b0000; // 8MB
				endcase
			// Product number 0x51 (~0x5=0xA, ~0x1=0xE)
			6'b000010: autocfg_data = 4'b1010;
			6'b000011: autocfg_data = 4'b1110;
			// Flags 0x00 — default 0xF/0xF reconstructs to inverted 0x00 ✓ (no override needed)
			// Manuf ID 0x07DB: byte 4 = 0x07 (~0x0=0xF,~0x7=0x8), byte 5 = 0xDB (~0xD=0x2,~0xB=0x4)
			6'b001000: autocfg_data = 4'b1111; // manuf hi hi (default 0xF == ~0x0, redundant but explicit)
			6'b001001: autocfg_data = 4'b1000; // manuf hi lo
			6'b001010: autocfg_data = 4'b0010; // manuf lo hi
			6'b001011: autocfg_data = 4'b0100; // manuf lo lo
			// Serial = 0x00000001 (only LSB nibble set), other serial bytes default 0
			6'b010011: autocfg_data = 4'b1110; // serial[3] lo = ~0x1 = 0xE
			  default:;
		endcase
	end
	// Zorro II other cards
	else if(ac_toccata) begin
		case (chip_addr[6:1])
			6'h0: autocfg_data = 4'b1100; // Zorro-II card, no link, no ROM
			6'h1: autocfg_data = 4'b0001; // Next board not related, size 'h64k
			// Inverted from here on
			6'h3: autocfg_data = 4'b0011; // Lower byte product number
			//6'h5: autocfg_data = 4'b1101; // logical size 64k -- commented out -> logical size == physical size. Issue with KS1.3?
			6'h8: autocfg_data = 4'b1011; // Manufacturer ID: 0x4754
			6'h9: autocfg_data = 4'b1000;
			6'ha: autocfg_data = 4'b1010;
			6'hb: autocfg_data = 4'b1011;
			default: ;
		endcase
	end
	// A2065 Ethernet (Commodore, mfr=0x0202, product=0x70)
	else if(ac_a2065) begin
		case (chip_addr[6:1])
			6'h0: autocfg_data = 4'b1100; // Zorro-II card, no link, no ROM
			6'h1: autocfg_data = 4'b0001; // size 64KB
			// Inverted from here on
			6'h2: autocfg_data = 4'b1000; // er_Product high nibble
			6'h3: autocfg_data = 4'b1111; // er_Product low nibble -> 0x70
			6'h4: autocfg_data = 4'b1111; // er_Flags high
			6'h5: autocfg_data = 4'b1111; // er_Flags low
			6'h8: autocfg_data = 4'b1111; // er_Manufacturer high high
			6'h9: autocfg_data = 4'b1101; // er_Manufacturer high low
			6'ha: autocfg_data = 4'b1111; // er_Manufacturer low high
			6'hb: autocfg_data = 4'b1101; // er_Manufacturer low low -> 0x0202
			// er_SerialNumber bytes 2..5 — the A2065 station address low
			// bytes, which AmigaOS reads as the card's MAC. Left at zero
			// (nibbles are inverted, so 4'b1111 reads as 0): the host side
			// rewrites the source address on the wire, so the card does not
			// need a unique serial here. Driving these from a register would
			// mean a real MAC arriving before autoconfig has run.
			6'hc:  autocfg_data = 4'b1111;
			6'hd:  autocfg_data = 4'b1111;
			6'he:  autocfg_data = 4'b1111;
			6'hf:  autocfg_data = 4'b1111;
			6'h10: autocfg_data = 4'b1111;
			6'h11: autocfg_data = 4'b1111;
			6'h12: autocfg_data = 4'b1111;
			6'h13: autocfg_data = 4'b1111;
			6'h14: autocfg_data = 4'b1111; // er_InitDiagVec
			6'h15: autocfg_data = 4'b1111; // er_InitDiagVec
			default: ;
		endcase
	end
	// Zorro III RAM 128MB/256MB/384MB
	else if(ac_memcard[2]) begin
		case (chip_addr[6:1])
			6'b000000: autocfg_data = 4'b1010;	// Zorro-III card, add mem, no ROM
			6'b000001: autocfg_data = ac_memcard[1] ? 4'b0011 : 4'b0100; // 128MB or 256MB, extended
			6'b000010: autocfg_data = 4'b1110;	// ProductID=0x10 (only setting upper nibble)
			6'b000100: autocfg_data = 4'b0000;	// Memory card, not silenceable, Extended size, reserved.
			6'b000101: autocfg_data = 4'b1111;	// 0000 - logical size matches physical size TODO change this to 0001, so it is autosized by the OS, WHEN it will be 24MB.
			6'b001000: autocfg_data = 4'b1110;	// Manufacturer ID: 0x139c
			6'b001001: autocfg_data = 4'b1100;
			6'b001010: autocfg_data = 4'b0110;
			6'b001011: autocfg_data = 4'b0011;
			6'b010011: autocfg_data = {2'b11, ~ac_memcard[1], ac_memcard[1]};	// serial=1/2
			  default:;
		endcase
	end
	// The RTG board, last in the chain: Zorro III, 16 MB, not memory,
	// product $30, manufacturer $139C (inverted nibbles from $04 on).
	else if(ac_rtg) begin
		case (chip_addr[6:1])
			6'h0: autocfg_data = 4'b1000;
			6'h1: autocfg_data = 4'b0000;
			6'h2: autocfg_data = 4'b1100;
			6'h4: autocfg_data = 4'b0000;
			6'h8: autocfg_data = 4'b1110;
			6'h9: autocfg_data = 4'b1100;
			6'ha: autocfg_data = 4'b0110;
			6'hb: autocfg_data = 4'b0011;
			default: ;
		endcase
	end
end

wire sel_autoconfig = (chip_addr[23:16] == 8'b11101000) && (ac_memcard || ac_toccata || ac_a2065 || ac_cdtv || ac_fmv || ac_rtg); //$E80000 - $E8FFFF
assign fmv_nib_addr = chip_addr[6:1];

reg       z2ram_ena;
reg [4:0] z3ram_base0;
reg [3:0] z3ram_base1;
reg       z3ram_ena0;
reg       z3ram_ena1;

always @(posedge clk) begin
	reg old_uds;
	old_uds <= chip_uds;

	if (~reset | ~reset_out) begin
		ac_memcard  <= (cpucfg[1] & ~ec020) ? fastramcfg : fastramcfg[2] ? 3'd3 : {1'b0, fastramcfg[1:0]};
		// Zorro II fast RAM is decoded at a fixed $200000-$9FFFFF whatever
		// base it is given (memory_router.v), so it cannot share the space
		// with the FMV board: with the board present only Z3 RAM is offered.
		// A real CD32 with the cartridge had no Z2 RAM either.
		if (fmv_present && !((cpucfg[1] & ~ec020) ? fastramcfg[2] : 1'b0))
			ac_memcard <= 3'd0;
		ac_fmv      <= fmv_present;
		fmv_cfgd    <= 0;
		// In CDTV mode, suppress Toccata (a real CDTV had no soundcard) so
		// the DMAC card is alone in the chain, matching the WinUAE log
		// "Card 01: CDTV DMAC" / end.
		ac_toccata  <= (cdtv_mode | no_zorro) ? 1'b0 : 1'b1;
		ac_a2065    <= ~no_zorro;
		// The 6525 TPI is wired to D[7:0] on real CDTV silicon: the driver
		// reads and writes TPI at ODD byte addresses ($B3/B5/...) via LDS.
		// cdtv_bridge.v has to gate TPI writes on lwr and place tpi_rd on
		// the lower read lane to match, or the driver's first STCH poll
		// (`btst.b #2, $B5(a5)` at $F05D90 in cdtv.device) reads 0x00 and
		// InitResident hangs before any visible log activity.
		ac_cdtv     <= cdtv_mode;
		// Not on a stock CD32 (no_zorro): one more ConfigDev moves ExecBase,
		// the same reason Toccata and the A2065 are left out there.
		ac_rtg      <= z3cpu & ~no_zorro;
		rtg_ena     <= 0;
		cdtv_base   <= 8'hE9;       // WinUAE default fallback ($E90000)
		z2ram_ena   <= 0;
		z3ram_ena0  <= 0;
		z3ram_ena1  <= 0;
		z3ram_base0 <= 1;
		z3ram_base1 <= 1;
	end
	else if (sel_autoconfig && ~chip_rw && ~chip_uds && old_uds) begin
		if(ac_fmv) begin
			if (chip_addr[6:1] == 6'b100100) begin // Register 0x48 - base address, the FMV board
				fmv_base <= cpu_dout[7:0];
				fmv_cfgd <= 1;
				ac_fmv   <= 0;
			end
			else if (chip_addr[6:1] == 6'b100110) begin // Register 0x4C - shut up
				ac_fmv   <= 0;
			end
		end
		else if(ac_cdtv) begin
			if (chip_addr[6:1] == 6'b100100) begin // Register 0x48 — KS writes the base address byte
				cdtv_base <= cpu_dout[15:8];
				ac_cdtv   <= 0;
			end
			else if (chip_addr[6:1] == 6'b100110) begin // Register 0x4C — "shut up" / decline
				ac_cdtv   <= 0;
			end
		end
		else if(~ac_memcard[2] && ac_memcard[1:0]) begin
			if (chip_addr[6:1] == 6'b100100) begin // Register 0x48 - config, ZII RAM
				z2ram_ena <= 1;
				ac_memcard <= 0;
			end
		end
		else if(ac_toccata) begin
			if (chip_addr[6:1] == 6'b100100) begin // Register 0x48 - config, Toccata card in ZII io space ($E90000)
				toccata_base <= cpu_dout[7:0];
				ac_toccata<=0;
			end
		end
		else if(ac_a2065) begin
			if (chip_addr[6:1] == 6'b100100) begin // Register 0x48 - config, A2065 Ethernet
				a2065_base <= cpu_dout[7:0];
				ac_a2065<=0;
			end
		end
		else if(ac_memcard[2]) begin
			if(chip_addr[6:1] == 6'b100010) begin // Register 0x44, assign base address to ZIII RAM.
				if(~ac_memcard[1]) begin
					z3ram_base1 <= cpu_dout[15:12]; //256MB chunk
					z3ram_ena1 <= 1;
					ac_memcard <= {ac_memcard[0], ac_memcard[0], 1'b0};
				end
				else begin
					z3ram_base0 <= cpu_dout[15:11]; //128MB chunk
					z3ram_ena0 <= 1;
					ac_memcard <= 0;
				end
			end
		end
		else if(ac_rtg) begin
			if (chip_addr[6:1] == 6'b100010) begin // Register 0x44 - base address, A31:A24
				rtg_base <= cpu_dout[15:8];
				rtg_ena  <= 1;
				ac_rtg   <= 0;
			end
			else if (chip_addr[6:1] == 6'b100110) begin // Register 0x4C - shut up
				ac_rtg   <= 0;
			end
		end
	end
end

// In CDTV mode ac_toccata resets to 0 to suppress Toccata from autoconfig,
// but toccata_base is uninitialized — without the cdtv_mode mask Toccata
// would claim addr $00xxxx (the CPU reset vector) at FPGA boot. Mask it out.
// The same holds for both boards on a CD32 (no_zorro): their base registers
// are never written, so the enables are masked as well as the chain entries.
assign toccata_ena = ~ac_toccata & ~cdtv_mode & ~no_zorro;
assign a2065_ena   = ~ac_a2065 & ~no_zorro;
assign fmv_ena     = fmv_cfgd;

endmodule
