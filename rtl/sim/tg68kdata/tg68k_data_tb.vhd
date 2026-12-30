-- The TG68K does not look at its data bus except when it takes a word from it.
--
-- cpu_rdgate used to AND the read data with the CPU's ready, so that the CPU
-- saw zero until the word under it was two clk_114 periods old. That put the
-- gate, a LUT with a fan-out of 38, in front of the CPU's datapath in a single
-- clk_114 period, and it was the worst path left (docs/seed-lottery.md, row
-- 67). Without it the CPU sees the read data registers while they change, and
-- AmigaCD.sdc's two-clock exception on them rests on this: a word on data_in
-- or data_in_hi that the CPU is not taking must make no difference at all.
--
-- Two real kernels run the same random program in lockstep: random memory,
-- wait states, long acknowledges, interrupts and resets. Both get the word on
-- the clocks they take one. On every other clock A gets zero, what the gate
-- gave it, and B gets fresh garbage; so does data_in_hi on every step that is
-- not a long acknowledge. On a step with no bus cycle (state 01) both get the
-- same random word on data_in: cpu_wrapper's ramsel_i needs a request, so the
-- CPU sees the chip bus there, gate or no gate. (It must be the same: for some
-- invalid opcodes, $523E for one, the kernel puts that word on the address
-- bus for a few clocks.) Every output is compared on every clock (write data
-- while a write is on the bus), the register file by walking its read port. BREAK_G=1 gives B garbage on one taken word in
-- 1000 and must fail: the control.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity tg68k_data_tb is
	generic (CPU_G : integer := 3; CPU030_G : integer := 0; SEED_G : integer := 1;
	         STEPS_G : integer := 7000; BREAK_G : integer := 0);
end entity;

architecture sim of tg68k_data_tb is
	constant MEMW : integer := 32768;
	type mem_t is array(0 to MEMW-1) of std_logic_vector(15 downto 0);
	signal clk, nReset, ena, lack : std_logic := '0';
	signal cpu : std_logic_vector(1 downto 0);
	signal c030 : std_logic;
	signal ipl : std_logic_vector(2 downto 0) := "111";
	signal idx : std_logic_vector(3 downto 0) := "0000";
	signal a_di, a_hi, b_di, b_hi : std_logic_vector(15 downto 0) := (others => '0');
	signal a_addr_out, b_addr_out : std_logic_vector(31 downto 0);
	signal a_data_write, b_data_write : std_logic_vector(15 downto 0);
	signal a_data_write_lo, b_data_write_lo : std_logic_vector(15 downto 0);
	signal a_nWr, b_nWr : std_logic;
	signal a_nUDS, b_nUDS : std_logic;
	signal a_nLDS, b_nLDS : std_logic;
	signal a_busstate, b_busstate : std_logic_vector(1 downto 0);
	signal a_longword, b_longword : std_logic;
	signal a_long_cand, b_long_cand : std_logic;
	signal a_nResetOut, b_nResetOut : std_logic;
	signal a_FC, b_FC : std_logic_vector(2 downto 0);
	signal a_skipFetch, b_skipFetch : std_logic;
	signal a_CACR_out, b_CACR_out : std_logic_vector(3 downto 0);
	signal a_VBR_out, b_VBR_out : std_logic_vector(31 downto 0);
	signal a_ss_reg_data, b_ss_reg_data : std_logic_vector(31 downto 0);
	signal a_ss_pc, b_ss_pc : std_logic_vector(31 downto 0);
	signal a_ss_exe_pc, b_ss_exe_pc : std_logic_vector(31 downto 0);
	signal a_ss_at_boundary, b_ss_at_boundary : std_logic;
	signal a_ss_trap_vector, b_ss_trap_vector : std_logic_vector(9 downto 0);
	signal a_ss_trap_active, b_ss_trap_active : std_logic;
	signal a_ss_sr, b_ss_sr : std_logic_vector(15 downto 0);
	signal a_ss_usp, b_ss_usp : std_logic_vector(31 downto 0);
	signal a_ss_mstack_used, b_ss_mstack_used : std_logic;
	signal a_ss_halted, b_ss_halted : std_logic;
	signal a_ss_sfc, b_ss_sfc : std_logic_vector(2 downto 0);
	signal a_ss_dfc, b_ss_dfc : std_logic_vector(2 downto 0);
	signal a_ss_cacr_hi, b_ss_cacr_hi : std_logic_vector(6 downto 0);
	signal a_ss_mmu_tc, b_ss_mmu_tc : std_logic_vector(31 downto 0);
	signal a_ss_mmu_tt0, b_ss_mmu_tt0 : std_logic_vector(31 downto 0);
	signal a_ss_mmu_tt1, b_ss_mmu_tt1 : std_logic_vector(31 downto 0);
	signal a_ss_mmu_crp, b_ss_mmu_crp : std_logic_vector(63 downto 0);
	signal a_ss_mmu_srp, b_ss_mmu_srp : std_logic_vector(63 downto 0);
	signal a_ss_mmu_sr, b_ss_mmu_sr : std_logic_vector(15 downto 0);
	signal a_opc_start, b_opc_start : std_logic;
	signal a_opc_out, b_opc_out : std_logic_vector(15 downto 0);
	signal a_opc_cond, b_opc_cond : std_logic;
	signal a_opc_snd, b_opc_snd : std_logic_vector(15 downto 0);
	signal a_opc_dbx, b_opc_dbx : std_logic;
	signal a_opc_cacr, b_opc_cacr : std_logic_vector(13 downto 0);
	signal a_opc_cacr_wr, b_opc_cacr_wr : std_logic;
	signal a_opc_caar, b_opc_caar : std_logic_vector(5 downto 0);
	signal a_mmu_busy, b_mmu_busy : std_logic;
