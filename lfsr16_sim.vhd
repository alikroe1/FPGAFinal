--------------------------------------------------------------------------
-- Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
-- Engineer:       Person C (Ghosts)
-- Create Date:    2026-12-04
-- Design Name:    pacman
-- Module Name:    lfsr16_sim
-- Project Name:   FPGA Pac-Man (simple version)
-- Target Devices: Simulation only
-- Tool versions:  GHDL, --std=08 (also Vivado simulator)
-- Description:
--   Self-checking testbench for lfsr16 (Lecture 10 style).
--   1. After reset the value is SEED.
--   2. With enable_i='0' the value does not change.
--   3. Stepping from SEED, the value is never 0 and first returns to
--      SEED after exactly 65535 steps (maximal length 2^16-1).
--   4. An asynchronous reset in the middle of a run reloads SEED.
-- Dependencies:   lfsr16
-- Revision:
-- Revision 0.01 - File Created
-- Additional Comments:
--   Run: ghdl -r --std=08 lfsr16_sim
--------------------------------------------------------------------------
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

entity lfsr16_sim is
end lfsr16_sim;

architecture arch of lfsr16_sim is

    component lfsr16
        generic(
            SEED: std_logic_vector(15 downto 0) := x"ACE1"
        );
        port(
            clock_i:  in  std_logic;
            reset_i:  in  std_logic;
            enable_i: in  std_logic;
            value_o:  out std_logic_vector(15 downto 0)
        );
    end component;

    constant period:  time := 40 ns;
    constant SEED:    std_logic_vector(15 downto 0) := x"ACE1";
    constant MAX_LEN: natural := 65535;

    signal clock:  std_logic := '0';
    signal reset:  std_logic := '1';
    signal enable: std_logic := '0';
    signal value:  std_logic_vector(15 downto 0);
    signal done:   boolean := false;

begin

    uut: lfsr16
        generic map(SEED => SEED)
        port map(
            clock_i  => clock,
            reset_i  => reset,
            enable_i => enable,
            value_o  => value
        );

    -- Clock process (stops when the test is finished)
    process
    begin
        if done then
            wait;
        end if;
        clock <= '1';
        wait for period/2;
        clock <= '0';
        wait for period/2;
    end process;

    -- Reset and stimulus process.  Signals change in the middle of the
    -- low clock phase, never on a rising edge.
    process
        variable steps:  natural;
        variable errors: natural := 0;
    begin
        reset  <= '1';
        enable <= '0';
        wait for 2.75*period;      -- release away from a clock edge
        reset  <= '0';

        -- 1. reset value
        assert value = SEED report "Reset did not load SEED"
            severity error;
        if value /= SEED then errors := errors + 1; end if;

        -- 2. hold with enable='0'
        wait for 5*period;
        assert value = SEED report "Value changed with enable='0'"
            severity error;
        if value /= SEED then errors := errors + 1; end if;

        -- 3. period: count steps until SEED comes back
        enable <= '1';
        steps  := 0;
        loop
            wait until rising_edge(clock);
            wait for period/4;     -- let the new value settle
            steps := steps + 1;
            if value = x"0000" then
                report "LFSR reached the all-zeros state" severity error;
                errors := errors + 1;
                exit;
            end if;
            exit when (value = SEED) or (steps > MAX_LEN);
        end loop;
        assert steps = MAX_LEN
            report "Wrong period: " & integer'image(steps)
            severity error;
        if steps /= MAX_LEN then errors := errors + 1; end if;
        report "Period measured: " & integer'image(steps) & " steps";

        -- 4. async reset in the middle of a run
        for i in 1 to 1000 loop
            wait until rising_edge(clock);
        end loop;
        wait for period/4;
        assert value /= SEED report "Expected value away from SEED"
            severity error;
        reset <= '1';
        wait for 1 ns;             -- asynchronous: no clock edge needed
        assert value = SEED report "Async reset did not reload SEED"
            severity error;
        if value /= SEED then errors := errors + 1; end if;
        wait for period;
        reset <= '0';
        wait for 2*period;

        if errors = 0 then
            report "lfsr16_sim: PASS (period 65535, never 0, "
                 & "reset reloads SEED)";
        else
            report "lfsr16_sim: FAIL, " & integer'image(errors)
                 & " error(s)" severity error;
        end if;
        done <= true;
        wait;
    end process;

end arch;
