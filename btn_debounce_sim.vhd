--------------------------------------------------------------------------
-- Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
-- Engineer:       Pac-Man team, Person B (Player)
-- Create Date:    2026-12-04
-- Design Name:    pacman
-- Module Name:    btn_debounce_sim
-- Project Name:   FPGA Pac-Man (simple version)
-- Target Devices: simulation only (GHDL --std=08 / Vivado simulator)
-- Tool versions:  Vivado 2026.1 (also checked with GHDL, --std=08)
-- Description:
--   Self-checking test bench for btn_debounce (L2, L10: empty entity,
--   clock process, reset process, wait for, assert/report).
--   Three instances, all with PRESCALE = 4 (1 sample every 4 clocks):
--     dut_l : NBTN=2, ACTIVE='0' (active-low pins, like the board)
--     dut_h : NBTN=1, ACTIVE='1' (active-high pin)
--     dut_n : NBTN=1, ACTIVE='0', reset tied to '0' (power-on with
--             no reset at all: no press and no pulse may appear, L3)
--   Checks: no pulse / no press after power-on and reset, no output
--   glitch while the contacts bounce, press seen only after the
--   saturation time, exactly one 1-clock rising_o pulse per real
--   press, hysteresis keeps the state through a short glitch, release
--   seen only after the counter drains, a too-short press is ignored.
--   Any failed assert stops the simulation (severity failure); the
--   final report "PASS" is printed only if every check passed.
-- Dependencies:   IEEE.std_logic_1164, work.pacman_pkg
-- Revision:
-- Revision 0.01 - File Created
-- Additional Comments:
--   Run: see docs/player.md
--------------------------------------------------------------------------
library IEEE;
use IEEE.std_logic_1164.all;
use work.pacman_pkg.all;

entity btn_debounce_sim is
end btn_debounce_sim;

architecture arch of btn_debounce_sim is
    constant PERIOD: time    := 40 ns;     -- about 25 MHz
    constant PRE:    natural := 4;         -- clocks per sample
    constant SAMPLE: time    := PRE*PERIOD;

    signal clock:     std_logic := '0';
    signal reset:     std_logic := '1';
    signal done:      std_logic := '0';

    -- dut_l (active low, 2 buttons)
    signal btn_l:     std_logic_vector(1 downto 0) := "11";
    signal pressed_l: std_logic_vector(1 downto 0);
    signal rising_l:  std_logic_vector(1 downto 0);
    -- dut_h (active high, 1 button)
    signal btn_h:     std_logic_vector(0 downto 0) := "0";
    signal pressed_h: std_logic_vector(0 downto 0);
    signal rising_h:  std_logic_vector(0 downto 0);
    -- dut_n (no reset, active low, 1 button)
    signal btn_n:     std_logic_vector(0 downto 0) := "1";
    signal pressed_n: std_logic_vector(0 downto 0);
    signal rising_n:  std_logic_vector(0 downto 0);

    -- Monitor counters
    signal rise_cnt0:  natural := 0;   -- rising_l(0) pulses
    signal rise_cnt1:  natural := 0;   -- rising_l(1) pulses
    signal rise_cnth:  natural := 0;   -- rising_h(0) pulses
    signal rise_cntn:  natural := 0;   -- rising_n(0) pulses
    signal edges0:     natural := 0;   -- changes of pressed_l(0)
    signal edgesh:     natural := 0;   -- changes of pressed_h(0)
    signal edgesn:     natural := 0;   -- changes of pressed_n(0)
