--------------------------------------------------------------------------
-- Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
-- Engineer:       Person D (game logic and integration)
-- Create Date:    2026-12-04
-- Design Name:    pacman
-- Module Name:    game_state_sim
-- Project Name:   FPGA Pac-Man (simple version)
-- Target Devices: simulation only
-- Tool versions:  Vivado 2026.1 simulator, GHDL 4.1 (--std=08)
-- Description:
--   Self-checking test bench for game_state.  Drives a frame tick every
--   TICK_CLKS clocks and fake Pac-Man / ghost positions, and checks:
--     * the first game waits for start (no auto start)
--     * one pellet adds exactly 10 once, even when Pac-Man stays on it
--     * BCD carries 0090->0100 and 0990->1000
--     * a collision gives DYING and lives-1; no collision at 20 px
--     * DYING lasts 90 ticks, then READY auto-starts after 120 ticks
--     * pellets and score are kept after a death
--     * losing the last life gives GAMEOVER
--     * start in GAMEOVER resets everything and waits for start again
--     * eating all PELLET_TOTAL pellets gives WIN (score 1250)
--     * enable_o / respawn_o in every state
--     * scatter_o follows the 7/20/7/20/5/20/5 s schedule, then stays
--       in chase, and restarts with scatter on a new life
--     * asynchronous reset in the middle of a game
--     * power-on and GAMEOVER+start go to the TITLE state, not READY
--     * power pellet: +50, power_o pulse, 360-tick frightened time that
--       pauses the scatter/chase timer
--     * eating a frightened ghost: +200, eaten_o pulse, an already-eaten
--       ghost gives no points and does not kill
--     * invincible_o toggled by start while PLAYING; blocks collisions
--     * cherry appears after 30 and 80 pellets eaten, +100 when eaten,
--       times out after CHERRY_TICKS
--     * WIN + start advances to the next maze (wrapping after the last),
--       keeping score and lives; GAMEOVER + start resets to maze 0
--     * collision wraps across the tunnel
--   Prints a PASS / FAIL summary at the end.
-- Dependencies:   game_state, pacman_pkg
-- Revision:
-- Revision 0.02 - Mazes, title, power pellets, frightened ghosts,
--                 cherry, invincible, tunnel collision
-- Revision 0.01 - File Created
-- Additional Comments:
--   Inputs are changed a few clocks after a tick, so they are seen by
--   the game logic on the next tick (like the real movement modules).
--------------------------------------------------------------------------
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.pacman_pkg.all;

entity game_state_sim is
end game_state_sim;

architecture arch of game_state_sim is

    constant PERIOD:    time    := 40 ns;
    constant TICK_CLKS: natural := 10;   -- clocks between frame ticks

    -- Pac-Man start tile (no pellet there) and a place far from Pac-Man
    constant HOME_X: natural := PAC_START_COL*TILE_SIZE;
    constant HOME_Y: natural := PAC_START_ROW*TILE_SIZE;
    constant FAR:    natural := 1000;

    signal clock:     std_logic := '1';
    signal reset:     std_logic;
    signal reset_por: std_logic := '1';  -- power-on reset process
    signal reset_tb:  std_logic := '0';  -- extra reset from stimulus
    signal done:      std_logic := '0';
    signal tick:      std_logic := '0';
    signal start:     std_logic := '0';
    signal pac_x:     std_logic_vector(9 downto 0) := (others => '0');
    signal pac_y:     std_logic_vector(9 downto 0) := (others => '0');
    signal ghost_x:   std_logic_vector(10*NUM_GHOSTS-1 downto 0)
                      := (others => '1');
    signal ghost_y:   std_logic_vector(10*NUM_GHOSTS-1 downto 0)
                      := (others => '1');
    signal pellets:   std_logic_vector(NUM_TILES-1 downto 0);
    signal score:     std_logic_vector(15 downto 0);
    signal lives:     std_logic_vector(1 downto 0);
    signal state:     std_logic_vector(2 downto 0);
    signal enable:    std_logic;
    signal respawn:   std_logic;
    signal scatter:   std_logic;
    signal ghost_mode: std_logic_vector(2*NUM_GHOSTS-1 downto 0)
                       := (others => '0');   -- all GM_NORMAL
    signal maze:       std_logic_vector(1 downto 0);
    signal power:      std_logic;
    signal fright:     std_logic;
    signal eaten:      std_logic_vector(NUM_GHOSTS-1 downto 0);
    signal cherry:     std_logic;
    signal invincible: std_logic;
    type nat_g_t is array (0 to NUM_GHOSTS-1) of natural;
    signal power_cnt:  natural := 0;          -- power_o pulses seen
    signal eaten_cnt:  nat_g_t := (others => 0);

