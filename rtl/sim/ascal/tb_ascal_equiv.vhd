-- sys/ascal.vhd's local retimings (ascal_local.patch) change no pixel and no
-- clock: the patched scaler and the upstream one it was made from, which run.sh
-- gets back by reversing the patch, side by side on the same random video,
-- filter coefficients and memory, compared on every output, every clock of
-- every domain. One configuration per run (generics); run.sh lists them.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity tb_ascal_equiv is
	generic (MODE_G : natural := 12; HAD_G : natural := 0; VAD_G : natural := 0; CE_G : natural := 0; FB_G : natural := 0;
	         VRR_G : natural := 0; OH_G : natural := 72; OV_G : natural := 50; SEED_G : positive := 1;
	         SWB_G : natural := 0;                    -- 1: black frames after a resolution switch
	         FMT_G : natural := 4;                    -- framebuffer format: 3 = 8 bpp palette, +16 = B and R swapped
	         FRAMES_G : natural := 8);
end entity;

architecture sim of tb_ascal_equiv is
	constant HT : natural := OH_G + 56;
	constant VT : natural := OV_G + 7;
	signal i_clk, o_clk, avl_clk, poly_clk : std_logic := '0';
	signal i_r, i_g, i_b : unsigned(7 downto 0) := x"00";
	signal i_hs, i_vs, i_de, o_ce, run, poly_wr, reset_na, avl_wait, avl_rdv, vrr : std_logic := '0';
	signal go, done : boolean := false;
	signal fb_ena, swb : std_logic;
	signal pal_a : unsigned(6 downto 0) := (others => '0');
	signal pal_dw : unsigned(47 downto 0) := (others => '0');
	signal poly_dw : unsigned(9 downto 0) := (others => '0');
	signal poly_a : unsigned(11 downto 0) := (others => '0');
	signal avl_rd : std_logic_vector(127 downto 0) := (others => '0');
	signal oclks, bad_o, bad_a, bad_i, de_n, lit, sat0, satf, mids, brd_n, frames, nr_n, bad_f, eq_n, gt_n : natural := 0;
	signal a_i_hdmax, b_i_hdmax : natural range 0 to 4095;
	signal a_i_vdmax, b_i_vdmax : natural range 0 to 4095;
	signal a_o_r, b_o_r : unsigned(7 downto 0);
	signal a_o_g, b_o_g : unsigned(7 downto 0);
	signal a_o_b, b_o_b : unsigned(7 downto 0);
	signal a_o_hs, b_o_hs : std_logic;
	signal a_o_vs, b_o_vs : std_logic;
	signal a_o_de, b_o_de : std_logic;
	signal a_o_vbl, b_o_vbl : std_logic;
	signal a_o_brd, b_o_brd : std_logic;
	signal a_avl_burstcount, b_avl_burstcount : std_logic_vector(7 downto 0);
	signal a_avl_writedata, b_avl_writedata : std_logic_vector(127 downto 0);
	signal a_avl_address, b_avl_address : std_logic_vector(27 downto 0);
	signal a_avl_write, b_avl_write : std_logic;
	signal a_avl_read, b_avl_read : std_logic;
	signal a_avl_byteenable, b_avl_byteenable : std_logic_vector(15 downto 0);
	type mem_t is array(0 to 16383) of std_logic_vector(127 downto 0);
