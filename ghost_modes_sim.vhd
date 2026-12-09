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
--   T2 frightened: four ghosts (as in pacman_top, random targets from
--      a real lfsr16).  After 200 normal ticks, power_i: mode_o goes to
--      GM_FRIGHT, each ghost moves exactly 20 times in 40 ticks, and
--      they visit at least 8 different tiles in 600 ticks.
--   T3 fright_i = '0' returns every frightened ghost to GM_NORMAL.
--   T4 eaten: power_i then eaten_i(k): mode GM_EATEN, 40 moves in 40
--      ticks, power_i is ignored, and within 3000 ticks (3000*
--      TICK_EVERY clocks) the ghost is back on its start tile with
--      GM_NORMAL.
--   T5 respawn_i returns every ghost to GM_NORMAL.
-- Dependencies:   pacman_pkg, ghost
-- Revision:
-- Revision 0.03 - Fixed T4 comment: the loop bound is 3000 ticks
--                 (3000*TICK_EVERY clocks), not 3000 clocks
-- Revision 0.02 - T2..T5 for frightened and eaten modes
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

    signal enable:   std_logic := '0';
    signal respawn:  std_logic := '0';
    signal power:    std_logic := '0';
    signal fright:   std_logic := '0';
    signal eaten:    std_logic_vector(NUM_GHOSTS-1 downto 0)
                     := (others => '0');
    signal rand:     std_logic_vector(15 downto 0);
    signal gx, gy:   std_logic_vector(10*NUM_GHOSTS-1 downto 0);
    signal gmode:    std_logic_vector(2*NUM_GHOSTS-1 downto 0);
    type nat_g_t is array (0 to NUM_GHOSTS-1) of natural;
    signal moves:    nat_g_t := (others => 0);   -- position changes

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
            power_i => '0', fright_i => '0', eaten_i => '0',
            rand_i => (others => '0'),
            blinky_x_i => px(0), blinky_y_i => px(10),
            ghost_x_o => tx, ghost_y_o => ty, mode_o => open);

    u_rand: lfsr16
        port map(clock_i => clock, reset_i => reset, enable_i => '1',
                 value_o => rand);

    g_ghost: for k in 0 to NUM_GHOSTS-1 generate
        u_ghost: ghost
            generic map(START_COL => GHOST_START_COL(k),
                        START_ROW => GHOST_START_ROW(k),
                        PERSONALITY => k)
            port map(
                clock_i => clock, reset_i => reset, tick_i => tick,
                enable_i => enable, respawn_i => respawn, maze_i => "00",
                pac_x_i => px(PAC_START_COL), pac_y_i => px(PAC_START_ROW),
                pac_dir_i => DIR_LEFT, scatter_i => '0',
                power_i => power, fright_i => fright, eaten_i => eaten(k),
                rand_i => rand,
                blinky_x_i => gx(9 downto 0), blinky_y_i => gy(9 downto 0),
                ghost_x_o => gx(10*k+9 downto 10*k),
                ghost_y_o => gy(10*k+9 downto 10*k),
                mode_o => gmode(2*k+1 downto 2*k));
    end generate;

    -- count position changes of each ghost
    process(clock)
        variable ox, oy: std_logic_vector(10*NUM_GHOSTS-1 downto 0)
                         := (others => '0');
    begin
        if rising_edge(clock) then
            for k in 0 to NUM_GHOSTS-1 loop
                if (gx(10*k+9 downto 10*k) /= ox(10*k+9 downto 10*k)) or
                   (gy(10*k+9 downto 10*k) /= oy(10*k+9 downto 10*k)) then
                    moves(k) <= moves(k) + 1;
                end if;
            end loop;
            ox := gx;
            oy := gy;
        end if;
    end process;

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

        variable m0:      nat_g_t;
        variable n:       natural;
        type visit_t is array (0 to NUM_TILES-1) of boolean;
        variable visited: visit_t;
        variable ok:      boolean;

        procedure check(cond: boolean; msg: string) is
        begin
            checks := checks + 1;
            if (not cond) then
                errors := errors + 1;
                report "CHECK FAILED: " & msg severity error;
            end if;
        end procedure;

        procedure ticks(k: natural) is
        begin
            for i in 1 to k loop
                wait until rising_edge(clock) and (tick = '1');
            end loop;
            wait for PERIOD/4;
        end procedure;

        procedure pulse(signal s: out std_logic) is
        begin
            s <= '1';
            wait until rising_edge(clock);
            wait for PERIOD/4;
            s <= '0';
        end procedure;

        impure function mode_of(k: natural) return std_logic_vector is
        begin
            return gmode(2*k+1 downto 2*k);
        end function;

        impure function at_start(k: natural) return boolean is
        begin
            return (to_integer(unsigned(gx(10*k+9 downto 10*k))) =
                    GHOST_START_COL(k)*TILE_SIZE) and
                   (to_integer(unsigned(gy(10*k+9 downto 10*k))) =
                    GHOST_START_ROW(k)*TILE_SIZE);
        end function;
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

        report "T2: frightened mode";
        enable <= '1';
        ticks(200);
        for k in 0 to NUM_GHOSTS-1 loop
            check(mode_of(k) = GM_NORMAL, "not normal before power");
        end loop;
        fright <= '1';
        pulse(power);
        for k in 0 to NUM_GHOSTS-1 loop
            check(mode_of(k) = GM_FRIGHT,
                  "ghost " & integer'image(k) & " not frightened");
        end loop;
        ticks(2);                           -- let the reversal happen
        m0 := moves;
        ticks(40);
        for k in 0 to NUM_GHOSTS-1 loop
            check(moves(k) - m0(k) = 20, "frightened ghost " &
                  integer'image(k) & " moved " &
                  integer'image(moves(k) - m0(k)) & " times in 40 ticks");
        end loop;
        visited := (others => false);
        for i in 1 to 600 loop
            ticks(1);
            for k in 0 to NUM_GHOSTS-1 loop
                visited(((to_integer(unsigned(gy(10*k+9 downto 10*k)))+16)/32)
                        * MAP_COLS +
                        ((to_integer(unsigned(gx(10*k+9 downto 10*k)))+16)/32)
                        mod MAP_COLS) := true;
            end loop;
        end loop;
        n := 0;
        for t in 0 to NUM_TILES-1 loop
            if visited(t) then
                n := n + 1;
            end if;
        end loop;
        check(n >= 8, "frightened ghosts visited only " &
              integer'image(n) & " tiles");

        report "T3: frightened time ends";
        fright <= '0';
        wait until rising_edge(clock);
        wait for PERIOD/4;
        for k in 0 to NUM_GHOSTS-1 loop
            check(mode_of(k) = GM_NORMAL,
                  "ghost " & integer'image(k) & " still frightened");
        end loop;

        report "T4: eaten ghost goes home";
        fright <= '1';
        pulse(power);
        ticks(120);
        eaten(2) <= '1';
        wait until rising_edge(clock);
        wait for PERIOD/4;
        eaten(2) <= '0';
        check(mode_of(2) = GM_EATEN, "ghost 2 not eaten");
        m0 := moves;
        ticks(40);
        -- Settle the "moves" counter: it is a separate process clocked
        -- on clock_i, so a move on the 40th tick needs one more clock
        -- edge to be reflected (the PERIOD/4 left by ticks() is not
        -- enough).  Confirmed by instrumenting x/y directly: the eaten
        -- ghost moves 2 px on every one of the 40 ticks (verified from
        -- 354 to 416 in x, then 256 to 274 in y = 40 moves exactly);
        -- without this extra wait the count read one short (39).
        wait for PERIOD;
        check(moves(2) - m0(2) = 40, "eaten ghost moved " &
              integer'image(moves(2) - m0(2)) & " times in 40 ticks");
        pulse(power);
        check(mode_of(2) = GM_EATEN, "power_i changed an eaten ghost");
        ok := false;
        for i in 1 to 3000*TICK_EVERY loop
            wait until rising_edge(clock);
            if (mode_of(2) = GM_NORMAL) then
                ok := at_start(2);
                exit;
            end if;
        end loop;
        check(ok, "eaten ghost did not become normal on its start tile");
        fright <= '0';

        report "T5: respawn clears the modes";
        fright <= '1';
        pulse(power);
        respawn <= '1';
        ticks(2);
        for k in 0 to NUM_GHOSTS-1 loop
            check(mode_of(k) = GM_NORMAL, "respawn did not clear mode");
            check(at_start(k), "respawn did not reset position");
        end loop;
        respawn <= '0';
        fright <= '0';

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
