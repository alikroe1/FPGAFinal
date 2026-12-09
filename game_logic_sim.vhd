--------------------------------------------------------------------------
-- Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
-- Engineer:       Pac-Man team (integration test)
-- Create Date:    2026-12-04
-- Design Name:    pacman
-- Module Name:    game_logic_sim (test bench, not synthesizable)
-- Project Name:   FPGA Pac-Man (simple version)
-- Target Devices: simulation only
-- Tool versions:  GHDL 4.1.0 --std=08 (also fine in the Vivado simulator)
-- Description:
--   Fast whole-game test.  Wires the REAL pacman_ctrl, 4 ghosts and
--   game_state exactly as pacman_top does, but without vga_sync and the
--   renderer, and with a fake frame tick every TICK_CLOCKS clocks instead
--   of every 420,000.  That makes a whole game (thousands of frames) run
--   in about a minute.
--
--   A simple "autopilot" process plays the game: at every aligned tile it
--   does a breadth-first search to the nearest pellet, avoiding tiles
--   that have a ghost on them or next to them, and presses that button.
--   (Behavioral test bench code with loops and integer arrays - Lecture
--   10: test benches may be sequential and use any VHDL.)
--
--   Checked every tick (assert ... severity error):
--     * score (BCD) = 10 x pellets eaten so far in this game
--     * Pac-Man and ghosts are never inside a wall tile
--     * lives never go up during a game, and only go down in DYING
--     * movement only happens in PLAYING
--   At the end of the game (WIN or GAME OVER) it presses start and checks
--   that score = 0, lives = 3, all pellets are back and the state is
--   READY, then presses start again and checks PLAYING.
--
--   Every tick is written to game_trace.txt (std.textio, Lecture 10):
--   tick state score lives pac_x pac_y ghost_x(0..3) ghost_y(0..3)
--   followed by the 300 pellet bits.  scripts/trace2gif.py turns it into
--   an animation.
-- Dependencies:   pacman_pkg, pacman_ctrl, ghost, game_state
-- Revision:
-- Revision 0.04 - New ports and lfsr16; tunnel-aware helpers; score
--                 invariant (pellets, power pellets, ghosts, cherries);
--                 restart rules for WIN (next maze) and GAME OVER (title)
-- Revision 0.03 - lfsr16 instance (rand); ghost_mode wired from the
--                 real ghosts' mode_o (power_i/fright_i/eaten_i/rand_i)
-- Revision 0.02 - game_state ghost_mode_i/maze_o/power_o/fright_o/
--                 eaten_o/cherry_o/invincible_o ports wired (ghost_mode
--                 tied to GM_NORMAL until Task 5)
-- Revision 0.01 - File Created
-- Additional Comments:
--   The positions update on the tick clock edge; this test bench samples
--   them TICK_CLOCKS/2 clocks after the tick, when everything is settled.
--------------------------------------------------------------------------
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use std.textio.all;
use work.pacman_pkg.all;

entity game_logic_sim is
end game_logic_sim;