begin

    dut: game_state
        port map(
            clock_i      => clock,
            reset_i      => reset,
            tick_i       => tick,
            start_i      => start,
            pac_x_i      => pac_x,
            pac_y_i      => pac_y,
            ghost_x_i    => ghost_x,
            ghost_y_i    => ghost_y,
            ghost_mode_i => ghost_mode,
            pellets_o    => pellets,
            score_o      => score,
            lives_o      => lives,
            state_o      => state,
            enable_o     => enable,
            respawn_o    => respawn,
            scatter_o    => scatter,
            maze_o       => maze,
            power_o      => power,
            fright_o     => fright,
            eaten_o      => eaten,
            cherry_o     => cherry,
            invincible_o => invincible
        );

    -- Clock (stops when the test is done)
    process
    begin
        if (done = '1') then
            wait;
        end if;
        clock <= '1';
        wait for PERIOD/2;
        clock <= '0';
        wait for PERIOD/2;
    end process;

    -- Reset: released between clock edges (not on an edge)
    process
    begin
        reset_por <= '1';
        wait for 3.3*PERIOD;
        reset_por <= '0';
        wait;
    end process;

    reset <= reset_por or reset_tb;

    -- Frame tick: one clock pulse every TICK_CLKS clocks
    process
    begin
        tick <= '0';
        for i in 1 to TICK_CLKS-1 loop
            wait until rising_edge(clock);
        end loop;
        tick <= '1';
        wait until rising_edge(clock);
    end process;

    -- Count 1-clock pulses that next_tick sampling would miss
    process(clock)
    begin
        if rising_edge(clock) then
            if (power = '1') then
                power_cnt <= power_cnt + 1;
            end if;
            for k in 0 to NUM_GHOSTS-1 loop
                if (eaten(k) = '1') then
                    eaten_cnt(k) <= eaten_cnt(k) + 1;
                end if;
            end loop;
        end if;
    end process;

    -- Stimulus and checks
    process
        variable errors: natural := 0;
        variable checks: natural := 0;
        variable n:      natural;
        variable eaten:  natural;

        variable mism: natural := 0;
        variable want: std_logic;
        variable s0, n2: natural;

        procedure check(cond: boolean; msg: string) is
        begin
            checks := checks + 1;
            if (not cond) then
                errors := errors + 1;
                report "CHECK FAILED: " & msg severity error;
            end if;
        end procedure;

        -- Wait for the next tick, then 3 more clocks so the delayed
        -- update (tick_d1) has been done and the outputs are settled.
        procedure next_tick is
        begin
            wait until rising_edge(clock) and (tick = '1');
            for i in 1 to 3 loop
                wait until rising_edge(clock);
            end loop;
        end procedure;

        procedure ticks(k: natural) is
        begin
            for i in 1 to k loop
                next_tick;
            end loop;
        end procedure;

        procedure pulse_start is
        begin
            wait until rising_edge(clock);
            start <= '1';
            wait until rising_edge(clock);
            start <= '0';
            wait until rising_edge(clock);
            wait until rising_edge(clock);
        end procedure;

        procedure put_pac(x: natural; y: natural) is
        begin
            pac_x <= std_logic_vector(to_unsigned(x, 10));
            pac_y <= std_logic_vector(to_unsigned(y, 10));
        end procedure;

        procedure put_ghost(k: natural; x: natural; y: natural) is
        begin
            ghost_x(10*k+9 downto 10*k) <= std_logic_vector(
                to_unsigned(x, 10));
            ghost_y(10*k+9 downto 10*k) <= std_logic_vector(
                to_unsigned(y, 10));
        end procedure;

        procedure ghosts_away is
        begin
            for k in 0 to NUM_GHOSTS-1 loop
                put_ghost(k, FAR, FAR);
            end loop;
        end procedure;

        function bcd(v: natural) return std_logic_vector is
        begin
            return std_logic_vector(to_unsigned((v/1000) mod 10, 4)) &
                   std_logic_vector(to_unsigned((v/100) mod 10, 4)) &
                   std_logic_vector(to_unsigned((v/10) mod 10, 4)) &
                   std_logic_vector(to_unsigned(v mod 10, 4));
        end function;

        function hex(v: std_logic_vector) return string is
        begin
            return to_hstring(v);
        end function;

        -- Index of the nth normal pellet (power pellets skipped) or of
        -- the nth power pellet, in maze 0
        function pellet_idx(nth: natural) return natural is
            variable k: natural := 0;
        begin
            for i in 0 to NUM_TILES-1 loop
                if (PELLET_INIT(i) = '1') and (MAZE_POWER(0)(i) = '0') then
                    if (k = nth) then
                        return i;
                    end if;
                    k := k + 1;
                end if;
            end loop;
            return 0;
        end function;

        function power_idx(nth: natural) return natural is
            variable k: natural := 0;
        begin
            for i in 0 to NUM_TILES-1 loop
                if (MAZE_POWER(0)(i) = '1') then
                    if (k = nth) then
                        return i;
                    end if;
                    k := k + 1;
                end if;
            end loop;
            return 0;
        end function;

        procedure eat_at(idx: natural) is
        begin
            put_pac((idx mod MAP_COLS)*TILE_SIZE,
                    (idx / MAP_COLS)*TILE_SIZE);
            next_tick;
            check(pellets(idx) = '0',
                  "pellet " & integer'image(idx) & " not eaten");
        end procedure;

        procedure eat_nth(nth: natural) is
        begin
            eat_at(pellet_idx(nth));
        end procedure;

        procedure eat_power(nth: natural) is
        begin
            eat_at(power_idx(nth));
        end procedure;

        procedure check_ready_wait(msg: string) is
        begin
            check(state = ST_READY, msg & ": state not READY");
            check(respawn = '1', msg & ": respawn_o not 1 in READY");
            check(enable = '0', msg & ": enable_o not 0 in READY");
        end procedure;

        procedure check_playing(msg: string) is
        begin
            check(state = ST_PLAYING, msg & ": state not PLAYING");
            check(respawn = '0', msg & ": respawn_o not 0 in PLAYING");
            check(enable = '1', msg & ": enable_o not 1 in PLAYING");
        end procedure;

        procedure check_title(msg: string) is
        begin
            check(state = ST_TITLE, msg & ": state not TITLE");
            check(respawn = '1', msg & ": respawn_o not 1 in TITLE");
            check(enable = '0', msg & ": enable_o not 0 in TITLE");
        end procedure;

        procedure set_mode(k: natural; m: std_logic_vector(1 downto 0)) is
        begin
            ghost_mode(2*k+1 downto 2*k) <= m;
        end procedure;

        -- Asynchronous reset, then start a new game in maze 0
        procedure fresh_game is
        begin
            ghosts_away;
            ghost_mode <= (others => '0');
            put_pac(HOME_X, HOME_Y);
            wait for 0.3*PERIOD;
            reset_tb <= '1';
            wait for 2.6*PERIOD;
            reset_tb <= '0';
            next_tick;
            check_title("fresh game");
            pulse_start;
            check_playing("fresh game");
        end procedure;

        -- Eat every pellet of maze m (any order), ending in WIN
        procedure eat_maze(m: natural) is
        begin
            for i in 0 to NUM_TILES-1 loop
                if (MAZE_PELLETS(m)(i) = '1') then
                    eat_at(i);
                end if;
            end loop;
        end procedure;

        procedure check_full_reset(msg: string) is
        begin
            check_title(msg);
            check(score = x"0000", msg & ": score not 0");
            check(lives = "11", msg & ": lives not 3");
            check(maze = "00", msg & ": maze not 0");
            check(pellets = PELLET_INIT, msg & ": pellets not full");
        end procedure;

        -- Collide with ghost k at (dx,dy) offset from HOME, check DYING,
        -- check the 90-tick DYING time, return the new state.
        procedure die(k: natural; gx: natural; gy: natural;
                      lives_after: natural) is
            variable cnt: natural;
        begin
            put_pac(HOME_X, HOME_Y);
            put_ghost(k, gx, gy);
            next_tick;
            check(state = ST_DYING, "collision did not give DYING");
            check(enable = '0', "enable_o not 0 in DYING");
            check(respawn = '0', "respawn_o not 0 in DYING");
            check(to_integer(unsigned(lives)) = lives_after,
                  "lives not decremented to " & integer'image(lives_after));
            ghosts_away;
            cnt := 0;
            loop
                next_tick;
                cnt := cnt + 1;
                exit when (state /= ST_DYING) or (cnt > 200);
            end loop;
            check(cnt = 90, "DYING lasted " & integer'image(cnt) &
                  " ticks, expected 90");
        end procedure;

    begin
        ghosts_away;
        put_pac(HOME_X, HOME_Y);
        wait until (reset_por = '0');
        next_tick;

        ------------------------------------------------------------------
        report "Test 1: power-on state, first game waits for start";
        check_full_reset("power-on");
        ticks(200);
        check_title("first game after 200 ticks");
        pulse_start;
        check_playing("after start");

        ------------------------------------------------------------------
        report "Test 2: standing still on a tile without a pellet";
        ticks(5);
        check(score = x"0000", "score changed without eating");

        ------------------------------------------------------------------
        report "Test 3: one pellet adds 10 exactly once";
        eat_nth(0);
        ticks(5);   -- stay on the same tile for 5 more ticks
        check(score = x"0010", "score after 1 pellet = " & hex(score));
        eaten := 1;

        ------------------------------------------------------------------
        report "Test 4: BCD carry 0090 -> 0100";
        while (eaten < 9) loop
            eat_nth(eaten);
            eaten := eaten + 1;
        end loop;
        check(score = x"0090", "score after 9 pellets = " & hex(score));
        eat_nth(eaten);
        eaten := eaten + 1;
        check(score = x"0100", "score after 10 pellets = " & hex(score));

        ------------------------------------------------------------------
        report "Test 5: no collision at 20 px, collision at 19 px";
        put_pac(HOME_X, HOME_Y);
        put_ghost(0, HOME_X+20, HOME_Y);
        ticks(3);
        check_playing("ghost at dx=+20");
        put_ghost(0, HOME_X-20, HOME_Y+5);
        ticks(3);
        check_playing("ghost at dx=-20");
        put_ghost(0, HOME_X+5, HOME_Y-20);
        ticks(3);
        check_playing("ghost at dy=-20");
        ghosts_away;
        die(0, HOME_X+19, HOME_Y+19, 2);   -- ghost 0, below-right

        ------------------------------------------------------------------
        report "Test 6: READY after a death, auto-start after 120 ticks";
        check_ready_wait("after first death");
        check(score = x"0100", "score not kept after death");
        check(lives = "10", "lives not 2 after death");
        n := 0;
        loop
            next_tick;
            n := n + 1;
            exit when (state /= ST_READY) or (n > 300);
        end loop;
        check(n = 120, "READY after death lasted " & integer'image(n) &
              " ticks, expected 120");
        check_playing("auto-start");
        n := 0;
        for i in 0 to eaten-1 loop
            if (pellets(pellet_idx(i)) = '1') then
                n := n + 1;
            end if;
        end loop;
        check(n = 0, "eaten pellets came back after death");

        ------------------------------------------------------------------
        report "Test 7: BCD carry 0990 -> 1000";
        while (eaten < 99) loop
            eat_nth(eaten);
            eaten := eaten + 1;
        end loop;
        check(score = x"0990", "score after 99 pellets = " & hex(score));
        eat_nth(eaten);
        eaten := eaten + 1;
        check(score = x"1000", "score after 100 pellets = " & hex(score));

        ------------------------------------------------------------------
        report "Test 8: start in READY after a death starts at once";
        die(3, HOME_X-19, HOME_Y, 1);       -- ghost 3, to the left
        check_ready_wait("after second death");
        ticks(10);
        pulse_start;
        check_playing("start pressed during auto-start wait");

        ------------------------------------------------------------------
        report "Test 9: last life lost -> GAMEOVER";
        die(2, HOME_X, HOME_Y-19, 0);       -- ghost 2, above
        check(state = ST_GAMEOVER, "not GAMEOVER after last life");
        check(enable = '0', "enable_o not 0 in GAMEOVER");
        check(score = x"1000", "score not kept in GAMEOVER");
        ticks(200);
        check(state = ST_GAMEOVER, "left GAMEOVER without start");

        ------------------------------------------------------------------
        report "Test 10: start in GAMEOVER resets, then waits for start";
        pulse_start;
        check_full_reset("after GAMEOVER + start");
        ticks(200);
        check_title("new game after 200 ticks without start");
        pulse_start;
        check_playing("second game started");

        ------------------------------------------------------------------
        report "Test 11: eat all " & integer'image(PELLET_TOTAL) &
               " pellets -> WIN";
        for i in 0 to PELLET_TOTAL-5 loop
            eat_nth(i);
        end loop;
        for j in 0 to 2 loop
            eat_power(j);
        end loop;
        check_playing("one pellet left");
        eat_power(3);
        check(state = ST_WIN, "not WIN after all pellets");
        check(enable = '0', "enable_o not 0 in WIN");
        check(score = bcd(10*(PELLET_TOTAL-4) + 50*4),
              "score at WIN = " & hex(score));
        check(pellets = (pellets'range => '0'), "pellets left at WIN");
        check(fright = '0', "fright_o still 1 in WIN");
        put_ghost(1, HOME_X, HOME_Y);
        put_pac(HOME_X, HOME_Y);
        ticks(100);
        check(state = ST_WIN, "left WIN without start");
        check(lives = "11", "lives changed in WIN");
        ghosts_away;

        ------------------------------------------------------------------
        report "Test 12: start in WIN -> next maze, score and lives kept";
        s0 := 10*(PELLET_TOTAL-4) + 50*4;
        pulse_start;
        check_ready_wait("after WIN + start");
        check(maze = "01", "maze not 1 after WIN");
        check(pellets = MAZE_PELLETS(1), "maze 1 pellets not loaded");
        check(score = bcd(s0), "score not kept after WIN");
        check(lives = "11", "lives not kept after WIN");
        pulse_start;
        check_playing("maze 1 started");

        ------------------------------------------------------------------
        report "Test 13: asynchronous reset in the middle of a game";
        die(0, HOME_X, HOME_Y, 2);
        wait for 0.3*PERIOD;
        reset_tb <= '1';
        wait for 2.6*PERIOD;
        reset_tb <= '0';
        next_tick;
        check_full_reset("after reset");
        ticks(150);
        check_title("after reset, no auto-start");

        ------------------------------------------------------------------
        report "Test 14: ghost mode schedule 7/20/7/20/5/20/5 s, then chase";
        put_pac(HOME_X, HOME_Y);
        ghosts_away;
        pulse_start;
        check_playing("schedule start");
        check(scatter = '1', "scatter_o not 1 at the start of a life");
        mism := 0;
        for t in 1 to 6000 loop
            next_tick;
            -- after t PLAYING ticks: scatter below 420, chase below
            -- 1620, scatter below 2040, chase below 3240, scatter below
            -- 3540, chase below 4740, scatter below 5040, then chase
            if (t < 420) or ((t >= 1620) and (t < 2040)) or
               ((t >= 3240) and (t < 3540)) or
               ((t >= 4740) and (t < 5040)) then
                want := '1';
            else
                want := '0';
            end if;
            if (scatter /= want) then
                if (mism = 0) then
                    report "scatter_o wrong after " & integer'image(t) &
                           " ticks" severity error;
                end if;
                mism := mism + 1;
            end if;
        end loop;
        check(mism = 0, "scatter_o schedule wrong on " &
              integer'image(mism) & " ticks");
        die(0, HOME_X, HOME_Y, 2);
        check(scatter = '1', "scatter_o not back to 1 for the new life");

        ------------------------------------------------------------------
        report "Test 15: power pellet: +50, power_o, 360 ticks, timer paused";
        fresh_game;
        ticks(400);                        -- scatter until tick 420
        check(scatter = '1', "scatter_o not 1 before power pellet");
        n := power_cnt;
        eat_power(0);
        check(score = x"0050", "power pellet score = " & hex(score));
        check(power_cnt = n + 1, "power_o did not pulse once");
        check(fright = '1', "fright_o not 1 after power pellet");
        n2 := 1;
        mism := 0;
        loop
            next_tick;
            exit when (fright = '0') or (n2 > 1000);
            n2 := n2 + 1;
            if (scatter /= '1') then
                mism := mism + 1;
            end if;
        end loop;
        check(n2 = FRIGHT_TICKS, "frightened lasted " & integer'image(n2) &
              " ticks, expected " & integer'image(FRIGHT_TICKS));
        check(mism = 0, "scatter timer ran during frightened time");
        n := 0;
        while (scatter = '1') and (n < 100) loop
            next_tick;
            n := n + 1;
        end loop;
        check((n > 5) and (n < 30), "scatter did not end about 20 ticks " &
              "after frightened time (" & integer'image(n) & ")");

        ------------------------------------------------------------------
        report "Test 16: eat a frightened ghost, ignore an eaten one";
        fresh_game;
        eat_power(1);
        s0 := 50;
        n := eaten_cnt(1);
        set_mode(1, GM_FRIGHT);
        put_ghost(1, HOME_X+5, HOME_Y);
        put_pac(HOME_X, HOME_Y);
        next_tick;
        set_mode(1, GM_EATEN);             -- what the real ghost does
        check(eaten_cnt(1) = n + 1, "eaten_o(1) did not pulse once");
        check(score = bcd(s0 + 200), "score after ghost = " & hex(score));
        check_playing("after eating a ghost");
        ticks(5);
        check_playing("eaten ghost on top of Pac-Man");
        check(score = bcd(s0 + 200), "eaten ghost gave points again");
        set_mode(1, GM_NORMAL);
        next_tick;
        check(state = ST_DYING, "normal ghost during frightened time " &
              "did not kill");

        ------------------------------------------------------------------
        report "Test 17: invincible toggled by start in PLAYING";
        fresh_game;
        check(invincible = '0', "invincible after reset");
        pulse_start;
        check(invincible = '1', "start in PLAYING did not set invincible");
        check_playing("invincible");
        put_ghost(2, HOME_X, HOME_Y);
        ticks(10);
        check_playing("ghost on invincible Pac-Man");
        check(lives = "11", "invincible Pac-Man lost a life");
        ghosts_away;
        pulse_start;
        check(invincible = '0', "second start did not clear invincible");
        put_ghost(2, HOME_X, HOME_Y);
        next_tick;
        check(state = ST_DYING, "ghost did not kill after invincible off");

        ------------------------------------------------------------------
        report "Test 18: cherry after 30 and 80 pellets, eaten, times out";
        fresh_game;
        for i in 0 to CHERRY_AT_1-2 loop
            eat_nth(i);
        end loop;
        check(cherry = '0', "cherry before pellet 30");
        eat_nth(CHERRY_AT_1-1);
        check(cherry = '1', "no cherry after pellet 30");
        s0 := 10*CHERRY_AT_1;
        put_pac(CHERRY_COL*TILE_SIZE, CHERRY_ROW*TILE_SIZE);
        next_tick;
        check(cherry = '0', "cherry not eaten");
        check(score = bcd(s0 + 100), "cherry score = " & hex(score));
        for i in CHERRY_AT_1 to CHERRY_AT_2-1 loop
            eat_nth(i);
        end loop;
        check(cherry = '1', "no cherry after pellet 80");
        put_pac(HOME_X, HOME_Y);
        n := 1;
        loop
            next_tick;
            exit when (cherry = '0') or (n > 1000);
            n := n + 1;
        end loop;
        check(n = CHERRY_TICKS, "cherry stayed " & integer'image(n) &
              " ticks, expected " & integer'image(CHERRY_TICKS));

        ------------------------------------------------------------------
        report "Test 19: WIN advances through all four mazes and wraps";
        fresh_game;
        for m in 0 to NUM_MAZES-1 loop
            check(to_integer(unsigned(maze)) = m,
                  "maze " & integer'image(m) & " not selected");
            eat_maze(m);
            check(state = ST_WIN, "no WIN in maze " & integer'image(m));
            pulse_start;
            check_ready_wait("after WIN in maze " & integer'image(m));
            check(pellets = MAZE_PELLETS((m+1) mod NUM_MAZES),
                  "pellets of the next maze not loaded");
            pulse_start;
            check_playing("next maze");
        end loop;
        check(maze = "00", "maze did not wrap to 0");

        ------------------------------------------------------------------
        report "Test 20: collision across the tunnel";
        fresh_game;
        put_pac(4, 10*TILE_SIZE);          -- tunnel row of maze 0
        put_ghost(0, SCREEN_W-30, 10*TILE_SIZE);   -- 34 px the short way
        ticks(3);
        check_playing("ghost 34 px away across the tunnel");
        put_ghost(0, SCREEN_W-10, 10*TILE_SIZE);   -- 14 px the short way
        next_tick;
        check(state = ST_DYING, "no collision across the tunnel");
        ghosts_away;

        ------------------------------------------------------------------
        if (errors = 0) then
            report "game_state_sim: PASS (" & integer'image(checks) &
                   " checks)";
        else
            report "game_state_sim: FAIL (" & integer'image(errors) &
                   " of " & integer'image(checks) & " checks failed)"
                severity error;
        end if;
        done <= '1';
        wait;
    end process;

end arch;