begin

    dut_l: btn_debounce
        generic map(NBTN => 2, ACTIVE => '0', PRESCALE => PRE)
        port map(clock_i => clock, reset_i => reset, buttons_i => btn_l,
                 pressed_o => pressed_l, rising_o => rising_l);

    dut_h: btn_debounce
        generic map(NBTN => 1, ACTIVE => '1', PRESCALE => PRE)
        port map(clock_i => clock, reset_i => reset, buttons_i => btn_h,
                 pressed_o => pressed_h, rising_o => rising_h);

    dut_n: btn_debounce
        generic map(NBTN => 1, ACTIVE => '0', PRESCALE => PRE)
        port map(clock_i => clock, reset_i => '0', buttons_i => btn_n,
                 pressed_o => pressed_n, rising_o => rising_n);

    -- Clock process (stops when the test is done)
    process
    begin
        if (done = '1') then
            wait;
        end if;
        clock <= '0';
        wait for PERIOD/2;
        clock <= '1';
        wait for PERIOD/2;
    end process;

    -- Reset process: release between clock edges (L2, L10)
    process
    begin
        reset <= '1';
        wait for 2.5*PERIOD;
        reset <= '0';
        wait;
    end process;

    ----------------------------------------------------------------------
    -- Monitor: count pulses and level changes, check pulse width
    ----------------------------------------------------------------------
    process(clock)
        variable last_r0: std_logic := '0';
        variable last_r1: std_logic := '0';
        variable last_rh: std_logic := '0';
        variable last_p0: std_logic := '0';
        variable last_ph: std_logic := '0';
        variable last_pn: std_logic := '0';
    begin
        if rising_edge(clock) then
            -- A rising_o pulse must last exactly one clock
            assert not (rising_l(0) = '1' and last_r0 = '1')
                report "rising_o(0) longer than 1 clock" severity failure;
            assert not (rising_l(1) = '1' and last_r1 = '1')
                report "rising_o(1) longer than 1 clock" severity failure;
            assert not (rising_h(0) = '1' and last_rh = '1')
                report "rising_h longer than 1 clock" severity failure;
            -- rising_o may only pulse while pressed_o is '1'
            assert not (rising_l(0) = '1' and pressed_l(0) = '0')
                report "pulse without press (0)" severity failure;
            if (rising_l(0) = '1') then
                rise_cnt0 <= rise_cnt0+1;
            end if;
            if (rising_l(1) = '1') then
                rise_cnt1 <= rise_cnt1+1;
            end if;
            if (rising_h(0) = '1') then
                rise_cnth <= rise_cnth+1;
            end if;
            if (rising_n(0) = '1') then
                rise_cntn <= rise_cntn+1;
            end if;
            if (pressed_l(0) /= last_p0) then
                edges0 <= edges0+1;
            end if;
            if (pressed_h(0) /= last_ph) then
                edgesh <= edgesh+1;
            end if;
            if (pressed_n(0) /= last_pn) then
                edgesn <= edgesn+1;
            end if;
            last_r0 := rising_l(0);
            last_r1 := rising_l(1);
            last_rh := rising_h(0);
            last_p0 := pressed_l(0);
            last_ph := pressed_h(0);
            last_pn := pressed_n(0);
        end if;
    end process;

    ----------------------------------------------------------------------
    -- Stimulus and checks
    ----------------------------------------------------------------------
    process
        -- Bouncy transition of btn_l(0) towards level v: the contact
        -- toggles 6 times (30..100 ns each, faster than one sample)
        procedure bounce_l0(v: std_logic) is
        begin
            btn_l(0) <= v;      wait for 30 ns;
            btn_l(0) <= not v;  wait for 50 ns;
            btn_l(0) <= v;      wait for 70 ns;
            btn_l(0) <= not v;  wait for 40 ns;
            btn_l(0) <= v;      wait for 100 ns;
            btn_l(0) <= not v;  wait for 60 ns;
            btn_l(0) <= v;      -- now stable
        end procedure;
    begin
        -- 1. Power-on / reset: nothing may happen
        wait for 40*SAMPLE;
        assert pressed_l = "00" and pressed_h = "0" and pressed_n = "0"
            report "pressed after power-on" severity failure;
        assert rise_cnt0 = 0 and rise_cnt1 = 0 and rise_cnth = 0 and
               rise_cntn = 0
            report "rising pulse after power-on/reset" severity failure;
        report "1. power-on/reset: no press, no pulse  ok";

        -- 2. Bouncy press of button 0 (active low)
        bounce_l0('0');
        wait for 12*SAMPLE;
        assert pressed_l(0) = '0'
            report "press seen before saturation time" severity failure;
        assert edges0 = 0
            report "pressed_o glitched during bounce" severity failure;
        wait for 8*SAMPLE;
        assert pressed_l(0) = '1'
            report "press not seen after 20 samples" severity failure;
        assert rise_cnt0 = 1 and edges0 = 1
            report "expected exactly one pulse/edge" severity failure;
        report "2. bouncy press: one clean press, one pulse  ok";

        -- 3. Hysteresis: 3-sample glitch to released while held
        btn_l(0) <= '1';
        wait for 3*SAMPLE;
        btn_l(0) <= '0';
        wait for 20*SAMPLE;
        assert pressed_l(0) = '1' and edges0 = 1 and rise_cnt0 = 1
            report "hysteresis failed (glitch while held)"
            severity failure;
        report "3. glitch while held ignored (hysteresis)  ok";

        -- 4. Bouncy release
        bounce_l0('1');
        wait for 12*SAMPLE;
        assert pressed_l(0) = '1'
            report "release seen before counter drained" severity failure;
        wait for 8*SAMPLE;
        assert pressed_l(0) = '0' and edges0 = 2
            report "release not seen after 20 samples" severity failure;
        assert rise_cnt0 = 1
            report "pulse on release" severity failure;
        report "4. bouncy release: one clean release, no pulse  ok";

        -- 5. Too-short press (6 samples) is ignored
        btn_l(0) <= '0';
        wait for 6*SAMPLE;
        btn_l(0) <= '1';
        wait for 25*SAMPLE;
        assert pressed_l(0) = '0' and edges0 = 2 and rise_cnt0 = 1
            report "short press not ignored" severity failure;
        report "5. 6-sample press ignored  ok";

        -- 6. Second real press -> second pulse; then release
        bounce_l0('0');
        wait for 20*SAMPLE;
        assert pressed_l(0) = '1' and rise_cnt0 = 2
            report "second press failed" severity failure;
        bounce_l0('1');
        wait for 20*SAMPLE;
        assert pressed_l(0) = '0' and edges0 = 4 and rise_cnt0 = 2
            report "second release failed" severity failure;
        report "6. second press: second pulse  ok";

        -- 7. Button 1 is independent
        assert rise_cnt1 = 0 and pressed_l(1) = '0'
            report "button 1 disturbed by button 0" severity failure;
        btn_l(1) <= '0';
        wait for 20*SAMPLE;
        assert pressed_l(1) = '1' and rise_cnt1 = 1 and
               pressed_l(0) = '0' and rise_cnt0 = 2
            report "button 1 press failed" severity failure;
        btn_l(1) <= '1';
        wait for 20*SAMPLE;
        assert pressed_l(1) = '0' and rise_cnt1 = 1
            report "button 1 release failed" severity failure;
        report "7. button 1 independent  ok";

        -- 8. ACTIVE='1' instance: bouncy press and release
        btn_h(0) <= '1'; wait for 50 ns;
        btn_h(0) <= '0'; wait for 70 ns;
        btn_h(0) <= '1'; wait for 30 ns;
        btn_h(0) <= '0'; wait for 90 ns;
        btn_h(0) <= '1';
        wait for 12*SAMPLE;
        assert pressed_h(0) = '0'
            report "ACTIVE=1: press too early" severity failure;
        wait for 8*SAMPLE;
        assert pressed_h(0) = '1' and rise_cnth = 1 and edgesh = 1
            report "ACTIVE=1: press failed" severity failure;
        btn_h(0) <= '0';
        wait for 20*SAMPLE;
        assert pressed_h(0) = '0' and rise_cnth = 1 and edgesh = 2
            report "ACTIVE=1: release failed" severity failure;
        report "8. ACTIVE='1' instance  ok";

        -- 9. Instance without reset never glitched
        assert rise_cntn = 0 and edgesn = 0 and pressed_n(0) = '0'
            report "power-on glitch without reset" severity failure;
        report "9. no reset: no power-on press or pulse  ok";

        report "btn_debounce_sim: PASS (all 9 checks)";
        done <= '1';
        wait;
    end process;

end arch;