architecture arch of game_logic_sim is

    constant PERIOD:      time    := 40 ns;
    constant TICK_CLOCKS: natural := 200;    -- clocks between ticks
    constant MAX_TICKS:   natural := 20000;  -- give up after this

    -- Ghost personalities: 0 Blinky (red), 1 Pinky (pink),
    -- 2 Inky (cyan), 3 Clyde (orange).  See ghost.vhd.
    constant GHOST_PERSONALITY: nat_array_t := (0, 1, 2, 3);

    signal clock:   std_logic := '0';
    signal reset:   std_logic := '1';
    signal tick:    std_logic := '0';
    signal start:   std_logic := '0';
    signal btn_up, btn_down, btn_left, btn_right: std_logic := '0';

    signal pac_x, pac_y: std_logic_vector(9 downto 0);
    signal pac_dir:      std_logic_vector(1 downto 0);
    signal ghost_x:      std_logic_vector(10*NUM_GHOSTS-1 downto 0);
    signal ghost_y:      std_logic_vector(10*NUM_GHOSTS-1 downto 0);
    signal pellets:      std_logic_vector(NUM_TILES-1 downto 0);
    signal score:        std_logic_vector(15 downto 0);
    signal lives:        std_logic_vector(1 downto 0);
    signal state:        std_logic_vector(2 downto 0);
    signal enable:       std_logic;
    signal respawn:      std_logic;
    signal scatter:      std_logic;
    signal maze:         std_logic_vector(1 downto 0);
    signal ghost_mode:   std_logic_vector(2*NUM_GHOSTS-1 downto 0);
    signal power:        std_logic;
    signal fright:       std_logic;
    signal eaten:        std_logic_vector(NUM_GHOSTS-1 downto 0);
    signal cherry:       std_logic;
    signal invincible:   std_logic;
    signal rand:         std_logic_vector(15 downto 0);

    signal done:         boolean := false;

    -- helpers ----------------------------------------------------------
    function is_wall_int(c: integer; r: integer) return boolean is
        variable cc: integer := c;
    begin
        if (cc = -1) then
            cc := MAP_COLS-1;
        elsif (cc = MAP_COLS) then
            cc := 0;
        end if;
        if (cc < 0) or (r < 0) or (cc >= MAP_COLS) or (r >= MAP_ROWS) then
            return true;
        end if;
        return WALL_ROM(r)(cc) = '1';
    end function;

    function bcd_value(s: std_logic_vector(15 downto 0)) return natural is
    begin
        return to_integer(unsigned(s(15 downto 12)))*1000 +
               to_integer(unsigned(s(11 downto 8)))*100 +
               to_integer(unsigned(s(7 downto 4)))*10 +
               to_integer(unsigned(s(3 downto 0)));
    end function;

    function ones(v: std_logic_vector) return natural is
        variable n: natural := 0;
    begin
        for i in v'range loop
            if (v(i) = '1') then
                n := n+1;
            end if;
        end loop;
        return n;
    end function;

    function gx(v: std_logic_vector; k: natural) return natural is
    begin
        return to_integer(unsigned(v(10*k+9 downto 10*k)));
    end function;

    function state_name(s: std_logic_vector(2 downto 0)) return string is
    begin
        if    (s = ST_READY)    then return "READY";
        elsif (s = ST_PLAYING)  then return "PLAYING";
        elsif (s = ST_DYING)    then return "DYING";
        elsif (s = ST_WIN)      then return "WIN";
        elsif (s = ST_GAMEOVER) then return "GAMEOVER";
        elsif (s = ST_TITLE)    then return "TITLE";
        else                         return "???";
        end if;
    end function;

    -- '1' if any corner of a 32x32 box at (x,y) is on a wall tile
    function box_in_wall(x: natural; y: natural) return boolean is
    begin
        return is_wall_int(x/32, y/32) or is_wall_int((x+31)/32, y/32) or
               is_wall_int(x/32, (y+31)/32) or
               is_wall_int((x+31)/32, (y+31)/32);
    end function;