begin
	cpu  <= std_logic_vector(to_unsigned(CPU_G, 2));
	c030 <= '1' when CPU030_G /= 0 else '0';
	ka : entity work.TG68KdotC_Kernel
		generic map (SR_Read => 2, VBR_Stackframe => 2, extAddr_Mode => 2, MUL_Mode => 2, DIV_Mode => 2, BitField => 2)
		port map (clk => clk, nReset => nReset, clkena_in => ena, data_in => a_di, data_in_hi => a_hi,
			IPL => ipl, IPL_autovector => '1', CPU => cpu, CPU030 => c030, s21_en => c030, long_ack => lack,
			ss_reg_index => idx,
			addr_out => a_addr_out,
			data_write => a_data_write,
			data_write_lo => a_data_write_lo,
			nWr => a_nWr,
			nUDS => a_nUDS,
			nLDS => a_nLDS,
			busstate => a_busstate,
			longword => a_longword,
			long_cand => a_long_cand,
			nResetOut => a_nResetOut,
			FC => a_FC,
			skipFetch => a_skipFetch,
			CACR_out => a_CACR_out,
			VBR_out => a_VBR_out,
			ss_reg_data => a_ss_reg_data,
			ss_pc => a_ss_pc,
			ss_exe_pc => a_ss_exe_pc,
			ss_at_boundary => a_ss_at_boundary,
			ss_trap_vector => a_ss_trap_vector,
			ss_trap_active => a_ss_trap_active,
			ss_sr => a_ss_sr,
			ss_usp => a_ss_usp,
			ss_mstack_used => a_ss_mstack_used,
			ss_halted => a_ss_halted,
			ss_sfc => a_ss_sfc,
			ss_dfc => a_ss_dfc,
			ss_cacr_hi => a_ss_cacr_hi,
			ss_mmu_tc => a_ss_mmu_tc,
			ss_mmu_tt0 => a_ss_mmu_tt0,
			ss_mmu_tt1 => a_ss_mmu_tt1,
			ss_mmu_crp => a_ss_mmu_crp,
			ss_mmu_srp => a_ss_mmu_srp,
			ss_mmu_sr => a_ss_mmu_sr,
			opc_start => a_opc_start,
			opc_out => a_opc_out,
			opc_cond => a_opc_cond,
			opc_snd => a_opc_snd,
			opc_dbx => a_opc_dbx,
			opc_cacr => a_opc_cacr,
			opc_cacr_wr => a_opc_cacr_wr,
			opc_caar => a_opc_caar,
			mmu_busy => a_mmu_busy);
	kb : entity work.TG68KdotC_Kernel
		generic map (SR_Read => 2, VBR_Stackframe => 2, extAddr_Mode => 2, MUL_Mode => 2, DIV_Mode => 2, BitField => 2)
		port map (clk => clk, nReset => nReset, clkena_in => ena, data_in => b_di, data_in_hi => b_hi,
			IPL => ipl, IPL_autovector => '1', CPU => cpu, CPU030 => c030, s21_en => c030, long_ack => lack,
			ss_reg_index => idx,
			addr_out => b_addr_out,
			data_write => b_data_write,
			data_write_lo => b_data_write_lo,
			nWr => b_nWr,
			nUDS => b_nUDS,
			nLDS => b_nLDS,
			busstate => b_busstate,
			longword => b_longword,
			long_cand => b_long_cand,
			nResetOut => b_nResetOut,
			FC => b_FC,
			skipFetch => b_skipFetch,
			CACR_out => b_CACR_out,
			VBR_out => b_VBR_out,
			ss_reg_data => b_ss_reg_data,
			ss_pc => b_ss_pc,
			ss_exe_pc => b_ss_exe_pc,
			ss_at_boundary => b_ss_at_boundary,
			ss_trap_vector => b_ss_trap_vector,
			ss_trap_active => b_ss_trap_active,
			ss_sr => b_ss_sr,
			ss_usp => b_ss_usp,
			ss_mstack_used => b_ss_mstack_used,
			ss_halted => b_ss_halted,
			ss_sfc => b_ss_sfc,
			ss_dfc => b_ss_dfc,
			ss_cacr_hi => b_ss_cacr_hi,
			ss_mmu_tc => b_ss_mmu_tc,
			ss_mmu_tt0 => b_ss_mmu_tt0,
			ss_mmu_tt1 => b_ss_mmu_tt1,
			ss_mmu_crp => b_ss_mmu_crp,
			ss_mmu_srp => b_ss_mmu_srp,
			ss_mmu_sr => b_ss_mmu_sr,
			opc_start => b_opc_start,
			opc_out => b_opc_out,
			opc_cond => b_opc_cond,
			opc_snd => b_opc_snd,
			opc_dbx => b_opc_dbx,
			opc_cacr => b_opc_cacr,
			opc_cacr_wr => b_opc_cacr_wr,
			opc_caar => b_opc_caar,
			mmu_busy => b_mmu_busy);

	process
		variable mem : mem_t := (others => (others => '0'));
		variable s1, s2 : positive := 1;
		variable r : real;
		impure function rnd(n : integer) return integer is
		begin
			uniform(s1, s2, r);
			return integer(floor(r * real(n)));
		end function;
		impure function w16 return std_logic_vector is
		begin
			return std_logic_vector(to_unsigned(rnd(65536), 16));
		end function;
		-- Mostly opcodes that do something: few A-line, F-line only as MMU and
		-- cache instructions, no STOP to sleep in.
		impure function opw return std_logic_vector is
			variable v : std_logic_vector(15 downto 0);
		begin
			v := w16;
			if v(15 downto 12) = "1010" and rnd(16) /= 0 then v(15 downto 12) := "0010"; end if;
			if v(15 downto 12) = "1111" and rnd(4) /= 0 then v(15 downto 12) := "0111"; end if;
			if v(15 downto 12) = "1111" then v(11 downto 6) := "000000"; end if;
			if v = x"4E72" then v := x"4E71"; end if;
			return v;
		end function;
		variable a, steps, starts, internal, longs, reads, writes, traps, waits, resets, bad, garbled, life : integer := 0;
		variable wt : integer := 0;
		variable up, brk : boolean;
		variable seen : std_logic_vector(0 to 1023) := (others => '0');
		variable kinds : integer := 0;
		procedure chk(same : boolean; what : string) is
		begin
			if not same then
				bad := bad + 1;
				if bad <= 10 then report "MISMATCH " & what & " step " & integer'image(steps) &
					" stepped " & boolean'image(up) & " state " & integer'image(to_integer(unsigned(a_busstate))) &
					" opcode " & integer'image(to_integer(unsigned(a_opc_out))) severity note; end if;
			end if;
		end procedure;
	begin
		s1 := SEED_G; s2 := SEED_G + 7919;
		for i in 0 to MEMW-1 loop mem(i) := opw; end loop;
		while steps < STEPS_G loop
			if life = 0 then
				resets := resets + 1;
				life := 30 + rnd(200);     -- short: a random program soon loops
				for i in 0 to 255 loop
					mem(2*i) := x"0000"; mem(2*i+1) := w16 and x"FFFE";   -- the vectors
				end loop;
				for i in 0 to 255 loop mem(512 + rnd(MEMW-512)) := opw; end loop;
				nReset <= '0'; ena <= '1'; lack <= '0'; ipl <= "111";
				a_di <= x"0000"; b_di <= x"0000"; a_hi <= x"0000"; b_hi <= x"0000";
				for i in 0 to 11 loop
					clk <= '0'; wait for 5 ns; clk <= '1'; wait for 5 ns;
				end loop;
				nReset <= '1'; clk <= '0'; ena <= '0'; wait for 5 ns;
				wt := 0;
			end if;
			-- clk is low and the outputs have settled: decide this clock
			clk <= '0'; ena <= '0'; lack <= '0';
			a_di <= x"0000"; a_hi <= x"0000"; b_di <= w16; b_hi <= w16;
			idx <= std_logic_vector(to_unsigned(rnd(16), 4));
			if rnd(400) = 0 then ipl <= std_logic_vector(to_unsigned(rnd(8), 3));
			elsif rnd(40) = 0 then ipl <= "111"; end if;
			wait for 2 ns;
			up := false;
			if wt > 0 then wt := wt - 1; waits := waits + 1;
			else
				up := true; steps := steps + 1; life := life - 1;
				ena <= '1';
				wt := 0; if rnd(2) = 0 then wt := rnd(5); end if;
				a := to_integer(unsigned(a_addr_out(15 downto 1)));
				if a_busstate = "01" then
					internal := internal + 1;
					a_di <= mem(rnd(MEMW)); wait for 0 ns; b_di <= a_di;
				elsif a_busstate = "11" then
					writes := writes + 1;
					if a_long_cand = '1' and c030 = '1' and rnd(3) /= 0 then
						lack <= '1'; longs := longs + 1;
						mem(a) := a_data_write; mem((a + 1) mod MEMW) := a_data_write_lo;
					else
						if a_nUDS = '0' then mem(a)(15 downto 8) := a_data_write(15 downto 8); end if;
						if a_nLDS = '0' then mem(a)(7 downto 0) := a_data_write(7 downto 0); end if;
					end if;
				else
					reads := reads + 1;
					brk := BREAK_G /= 0 and rnd(1000) = 0;
					if a_long_cand = '1' and c030 = '1' and rnd(3) /= 0 then
						lack <= '1'; longs := longs + 1;
						a_hi <= mem(a); b_hi <= mem(a);
						a_di <= mem((a + 1) mod MEMW); b_di <= mem((a + 1) mod MEMW);
					else
						a_di <= mem(a); b_di <= mem(a);
					end if;
					if brk then b_di <= w16; garbled := garbled + 1; end if;
				end if;
			end if;
			wait for 2 ns;
			clk <= '1'; wait for 5 ns;
			ena <= '0'; wait for 1 ns;
			-- the kernel has stepped or not; its registers and outputs, compared
			chk(a_addr_out = b_addr_out, "addr_out");
			-- write data only while the CPU writes, and only the bytes it strobes:
			-- between writes the write register can hold what an idle step left
			if a_busstate = "11" then
				chk((a_nUDS = '1' or a_data_write(15 downto 8) = b_data_write(15 downto 8)) and
				    (a_nLDS = '1' or a_data_write(7 downto 0) = b_data_write(7 downto 0)), "data_write");
			end if;
			if a_busstate = "11" and a_long_cand = '1' then
				chk(a_data_write_lo = b_data_write_lo, "data_write_lo");
			end if;
			chk(a_nWr = b_nWr, "nWr");
			chk(a_nUDS = b_nUDS, "nUDS");
			chk(a_nLDS = b_nLDS, "nLDS");
			chk(a_busstate = b_busstate, "busstate");
			chk(a_longword = b_longword, "longword");
			chk(a_long_cand = b_long_cand, "long_cand");
			chk(a_nResetOut = b_nResetOut, "nResetOut");
			chk(a_FC = b_FC, "FC");
			chk(a_skipFetch = b_skipFetch, "skipFetch");
			chk(a_CACR_out = b_CACR_out, "CACR_out");
			chk(a_VBR_out = b_VBR_out, "VBR_out");
			chk(a_ss_reg_data = b_ss_reg_data, "ss_reg_data");
			chk(a_ss_pc = b_ss_pc, "ss_pc");
			chk(a_ss_exe_pc = b_ss_exe_pc, "ss_exe_pc");
			chk(a_ss_at_boundary = b_ss_at_boundary, "ss_at_boundary");
			chk(a_ss_trap_vector = b_ss_trap_vector, "ss_trap_vector");
			chk(a_ss_trap_active = b_ss_trap_active, "ss_trap_active");
			chk(a_ss_sr = b_ss_sr, "ss_sr");
			chk(a_ss_usp = b_ss_usp, "ss_usp");
			chk(a_ss_mstack_used = b_ss_mstack_used, "ss_mstack_used");
			chk(a_ss_halted = b_ss_halted, "ss_halted");
			chk(a_ss_sfc = b_ss_sfc, "ss_sfc");
			chk(a_ss_dfc = b_ss_dfc, "ss_dfc");
			chk(a_ss_cacr_hi = b_ss_cacr_hi, "ss_cacr_hi");
			chk(a_ss_mmu_tc = b_ss_mmu_tc, "ss_mmu_tc");
			chk(a_ss_mmu_tt0 = b_ss_mmu_tt0, "ss_mmu_tt0");
			chk(a_ss_mmu_tt1 = b_ss_mmu_tt1, "ss_mmu_tt1");
			chk(a_ss_mmu_crp = b_ss_mmu_crp, "ss_mmu_crp");
			chk(a_ss_mmu_srp = b_ss_mmu_srp, "ss_mmu_srp");
			chk(a_ss_mmu_sr = b_ss_mmu_sr, "ss_mmu_sr");
			chk(a_opc_start = b_opc_start, "opc_start");
			chk(a_opc_out = b_opc_out, "opc_out");
			chk(a_opc_cond = b_opc_cond, "opc_cond");
			chk(a_opc_snd = b_opc_snd, "opc_snd");
			chk(a_opc_dbx = b_opc_dbx, "opc_dbx");
			chk(a_opc_cacr = b_opc_cacr, "opc_cacr");
			chk(a_opc_cacr_wr = b_opc_cacr_wr, "opc_cacr_wr");
			chk(a_opc_caar = b_opc_caar, "opc_caar");
			chk(a_mmu_busy = b_mmu_busy, "mmu_busy");
			if up and a_opc_start = '1' then
				starts := starts + 1;
				a := to_integer(unsigned(a_opc_out(15 downto 6)));
				if seen(a) = '0' then seen(a) := '1'; kinds := kinds + 1; end if;
			end if;
			if up and a_ss_trap_active = '1' then traps := traps + 1; end if;
			if a_ss_halted = '1' then life := 0; end if;
		end loop;
		report "steps " & integer'image(steps) & " waits " & integer'image(waits) & " instructions " & integer'image(starts)
			& " opcode groups " & integer'image(kinds) & "/1024 reads " & integer'image(reads) & " writes " & integer'image(writes)
			& " longs " & integer'image(longs) & " internal " & integer'image(internal) & " traps " & integer'image(traps)
			& " resets " & integer'image(resets) & " garbled " & integer'image(garbled) & " mismatches " & integer'image(bad) severity note;
		if starts = 0 or kinds < 100 or reads = 0 or writes = 0 or internal = 0 or traps = 0 or waits = 0
			or (CPU030_G /= 0 and longs = 0) then
			report "RUN: FAIL (coverage)" severity note;
		elsif bad = 0 then report "RUN: PASS" severity note;
		else report "RUN: FAIL" severity note; end if;
		wait;
	end process;
end architecture;
