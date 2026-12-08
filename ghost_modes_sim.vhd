--------------------------------------------------------------------------
-- Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
-- Engineer:       Daniel Guo (Ghosts)
-- Create Date:    2026-12-08
-- Design Name:    pacman
-- Module Name:    ghost_modes_sim
-- Project Name:   FPGA Pac-Man
-- Target Devices: simulation only
-- Tool versions:  Vivado 2025.1 simulator (--2008)
-- Description:
--   Self-checking tests of single ghosts (Lecture 10 style).
--   T1 tunnel: a Pinky started at tile (1,10) of maze 0, in scatter
--      mode (scatter_i='1', target corner (0,0)) so there is no mode
--      switch after reset and so no forced reversal.  Must go left,
--      reach x=0 and wrap to x=638.  Every move is 2 px the short way
--      round.
-- Dependencies:   pacman_pkg, ghost
-- Revision:
-- Revision 0.01 - File Created
--------------------------------------------------------------------------
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.pacman_pkg.all;

entity ghost_modes_sim is
end ghost_modes_sim;

architecture arch of ghost_modes_sim is
    constant PERIOD:     time    := 40 ns;
    constant TICK_EVERY: natural := 8;

    signal clock:   std_logic := '0';
    signal reset:   std_logic := '1';
    signal done:    boolean   := false;
    signal tick:    std_logic := '0';
    signal tx, ty:  std_logic_vector(9 downto 0);   -- tunnel ghost

    function px(t: natural) return std_logic_vector is
    begin
        return std_logic_vector(to_unsigned(t*TILE_SIZE, 10));
    end function;
begin
    u_tunnel: ghost
        generic map(START_COL => 1, START_ROW => 10, PERSONALITY => 1)
        port map(
            clock_i => clock, reset_i => reset, tick_i => tick,
            enable_i => '1', respawn_i => '0', maze_i => "00",
            pac_x_i => px(0), pac_y_i => px(10), pac_dir_i => DIR_LEFT,
            scatter_i => '1',
            blinky_x_i => px(0), blinky_y_i => px(10),
            ghost_x_o => tx, ghost_y_o => ty);

    process
    begin
        if done then
            wait;
        end if;
        clock <= '1';
        wait for PERIOD/2;
        clock <= '0';
        wait for PERIOD/2;
    end process;

    process
    begin
        reset <= '1';
        wait for 3.25*PERIOD;
        reset <= '0';
        wait;
    end process;

    process(clock)
        variable cnt: natural range 0 to TICK_EVERY-1 := 0;
    begin
        if rising_edge(clock) then
            if (cnt = TICK_EVERY-1) then
                cnt  := 0;
                tick <= '1';
            else
                cnt  := cnt + 1;
                tick <= '0';
            end if;
        end if;
    end process;

    process
        variable errors:  natural := 0;
        variable checks:  natural := 0;
        variable x, prev: integer;
        variable d:       integer;
        variable seen0:   boolean := false;
        variable wrapped: boolean := false;

        procedure check(cond: boolean; msg: string) is
        begin
            checks := checks + 1;
            if (not cond) then
                errors := errors + 1;
                report "CHECK FAILED: " & msg severity error;
            end if;
        end procedure;
    begin
        wait until reset = '0';
        report "T1: tunnel wrap";
        prev := to_integer(unsigned(tx));
        for i in 1 to 100*TICK_EVERY loop
            wait until rising_edge(clock);
            x := to_integer(unsigned(tx));
            d := abs(x - prev);
            if (d > SCREEN_W/2) then
                d := SCREEN_W - d;
            end if;
            check((d = 0) or (d = 2), "tunnel ghost step " & integer'image(d));
            check(to_integer(unsigned(ty)) = 10*TILE_SIZE,
                  "tunnel ghost left row 10");
            if (x = 0) then
                seen0 := true;
            end if;
            if seen0 and (prev = 0) and (x = SCREEN_W-2) then
                wrapped := true;
            end if;
            prev := x;
        end loop;
        check(wrapped, "tunnel ghost did not wrap from x=0 to x=638");

        if (errors = 0) then
            report "ghost_modes_sim: PASS (" & integer'image(checks) &
                   " checks)";
        else
            report "ghost_modes_sim: FAIL (" & integer'image(errors) &
                   " of " & integer'image(checks) & " checks failed)"
                severity error;
        end if;
        done <= true;
        wait;
    end process;
end arch;