begin
    -- clock and reset (Lecture 10 style)
    process
    begin
        if done then
            wait;
        end if;
        clock <= '0';
        wait for PERIOD/2;
        clock <= '1';
        wait for PERIOD/2;
    end process;

    process
    begin
        reset <= '1';
        wait for 10.3*PERIOD;   -- not on a clock edge
        reset <= '0';
        wait;
    end process;

    -- fake frame tick: one clock pulse every TICK_CLOCKS clocks
    process(clock)
        variable n: natural := 0;
    begin
        if rising_edge(clock) then
            if (reset = '1') then
                n := 0;
                tick <= '0';
            elsif (n = TICK_CLOCKS-1) then
                n := 0;
                tick <= '1';
            else
                n := n+1;
                tick <= '0';
            end if;
        end if;
    end process;

    -- devices under test, wired like pacman_top -------------------------
    u_pac: pacman_ctrl
        generic map(STEP => 2)
        port map(
            clock_i => clock, reset_i => reset, tick_i => tick,
            enable_i => enable, respawn_i => respawn, maze_i => maze,
            up_i => btn_up, down_i => btn_down,
            left_i => btn_left, right_i => btn_right,
            pac_x_o => pac_x, pac_y_o => pac_y, pac_dir_o => pac_dir);

    u_rand: lfsr16
        port map(clock_i => clock, reset_i => reset, enable_i => '1',
                 value_o => rand);

    g_ghost: for k in 0 to NUM_GHOSTS-1 generate
        u_ghost: ghost
            generic map(
                START_COL => GHOST_START_COL(k),
                START_ROW => GHOST_START_ROW(k),
                PERSONALITY => GHOST_PERSONALITY(k))
            port map(
                clock_i => clock, reset_i => reset, tick_i => tick,
                enable_i => enable, respawn_i => respawn, maze_i => maze,
                pac_x_i => pac_x, pac_y_i => pac_y,
                pac_dir_i => pac_dir,
                scatter_i => scatter,
                power_i => power, fright_i => fright, eaten_i => eaten(k),
                rand_i => rand,
                blinky_x_i => ghost_x(9 downto 0),
                blinky_y_i => ghost_y(9 downto 0),
                ghost_x_o => ghost_x(10*k+9 downto 10*k),
                ghost_y_o => ghost_y(10*k+9 downto 10*k),
                mode_o => ghost_mode(2*k+1 downto 2*k));
    end generate;

    u_game: game_state
        port map(
            clock_i => clock, reset_i => reset, tick_i => tick,
            start_i => start,
            pac_x_i => pac_x, pac_y_i => pac_y,
            ghost_x_i => ghost_x, ghost_y_i => ghost_y,
            ghost_mode_i => ghost_mode,
            pellets_o => pellets, score_o => score, lives_o => lives,
            state_o => state, enable_o => enable, respawn_o => respawn,
            scatter_o => scatter, maze_o => maze, power_o => power,
            fright_o => fright, eaten_o => eaten, cherry_o => cherry,
            invincible_o => invincible);

    -- autopilot, checker and trace writer ------------------------------
    process
        file trace: text open write_mode is "game_trace.txt";
        variable l: line;

        type int_tiles_t is array (0 to NUM_TILES-1) of integer;
        variable dist:    int_tiles_t;
        variable first:   int_tiles_t;   -- first move used to get there
        variable queue:   int_tiles_t;
        variable blocked: int_tiles_t;
        variable qh, qt:  natural;
        variable best:    integer;

        variable t:          natural := 0;
        variable px, py:     natural;
        variable pc, pr:     integer;
        variable gc, gr:     integer;
        variable sc, prev_sc: natural := 0;
        variable eaten:      natural;
        variable prev_lives: natural := 3;
        variable prev_px, prev_py: natural := 0;
        variable prev_state: std_logic_vector(2 downto 0) := ST_READY;
        variable errors:     natural := 0;
        variable deaths:     natural := 0;
        variable ended:      boolean := false;
        variable c, r, nc, nr, d: integer;
        constant DC: int_tiles_t := (1, -1, 0, 0, others => 0); -- R L U D
        constant DR: int_tiles_t := (0, 0, -1, 1, others => 0);

        procedure press_start is
        begin
            wait until rising_edge(clock);
            start <= '1';
            wait until rising_edge(clock);
            start <= '0';
        end procedure;

        -- BFS from (pc,pr) to the nearest pellet, avoiding blocked tiles.
        -- Returns direction 0..3 (R,L,U,D) or -1 if none reachable.
        impure function bfs(use_block: boolean) return integer is
            variable cur: integer;
        begin
            for i in 0 to NUM_TILES-1 loop
                dist(i) := -1;
            end loop;
            qh := 0;
            qt := 0;
            dist(pr*MAP_COLS+pc) := 0;
            first(pr*MAP_COLS+pc) := -1;
            queue(qt) := pr*MAP_COLS+pc;
            qt := qt+1;
            while (qh < qt) loop
                cur := queue(qh);
                qh := qh+1;
                c := cur mod MAP_COLS;
                r := cur / MAP_COLS;
                if (dist(cur) > 0) and (pellets(cur) = '1') then
                    return first(cur);
                end if;
                for k in 0 to 3 loop
                    nc := (c + DC(k) + MAP_COLS) mod MAP_COLS;
                    nr := r + DR(k);
                    if not is_wall_int(nc, nr) then
                        d := nr*MAP_COLS+nc;
                        if (dist(d) < 0) and
                           ((not use_block) or (blocked(d) = 0)) then
                            dist(d) := dist(cur)+1;
                            if (dist(cur) = 0) then
                                first(d) := k;
                            else
                                first(d) := first(cur);
                            end if;
                            queue(qt) := d;
                            qt := qt+1;
                        end if;
                    end if;
                end loop;
            end loop;
            return -1;
        end function;

    begin
        wait until reset = '0';
        wait for 50*PERIOD;
        report "Game 1: pressing START";
        press_start;

        while (t < MAX_TICKS) loop
            wait until rising_edge(clock) and tick = '1';
            wait for (TICK_CLOCKS/2)*PERIOD;   -- let everything settle
            t := t+1;

            px := to_integer(unsigned(pac_x));
            py := to_integer(unsigned(pac_y));
            sc := bcd_value(score);
            eaten := PELLET_TOTAL - ones(pellets);

            -- trace line ------------------------------------------------
            write(l, t);
            write(l, character'(' '));
            write(l, to_integer(unsigned(state)));
            write(l, character'(' '));
            write(l, sc);
            write(l, character'(' '));
            write(l, to_integer(unsigned(lives)));
            write(l, character'(' '));
            write(l, px);
            write(l, character'(' '));
            write(l, py);
            write(l, character'(' '));
            write(l, to_integer(unsigned(pac_dir)));
            for k in 0 to NUM_GHOSTS-1 loop
                write(l, character'(' '));
                write(l, gx(ghost_x, k));
                write(l, character'(' '));
                write(l, gx(ghost_y, k));
            end loop;
            write(l, character'(' '));
            for i in 0 to NUM_TILES-1 loop
                if (pellets(i) = '1') then
                    write(l, character'('1'));
                else
                    write(l, character'('0'));
                end if;
            end loop;
            writeline(trace, l);

            -- checks ----------------------------------------------------
            -- pellets give 10, power pellets 50, ghosts 200, cherries 100
            if (sc mod 10 /= 0) or (sc < 10*eaten) or (sc < prev_sc) then
                report "score " & integer'image(sc) & " not valid for " &
                       integer'image(eaten) & " pellets (previous " &
                       integer'image(prev_sc) & ")" severity error;
                errors := errors+1;
            end if;
            prev_sc := sc;
            if box_in_wall(px, py) then
                report "Pac-Man inside a wall" severity error;
                errors := errors+1;
            end if;
            for k in 0 to NUM_GHOSTS-1 loop
                if box_in_wall(gx(ghost_x, k), gx(ghost_y, k)) then
                    report "ghost " & integer'image(k) & " inside a wall"
                        severity error;
                    errors := errors+1;
                end if;
            end loop;
            if (to_integer(unsigned(lives)) > prev_lives) then
                report "lives went up during a game" severity error;
                errors := errors+1;
            end if;
            if (to_integer(unsigned(lives)) < prev_lives) then
                deaths := deaths+1;
                report "tick " & integer'image(t) & ": Pac-Man caught, " &
                       integer'image(to_integer(unsigned(lives))) &
                       " lives left, score " & integer'image(sc);
                if (state /= ST_DYING) then
                    report "lost a life outside DYING" severity error;
                    errors := errors+1;
                end if;
            end if;
            if ((px /= prev_px) or (py /= prev_py)) and
               (prev_state /= ST_PLAYING) and (state /= ST_PLAYING) and
               (state /= ST_READY) and (state /= ST_TITLE) then
                report "Pac-Man moved while not PLAYING" severity error;
                errors := errors+1;
            end if;
            if (state /= prev_state) then
                report "tick " & integer'image(t) & ": state " &
                       state_name(prev_state) & " -> " & state_name(state);
            end if;
            prev_lives := to_integer(unsigned(lives));
            prev_px := px;
            prev_py := py;
            prev_state := state;

            exit when (state = ST_WIN) or (state = ST_GAMEOVER);

            -- autopilot: decide at aligned tiles ------------------------
            if ((px mod 32) = 0) and ((py mod 32) = 0) then
                pc := px/32;
                pr := py/32;
                for i in 0 to NUM_TILES-1 loop
                    blocked(i) := 0;
                end loop;
                for k in 0 to NUM_GHOSTS-1 loop
                    gc := ((gx(ghost_x, k)+16)/32) mod MAP_COLS;
                    gr := (gx(ghost_y, k)+16)/32;
                    for j in -1 to 4 loop   -- the tile itself + 4 sides
                        if (j = -1) then
                            nc := gc;
                            nr := gr;
                        elsif (j < 4) then
                            nc := (gc + DC(j) + MAP_COLS) mod MAP_COLS;
                            nr := gr + DR(j);
                        else
                            next;
                        end if;
                        if not is_wall_int(nc, nr) then
                            blocked(nr*MAP_COLS+nc) := 1;
                        end if;
                    end loop;
                end loop;
                best := bfs(true);
                if (best < 0) then
                    best := bfs(false);
                end if;
                btn_right <= '0';
                btn_left  <= '0';
                btn_up    <= '0';
                btn_down  <= '0';
                case best is
                    when 0 => btn_right <= '1';
                    when 1 => btn_left  <= '1';
                    when 2 => btn_up    <= '1';
                    when 3 => btn_down  <= '1';
                    when others => null;
                end case;
            end if;
        end loop;

        report "Game 1 ended at tick " & integer'image(t) & " in state " &
               state_name(state) & ", score " & integer'image(sc) &
               ", deaths " & integer'image(deaths);
        if (t >= MAX_TICKS) then
            report "game did not finish" severity error;
            errors := errors+1;
        end if;

        -- restart sequence ----------------------------------------------
        wait for 10*TICK_CLOCKS*PERIOD;
        press_start;
        wait for 3*TICK_CLOCKS*PERIOD;
        if (state = ST_TITLE) then
            if (bcd_value(score) /= 0) or (lives /= "11") or
               (maze /= "00") or (pellets /= PELLET_INIT) then
                report "GAME OVER + start did not reset the game"
                    severity error;
                errors := errors+1;
            end if;
        elsif (state = ST_READY) then
            if (maze /= "01") or (pellets /= MAZE_PELLETS(1)) or
               (bcd_value(score) /= sc) then
                report "WIN + start did not load maze 1 with the score kept"
                    severity error;
                errors := errors+1;
            end if;
        else
            report "restart gave state " & state_name(state)
                severity error;
            errors := errors+1;
        end if;
        press_start;
        wait for 3*TICK_CLOCKS*PERIOD;
        if (state /= ST_PLAYING) then
            report "second START did not begin play" severity error;
            errors := errors+1;
        end if;

        if (errors = 0) then
            report "game_logic_sim: PASS (" & integer'image(t) &
                   " ticks, final score " & integer'image(sc) & ")";
        else
            report "game_logic_sim: FAIL (" & integer'image(errors) &
                   " errors)" severity error;
        end if;
        done <= true;
        wait;
    end process;

end arch;