begin
	i_clk    <= not i_clk after 6 ns when not done;
	o_clk    <= not o_clk after 3.5 ns when not done;
	avl_clk  <= not avl_clk after 5 ns when not done;
	poly_clk <= not poly_clk after 2 ns when not done and not go;
	vrr <= '1' when VRR_G /= 0 else '0';
	swb <= '1' when SWB_G /= 0 else '0';
	fb_ena <= '1' when FB_G /= 0 else '0';
	-- the palette, both halves of a word different; poly_clk stops at go
	process(poly_clk)
		variable s1 : positive := 11; variable s2 : positive := 12; variable r : real;
	begin
		if rising_edge(poly_clk) then
			pal_a <= pal_a + 1;
			for b in 0 to 5 loop
				uniform(s1, s2, r); pal_dw(8*b+7 downto 8*b) <= to_unsigned(integer(floor(r * 256.0)), 8);
			end loop;
		end if;
	end process;
	ua : entity work.ascal_ref
		generic map (RAMBASE => x"20000000", RAMSIZE => x"00080000", PALETTE2 => false, FRAC => 8, N_DW => 128, N_AW => 28)
		port map (i_r => i_r, i_g => i_g, i_b => i_b, i_hs => i_hs, i_vs => i_vs, i_fl => '0', i_de => i_de, i_ce => '1', i_clk => i_clk,
			o_ce => o_ce, o_clk => o_clk, o_border => x"123456", o_fb_ena => fb_ena, o_fb_hsize => FB_G, o_fb_vsize => 40, pal1_clk => poly_clk, pal1_a => pal_a, pal1_dw => pal_dw, pal1_wr => '1', o_fb_format => to_unsigned(FMT_G, 6), o_fb_base => x"20000000", o_fb_stride => to_unsigned(256, 14), run => run, swblack => swb, mode => to_unsigned(MODE_G, 5),
			htotal => HT, hsstart => OH_G + 20, hsend => OH_G + 30, hdisp => OH_G, hmin => 4, hmax => OH_G - 5,
			vtotal => VT, vsstart => OV_G + 3, vsend => OV_G + 5, vdisp => OV_G, vmin => 2, vmax => OV_G - 3,
			vrr => vrr, vrrmax => VT + 12, poly_clk => poly_clk, poly_dw => poly_dw, poly_a => poly_a, poly_wr => poly_wr,
			avl_clk => avl_clk, avl_waitrequest => avl_wait, avl_readdata => avl_rd, avl_readdatavalid => avl_rdv, reset_na => reset_na,
			i_hdmax => a_i_hdmax, i_vdmax => a_i_vdmax, o_r => a_o_r, o_g => a_o_g, o_b => a_o_b, o_hs => a_o_hs, o_vs => a_o_vs, o_de => a_o_de, o_vbl => a_o_vbl, o_brd => a_o_brd, avl_burstcount => a_avl_burstcount, avl_writedata => a_avl_writedata, avl_address => a_avl_address, avl_write => a_avl_write, avl_read => a_avl_read, avl_byteenable => a_avl_byteenable);
	ub : entity work.ascal
		generic map (RAMBASE => x"20000000", RAMSIZE => x"00080000", PALETTE2 => false, FRAC => 8, N_DW => 128, N_AW => 28)
		port map (i_r => i_r, i_g => i_g, i_b => i_b, i_hs => i_hs, i_vs => i_vs, i_fl => '0', i_de => i_de, i_ce => '1', i_clk => i_clk,
			o_ce => o_ce, o_clk => o_clk, o_border => x"123456", o_fb_ena => fb_ena, o_fb_hsize => FB_G, o_fb_vsize => 40, pal1_clk => poly_clk, pal1_a => pal_a, pal1_dw => pal_dw, pal1_wr => '1', o_fb_format => to_unsigned(FMT_G, 6), o_fb_base => x"20000000", o_fb_stride => to_unsigned(256, 14), run => run, swblack => swb, mode => to_unsigned(MODE_G, 5),
			htotal => HT, hsstart => OH_G + 20, hsend => OH_G + 30, hdisp => OH_G, hmin => 4, hmax => OH_G - 5,
			vtotal => VT, vsstart => OV_G + 3, vsend => OV_G + 5, vdisp => OV_G, vmin => 2, vmax => OV_G - 3,
			vrr => vrr, vrrmax => VT + 12, poly_clk => poly_clk, poly_dw => poly_dw, poly_a => poly_a, poly_wr => poly_wr,
			avl_clk => avl_clk, avl_waitrequest => avl_wait, avl_readdata => avl_rd, avl_readdatavalid => avl_rdv, reset_na => reset_na,
			i_hdmax => b_i_hdmax, i_vdmax => b_i_vdmax, o_r => b_o_r, o_g => b_o_g, o_b => b_o_b, o_hs => b_o_hs, o_vs => b_o_vs, o_de => b_o_de, o_vbl => b_o_vbl, o_brd => b_o_brd, avl_burstcount => b_avl_burstcount, avl_writedata => b_avl_writedata, avl_address => b_avl_address, avl_write => b_avl_write, avl_read => b_avl_read, avl_byteenable => b_avl_byteenable);

	-- coefficients, then reset off, then the output clock enable: ascal's
	-- timing parameters are registered by then
	process
		variable s1 : positive := SEED_G; variable s2 : positive := SEED_G + 77; variable r : real; variable v : integer;
	begin
		wait until rising_edge(poly_clk);
		for tab in 0 to 3 loop
			if (tab /= 2 or HAD_G /= 0) and (tab /= 3 or VAD_G /= 0) then
				for i in 0 to 1023 loop
					uniform(s1, s2, r);
					if i mod 64 < 48 then                       -- a plausible filter: about 1.0 in all
						v := integer(r * 60.0) - 30;
						if i mod 4 = 1 or i mod 4 = 2 then v := v + 64; end if;
						v := v * 2;
					else v := integer(r * 1023.0) - 512; end if; -- and wild ones, to saturate
					poly_dw <= unsigned(to_signed(v, 10)); poly_a <= to_unsigned(tab * 1024 + i, 12); poly_wr <= '1';
					wait until rising_edge(poly_clk);
				end loop;
			end if;
		end loop;
		poly_wr <= '0';
		for i in 0 to 4 loop wait until rising_edge(poly_clk); end loop;
		reset_na <= '1'; run <= '1';
		wait for 100 ns; go <= true; wait;
	end process;

	-- input video, 48 x 32 of noise, flat patches and full scale
	process
		variable s1 : positive := SEED_G + 5; variable s2 : positive := 99; variable r : real; variable c : natural;
	begin
		wait until go;
		loop
			for y in 0 to 39 loop for x in 0 to 71 loop
				wait until rising_edge(i_clk);
				i_de <= '0'; i_hs <= '0'; i_vs <= '0';
				if x < 48 and y < 32 then
					i_de <= '1'; uniform(s1, s2, r); c := integer(floor(r * 16777216.0)) mod 16777216;
					if (x / 8 + y / 8) mod 4 = 0 then c := 16777215; elsif (x / 8 + y / 8) mod 4 = 1 and x mod 8 /= 0 then null; end if;
					if (x / 8 + y / 8) mod 4 /= 1 or x mod 8 = 0 then
						i_r <= to_unsigned(c / 65536, 8); i_g <= to_unsigned((c / 256) mod 256, 8); i_b <= to_unsigned(c mod 256, 8);
					end if;
				end if;
				if x >= 56 and x < 62 then i_hs <= '1'; end if;
				if y >= 35 and y < 37 then i_vs <= '1'; end if;
			end loop; end loop;
		end loop;
	end process;

	-- the DDR3: driven by the reference's port, answering both
	process(avl_clk)
		variable m : mem_t := (others => (others => '0'));
		variable s1 : positive := 7; variable s2 : positive := SEED_G; variable r : real;
		variable wn, wa, rn, ra, lat : natural := 0;
		impure function idx(a : natural) return natural is begin return (a mod 4096) + 4096 * ((a / 32768) mod 4); end function;
	begin
		if rising_edge(avl_clk) then
			avl_rdv <= '0'; uniform(s1, s2, r);
			if a_avl_write = '1' and avl_wait = '0' then
				if wn = 0 then wa := to_integer(unsigned(a_avl_address)); wn := to_integer(unsigned(a_avl_burstcount)); end if;
				-- to_01: the capture side's RAM starts undefined
				for i in 0 to 15 loop
					if a_avl_byteenable(i) = '1' then m(idx(wa))(8*i+7 downto 8*i) := std_logic_vector(to_01(unsigned(a_avl_writedata(8*i+7 downto 8*i)))); end if;
				end loop;
				wa := wa + 1; wn := wn - 1;
			end if;
			if a_avl_read = '1' and avl_wait = '0' then
				ra := to_integer(unsigned(a_avl_address)); rn := to_integer(unsigned(a_avl_burstcount)); lat := 6;
			elsif lat > 0 then lat := lat - 1;
			elsif rn > 0 and r > 0.1 then
				avl_rdv <= '1'; avl_rd <= m(idx(ra)); ra := ra + 1; rn := rn - 1;
			end if;
			if r < 0.1 or rn > 0 then avl_wait <= '1'; else avl_wait <= '0'; end if;
			if a_avl_burstcount /= b_avl_burstcount or a_avl_writedata /= b_avl_writedata or a_avl_address /= b_avl_address or a_avl_write /= b_avl_write or a_avl_read /= b_avl_read or a_avl_byteenable /= b_avl_byteenable then
				bad_a <= bad_a + 1; end if;
		end if;
	end process;

	-- the last-line flags against the comparisons they replace, wherever the
	-- picture is on screen: a tap that is wrong for one line can go unseen in
	-- the pixels. (fb_wide is there for the horizontal accumulator and starves before the
	-- last line, so it need not reach one.)
	flags : block
		alias acpt is << signal .tb_ascal_equiv.ub.o_vacpt : unsigned(11 downto 0) >>;
		alias iv   is << signal .tb_ascal_equiv.ub.o_ivsize : natural range 0 to 4095 >>;
		alias fgt  is << signal .tb_ascal_equiv.ub.o_vacpt_gt : boolean >>;
		alias feq  is << signal .tb_ascal_equiv.ub.o_vacpt_eq : boolean >>;
		alias nr   is << signal .tb_ascal_equiv.ub.o_newres : integer range 0 to 3 >>;
		alias nrz  is << signal .tb_ascal_equiv.ub.o_newres_nz : std_logic >>;
	begin
	process(o_clk)
	begin
		-- black frames left, and the flag that says so
		if rising_edge(o_clk) and go then
			if (nrz = '1') /= (nr > 0) then bad_f <= bad_f + 1; end if;
			if nr = 1 then nr_n <= nr_n + 1; end if;
		end if;
		if rising_edge(o_clk) and b_o_de = '1' and b_o_brd = '0' and frames >= 1 then
			if fgt /= (to_integer(acpt) > iv) or feq /= (to_integer(acpt) = iv) then bad_f <= bad_f + 1; end if;
			if fgt then gt_n <= gt_n + 1; end if;
			if feq then eq_n <= eq_n + 1; end if;
		end if;
	end process;
	end block;

	process(i_clk) begin
		if rising_edge(i_clk) and (a_i_hdmax /= b_i_hdmax or a_i_vdmax /= b_i_vdmax) then bad_i <= bad_i + 1; end if;
	end process;

	process(o_clk)
		variable s1 : positive := 3; variable s2 : positive := 4; variable r : real; variable vs_d : std_logic := '0';
	begin
		if rising_edge(o_clk) then
			if go then
				uniform(s1, s2, r);
				if CE_G = 0 or r < 0.6 then o_ce <= '1'; else o_ce <= '0'; end if;
				oclks <= oclks + 1;
			end if;
			-- not the first 40 clocks: registers nothing has loaded yet
			if oclks > 40 and (std_logic_vector(a_o_r) /= std_logic_vector(b_o_r) or std_logic_vector(a_o_g) /= std_logic_vector(b_o_g) or std_logic_vector(a_o_b) /= std_logic_vector(b_o_b) or a_o_hs /= b_o_hs or a_o_vs /= b_o_vs or a_o_de /= b_o_de or a_o_vbl /= b_o_vbl or a_o_brd /= b_o_brd) then
				bad_o <= bad_o + 1;
				if bad_o < 5 then report "MISMATCH video, clock " & integer'image(oclks) severity note; end if;
			end if;
			if a_o_de = '1' and a_o_brd = '0' and frames >= 1 then
				de_n <= de_n + 1;
				if a_o_r = x"00" then sat0 <= sat0 + 1; elsif a_o_r = x"FF" then satf <= satf + 1; else mids <= mids + 1; end if;
			end if;
			if a_o_brd = '1' and a_o_de = '1' then brd_n <= brd_n + 1; end if;
			if a_o_vs = '1' and vs_d = '0' then
				frames <= frames + 1;
				if frames + 1 = FRAMES_G then
					done <= true;
					report "clocks " & integer'image(oclks) & " pixels " & integer'image(de_n) & " black " & integer'image(sat0) & " full " & integer'image(satf)
						& " between " & integer'image(mids) & " border " & integer'image(brd_n) & " mismatches: video " & integer'image(bad_o)
						& " flags " & integer'image(bad_f) & " (gt " & integer'image(gt_n) & " eq " & integer'image(eq_n) & ")"
						& " memory " & integer'image(bad_a) & " input " & integer'image(bad_i) severity note;
					if bad_o + bad_a + bad_i + bad_f > 0 then report "RUN: FAIL" severity note;
					elsif (SWB_G /= 0 and nr_n = 0) or (FB_G < 1000 and (gt_n = 0 or eq_n = 0)) or mids < 500 or brd_n = 0 or (MODE_G mod 8 = 4 and (sat0 = 0 or satf = 0)) then report "RUN: FAIL (coverage)" severity note;
					else report "RUN: PASS" severity note; end if;
				end if;
			end if;
			vs_d := a_o_vs;
		end if;
	end process;
end architecture;
