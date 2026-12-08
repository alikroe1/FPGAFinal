--------------------------------------------------------------------------
-- Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
-- Engineer:       Person C (Ghosts)
-- Create Date:    2026-12-04
-- Design Name:    pacman
-- Module Name:    ghost_sim
-- Project Name:   FPGA Pac-Man (simple version)
-- Target Devices: Simulation only
-- Tool versions:  GHDL, --std=08 (also Vivado simulator)
-- Description:
--   Self-checking testbench for ghost (Lecture 10 style).  Four ghosts
--   are built with a for-generate, the same way pacman_top builds
--   them: start tile GHOST_START_COL/ROW(k), PERSONALITY = k
--   (0 Blinky, 1 Pinky, 2 Inky, 3 Clyde), ghost 0's position wired to
--   every ghost's blinky inputs.  A tick is sent every TICK_EVERY
--   clocks.  Test phases:
--     A. Pac-Man jumps between open tiles every 250 ticks and changes
--        direction each time (5000 ticks); scatter_i is '1' for 3
--        of every 7 jumps
--     B. enable='0' for 20 ticks: nobody may move
--     C. Pac-Man stands still at 3 spots, 3000 ticks each (C0 = his
--        start tile, C1 = tile (1,12), C2 = tile (18,2)); scatter
--        during C1, chase otherwise
--     D. respawn='1': every ghost must go back to its start tile
--   Checks done on every clock by the monitor process:
--     * x and y are multiples of 2
--     * no corner of the 32x32 box is on a wall tile
--     * position changes only after a tick (with enable='1',
--       respawn='0'), by 2 px along one axis at most
--     * no turn (and so no reversal) unless the ghost was aligned
--     * every turn decision at an aligned tile equals the answer of
--       ref_dir, an independent integer model of the team's ghost
--       spec (targets, no reversing, closest by dx*dx+dy*dy, ties in
--       order up, left, down, right; scatter corners)
--     * after every scatter_i change, the next move is a reversal
--       (unless the ghost is at a tile center with a wall behind it)
--   Checks at the end:
--     * every ghost visited at least MIN_TILES distinct tiles
--     * at least 100 decisions were checked for every ghost
--   It also prints a tile-visit heat map and average distances to
--   Pac-Man (for information only).
-- Dependencies:   pacman_pkg, ghost
-- Revision:
-- Revision 0.05 - New mode ports tied off (modes are tested in
--                 ghost_modes_sim)
-- Revision 0.04 - maze_i port; wall_at, step check and heat map wrap at
--                 the tunnel
-- Revision 0.03 - Scatter mode: corner targets, reversal on switch
-- Revision 0.02 - Spec reference model replaces the CHASE statistics
-- Revision 0.01 - File Created
-- Additional Comments:
--   Run: ghdl -r --std=08 ghost_sim
--------------------------------------------------------------------------
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.pacman_pkg.all;

entity ghost_sim is
end ghost_sim;

architecture arch of ghost_sim is

    constant period:     time    := 40 ns;  -- about 25 MHz
    constant TICK_EVERY: natural := 8;      -- clocks between ticks
    constant MIN_TILES:  natural := 15;


    -- Pac-Man positions (tile col,row) used in phase A
    constant NPOS: natural := 8;
    type pos_arr_t is array (0 to NPOS-1) of natural;
    constant PCOL: pos_arr_t := (1, 18, 1, 18, 9, 4, 15, 9);
    constant PROW: pos_arr_t := (2, 2, 12, 12, 4, 10, 10, 12);

    -- Pac-Man spots (tile col,row) used in phase C
    constant NSPOT:  natural := 3;
    constant NSTILL: natural := 3000;  -- ticks per spot
    type spot_arr_t is array (0 to NSPOT-1) of natural;
    constant SCOL: spot_arr_t := (PAC_START_COL, 1, 18);
    constant SROW: spot_arr_t := (PAC_START_ROW, 12, 2);

    signal clock:    std_logic := '0';
    signal reset:    std_logic := '1';
    signal tick:     std_logic := '0';
    signal enable:   std_logic := '1';
    signal respawn:  std_logic := '0';
    signal pac_x:    std_logic_vector(9 downto 0) := (others => '0');
    signal pac_y:    std_logic_vector(9 downto 0) := (others => '0');
    signal pac_dir:  std_logic_vector(1 downto 0) := DIR_LEFT;
    signal scatter:  std_logic := '1';
    signal ghost_x:  std_logic_vector(10*NUM_GHOSTS-1 downto 0);
    signal ghost_y:  std_logic_vector(10*NUM_GHOSTS-1 downto 0);
    signal measure:  std_logic := '0';  -- '1' during phase C
    signal spot:     natural   := 0;    -- which phase C spot
    signal done:     boolean   := false;
    signal stim_err: natural   := 0;    -- errors found by stimulus

    -- Label used in the final report
    function spot_name(m: natural) return string is
    begin
        if m < NSPOT then
            return "spot C" & integer'image(m);
        end if;
        return "all of phase C";
    end spot_name;

    ----------------------------------------------------------------------
    -- Reference model of the team ghost spec (independent of ghost.vhd,
    -- plain integers).  Given the state just before a tick, returns the
    -- direction code (0 R, 1 L, 2 U, 3 D) the ghost must choose at an
    -- aligned tile.
    ----------------------------------------------------------------------
    function wall_at(c: integer; r: integer) return boolean is
        variable cc: integer := c;
    begin
        if (cc = -1) then
            cc := MAP_COLS-1;              -- across the tunnel
        elsif (cc = MAP_COLS) then
            cc := 0;
        end if;
        if (cc < 0) or (r < 0) or (cc >= MAP_COLS) or (r >= MAP_ROWS) then
            return true;
        end if;
        return WALL_ROM(r)(cc) = '1';
    end wall_at;

    function ref_dir(pers: natural; gx, gy, gdir: integer;
                     pacx, pacy, pdir: integer;
                     bx, by: integer; scat: boolean) return integer is
        type int4_t is array (0 to 3) of integer;
        constant DC:    int4_t := (1, -1, 0, 0);   -- R L U D
        constant DR:    int4_t := (0, 0, -1, 1);
        constant ORDER: int4_t := (2, 1, 3, 0);    -- U L D R
        variable pc, pr, ac, ar, tc, tr, gc, gr: integer;
        variable n, rev, d, best, bestd, dist, nopen: integer;
        variable allowed: int4_t;
    begin
        pc := (pacx + 16) / 32;
        pr := (pacy + 16) / 32;
        if pers = 1 then n := 4; elsif pers = 2 then n := 2;
        else n := 0; end if;
        ac := pc + n*DC(pdir);
        ar := pr + n*DR(pdir);
        gc := gx / 32;                   -- aligned, so exact
        gr := gy / 32;
        if scat then
            -- corners: Blinky top-right, Pinky top-left,
            -- Inky bottom-right, Clyde bottom-left
            if (pers = 0) or (pers = 2) then tc := MAP_COLS-1;
            else tc := 0; end if;
            if pers < 2 then tr := 0; else tr := MAP_ROWS-1; end if;
        elsif pers = 2 then
            tc := 2*ac - (bx + 16)/32;
            tr := 2*ar - (by + 16)/32;
        elsif pers = 3 then
            if (gc-pc)*(gc-pc) + (gr-pr)*(gr-pr) > 64 then
                tc := pc;  tr := pr;
            else
                tc := 0;   tr := MAP_ROWS-1;
            end if;
        else
            tc := ac;  tr := ar;
        end if;
        -- allowed moves: open and not reverse, unless dead end
        if (gdir mod 2) = 0 then rev := gdir + 1; else rev := gdir - 1;
        end if;
        nopen := 0;
        for i in 0 to 3 loop
            if (not wall_at(gc+DC(i), gr+DR(i))) and (i /= rev) then
                allowed(i) := 1;
                nopen := nopen + 1;
            else
                allowed(i) := 0;
            end if;
        end loop;
        if nopen = 0 then
            allowed(rev) := 1;
        end if;
        best  := integer'high;
        bestd := -1;
        for i in 0 to 3 loop
            d := ORDER(i);
            if allowed(d) = 1 then
                dist := (gc+DC(d)-tc)*(gc+DC(d)-tc)
                      + (gr+DR(d)-tr)*(gr+DR(d)-tr);
                if dist < best then
                    best  := dist;
                    bestd := d;
                end if;
            end if;
        end loop;
        return bestd;
    end ref_dir;

begin

    ----------------------------------------------------------------------
    -- Units under test: same for-generate as in pacman_top
    ----------------------------------------------------------------------
    ghosts: for k in 0 to NUM_GHOSTS-1 generate
        g: ghost
            generic map(
                START_COL => GHOST_START_COL(k),
                START_ROW => GHOST_START_ROW(k),
                PERSONALITY => k
            )
            port map(
                clock_i   => clock,
                reset_i   => reset,
                tick_i    => tick,
                enable_i  => enable,
                respawn_i => respawn,
                maze_i    => "00",
                pac_x_i   => pac_x,
                pac_y_i   => pac_y,
                pac_dir_i => pac_dir,
                scatter_i => scatter,
                power_i => '0', fright_i => '0', eaten_i => '0',
                rand_i => (others => '0'),
                blinky_x_i => ghost_x(9 downto 0),
                blinky_y_i => ghost_y(9 downto 0),
                ghost_x_o => ghost_x(10*k+9 downto 10*k),
                ghost_y_o => ghost_y(10*k+9 downto 10*k), mode_o => open
            );
    end generate;

    -- Clock process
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

    -- Reset process: released in the middle of a low clock phase
    process
    begin
        reset <= '1';
        wait for 3.25*period;
        reset <= '0';
        wait;
    end process;

    -- Tick generator: 1-clock pulse every TICK_EVERY clocks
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

    ----------------------------------------------------------------------
    -- Stimulus
    ----------------------------------------------------------------------
    process
        variable errs: natural := 0;
    begin
        pac_x <= std_logic_vector(to_unsigned(PAC_START_COL*32, 10));
        pac_y <= std_logic_vector(to_unsigned(PAC_START_ROW*32, 10));
        wait until reset = '0';

        -- Phase A: Pac-Man moves around
        report "Phase A: Pac-Man moves every 250 ticks";
        for n in 0 to 19 loop
            wait for period/4;
            pac_x <= std_logic_vector(to_unsigned(PCOL(n mod NPOS)*32, 10));
            pac_y <= std_logic_vector(to_unsigned(PROW(n mod NPOS)*32, 10));
            pac_dir <= std_logic_vector(to_unsigned(n mod 4, 2));
            -- scatter for 3 positions, chase for 4, and so on
            if (n mod 7) < 3 then
                scatter <= '1';
            else
                scatter <= '0';
            end if;
            for i in 1 to 250 loop
                wait until rising_edge(clock) and tick = '1';
            end loop;
        end loop;

        -- Phase B: enable='0', positions must hold (checked by monitor)
        report "Phase B: enable='0' for 20 ticks";
        wait for period/4;
        enable <= '0';
        for i in 1 to 20 loop
            wait until rising_edge(clock) and tick = '1';
        end loop;
        wait for period/4;
        enable <= '1';

        -- Phase C: Pac-Man still, measure distances.  Three spots:
        -- his start tile (just below the ghost house), a bottom-left
        -- corner and a top-right corner, NSTILL ticks each.
        for m in 0 to NSPOT-1 loop
            report "Phase C" & integer'image(m)
                 & ": Pac-Man stands still at tile ("
                 & integer'image(SCOL(m)) & ","
                 & integer'image(SROW(m)) & ")";
            pac_x   <= std_logic_vector(to_unsigned(SCOL(m)*32, 10));
            pac_y   <= std_logic_vector(to_unsigned(SROW(m)*32, 10));
            pac_dir <= std_logic_vector(to_unsigned((m+1) mod 4, 2));
            if m = 1 then
                scatter <= '1';
            else
                scatter <= '0';
            end if;
            spot    <= m;
            measure <= '1';
            for i in 1 to NSTILL loop
                wait until rising_edge(clock) and tick = '1';
            end loop;
            wait for period/4;
        end loop;
        measure <= '0';

        -- Phase D: respawn
        report "Phase D: respawn";
        respawn <= '1';
        for i in 1 to 3 loop
            wait until rising_edge(clock) and tick = '1';
        end loop;
        wait for period/4;
        for k in 0 to NUM_GHOSTS-1 loop
            if (to_integer(unsigned(ghost_x(10*k+9 downto 10*k)))
                    /= GHOST_START_COL(k)*32) or
               (to_integer(unsigned(ghost_y(10*k+9 downto 10*k)))
                    /= GHOST_START_ROW(k)*32) then
                report "Ghost " & integer'image(k)
                     & " not at start tile during respawn"
                     severity error;
                errs := errs + 1;
            end if;
        end loop;
        respawn <= '0';
        for i in 1 to 50 loop
            wait until rising_edge(clock) and tick = '1';
        end loop;

        stim_err <= errs;
        wait for period;
        done <= true;
        wait;
    end process;

    ----------------------------------------------------------------------
    -- Monitor: checks on every clock, statistics, final report
    ----------------------------------------------------------------------
    process
        type int_arr_t   is array (0 to NUM_GHOSTS-1) of integer;
        type visit_t     is array (0 to NUM_TILES-1) of natural;
        type visit_arr_t is array (0 to NUM_GHOSTS-1) of visit_t;
        variable px, py:     int_arr_t := (others => 0);  -- previous
        variable last_dx:    int_arr_t := (others => 0);  -- last move
        variable last_dy:    int_arr_t := (others => 0);
        type sum_arr_t   is array (0 to NSPOT) of int_arr_t;
        variable dist_sum:   sum_arr_t := (others => (others => 0));
        variable visits:     visit_arr_t := (others => (others => 0));
        variable prev_valid: boolean := false;
        variable prev_move:  boolean := false; -- tick, enable, !respawn
        variable prev_resp:  boolean := false;
        variable x, y:       integer;
        variable dx, dy:     integer;
        variable gc, gr:     integer;          -- ghost center tile
        variable pc, pr:     integer;          -- Pac-Man center tile
        variable samples:    natural := 0;
        variable cur_dir:    int_arr_t := (others => 2);  -- UP at start
        variable got_dir:    integer;
        variable want_dir:   integer;
        variable checked:    int_arr_t := (others => 0);  -- decisions
        variable pend:       int_arr_t := (others => 0);  -- reverse due
        variable reversals:  int_arr_t := (others => 0);
        variable prev_scat:  std_logic := '1';
        variable back, bc, br: integer;
        variable back_ok:    boolean;
        variable errors:     natural := 0;
        variable ntiles:     natural;
        variable maxv:       natural;
        variable avg:        int_arr_t;
        variable line_s:     string(1 to MAP_COLS);
        variable v:          natural;
    begin
        wait until reset = '0';
        loop
            wait until rising_edge(clock);
            exit when done;
            pc := (to_integer(unsigned(pac_x)) + 16) / 32;
            pr := (to_integer(unsigned(pac_y)) + 16) / 32;
            for k in 0 to NUM_GHOSTS-1 loop
                x := to_integer(unsigned(ghost_x(10*k+9 downto 10*k)));
                y := to_integer(unsigned(ghost_y(10*k+9 downto 10*k)));

                -- even coordinates
                if (x mod 2 /= 0) or (y mod 2 /= 0) then
                    report "Ghost " & integer'image(k) & " odd position"
                        severity error;
                    errors := errors + 1;
                end if;

                -- no corner on a wall
                if (tile_is_wall(to_unsigned(x/32, 6),
                                 to_unsigned(y/32, 6)) = '1') or
                   (tile_is_wall(to_unsigned((x+31)/32, 6),
                                 to_unsigned(y/32, 6)) = '1') or
                   (tile_is_wall(to_unsigned(x/32, 6),
                                 to_unsigned((y+31)/32, 6)) = '1') or
                   (tile_is_wall(to_unsigned((x+31)/32, 6),
                                 to_unsigned((y+31)/32, 6)) = '1') then
                    report "Ghost " & integer'image(k)
                         & " overlaps a wall at x=" & integer'image(x)
                         & " y=" & integer'image(y) severity error;
                    errors := errors + 1;
                end if;

                if prev_valid and not prev_resp then
                    dx := x - px(k);
                    dy := y - py(k);
                    -- the short way round the screen (tunnel)
                    if (dx > SCREEN_W/2) then
                        dx := dx - SCREEN_W;
                    elsif (dx < -SCREEN_W/2) then
                        dx := dx + SCREEN_W;
                    end if;
                    if not prev_move then
                        -- no tick at the last edge: must not move
                        if (dx /= 0) or (dy /= 0) then
                            report "Ghost " & integer'image(k)
                                 & " moved without a tick"
                                 severity error;
                            errors := errors + 1;
                        end if;
                    elsif (dx /= 0) or (dy /= 0) then
                        -- one axis, 2 px
                        if not (((dx = 2 or dx = -2) and dy = 0) or
                                ((dy = 2 or dy = -2) and dx = 0)) then
                            report "Ghost " & integer'image(k)
                                 & " bad step" severity error;
                            errors := errors + 1;
                        end if;
                        -- direction actually taken
                        if dx = 2 then got_dir := 0;
                        elsif dx = -2 then got_dir := 1;
                        elsif dy = -2 then got_dir := 2;
                        else got_dir := 3;
                        end if;
                        -- Forced reversal after a mode switch: allowed
                        -- between tiles, or at a tile center when the
                        -- tile behind is open.
                        if (cur_dir(k) mod 2) = 0 then
                            back := cur_dir(k) + 1;
                        else
                            back := cur_dir(k) - 1;
                        end if;
                        back_ok := true;
                        if (px(k) mod 32 = 0) and (py(k) mod 32 = 0) then
                            bc := px(k)/32;
                            br := py(k)/32;
                            case back is
                                when 0 => bc := bc + 1;
                                when 1 => bc := bc - 1;
                                when 2 => br := br - 1;
                                when others => br := br + 1;
                            end case;
                            back_ok := not wall_at(bc, br);
                        end if;
                        if (pend(k) = 1) and back_ok then
                            reversals(k) := reversals(k) + 1;
                            if got_dir /= back then
                                report "Ghost " & integer'image(k)
                                     & " did not reverse after a mode"
                                     & " switch" severity error;
                                errors := errors + 1;
                            end if;
                        -- decision at an aligned tile: compare with model
                        elsif (px(k) mod 32 = 0) and (py(k) mod 32 = 0)
                        then
                            want_dir := ref_dir(k, px(k), py(k),
                                cur_dir(k),
                                to_integer(unsigned(pac_x)),
                                to_integer(unsigned(pac_y)),
                                to_integer(unsigned(pac_dir)),
                                px(0), py(0), scatter = '1');
                            checked(k) := checked(k) + 1;
                            if got_dir /= want_dir then
                                report "Ghost " & integer'image(k)
                                     & " at tile ("
                                     & integer'image(px(k)/32) & ","
                                     & integer'image(py(k)/32)
                                     & ") went " & integer'image(got_dir)
                                     & ", spec says "
                                     & integer'image(want_dir)
                                     severity error;
                                errors := errors + 1;
                            end if;
                        end if;
                        -- no turn mid-tile (except the forced reversal)
                        if (pend(k) = 0) and
                           ((px(k) mod 32 /= 0) or (py(k) mod 32 /= 0))
                           and ((last_dx(k) /= 0) or (last_dy(k) /= 0))
                           and ((dx /= last_dx(k)) or
                                (dy /= last_dy(k))) then
                            report "Ghost " & integer'image(k)
                                 & " turned mid-tile at x="
                                 & integer'image(px(k)) & " y="
                                 & integer'image(py(k)) severity error;
                            errors := errors + 1;
                        end if;
                        last_dx(k) := dx;
                        last_dy(k) := dy;
                        cur_dir(k) := got_dir;
                        pend(k)    := 0;
                    end if;
                end if;
                if prev_resp then
                    last_dx(k) := 0;
                    last_dy(k) := 0;
                    cur_dir(k) := 2;     -- respawn faces UP
                    pend(k)    := 0;
                end if;
                -- mode switch seen at this edge: reverse on next move
                if (scatter /= prev_scat) and (respawn = '0') then
                    pend(k) := 1;
                end if;

                -- statistics, once per tick
                if (tick = '1') then
                    gc := ((x + 16) / 32) mod MAP_COLS;
                    gr := (y + 16) / 32;
                    visits(k)(gr*MAP_COLS + gc) :=
                        visits(k)(gr*MAP_COLS + gc) + 1;
                    if (measure = '1') then
                        dist_sum(spot)(k) := dist_sum(spot)(k)
                                     + abs(gc - pc) + abs(gr - pr);
                        dist_sum(NSPOT)(k) := dist_sum(NSPOT)(k)
                                     + abs(gc - pc) + abs(gr - pr);
                    end if;
                end if;

                px(k) := x;
                py(k) := y;
            end loop;
            if (tick = '1') and (measure = '1') then
                samples := samples + 1;
            end if;
            prev_valid := true;
            prev_move  := (tick = '1') and (enable = '1')
                          and (respawn = '0');
            prev_resp  := (respawn = '1');
            prev_scat  := scatter;
        end loop;

        -- Final report
        wait for 1 ns;
        errors := errors + stim_err;
        for k in 0 to NUM_GHOSTS-1 loop
            ntiles := 0;
            maxv   := 1;
            for t in 0 to NUM_TILES-1 loop
                if visits(k)(t) > 0 then
                    ntiles := ntiles + 1;
                end if;
                if visits(k)(t) > maxv then
                    maxv := visits(k)(t);
                end if;
            end loop;
            report "Ghost " & integer'image(k) & " (PERSONALITY="
                 & integer'image(k) & "): visited "
                 & integer'image(ntiles) & " tiles, "
                 & integer'image(checked(k))
                 & " turn decisions matched the spec model, "
                 & integer'image(reversals(k)) & " mode-switch reversals";
            -- average distance x100, per spot and over all of phase C
            for m in 0 to NSPOT loop
                if m = NSPOT then
                    avg(k) := (dist_sum(m)(k) * 100) / samples;
                    v      := avg(k);
                else
                    v := (dist_sum(m)(k) * 100) / NSTILL;
                end if;
                report "    average distance to Pac-Man, "
                     & spot_name(m) & ": "
                     & integer'image(v / 100) & "."
                     & integer'image((v mod 100) / 10)
                     & integer'image(v mod 10) & " tiles";
            end loop;
            if ntiles < MIN_TILES then
                report "Ghost " & integer'image(k)
                     & " did not leave its start area" severity error;
                errors := errors + 1;
            end if;

            -- heat map: '#' wall, ' ' never visited, 1..9 = how often
            report "Heat map of ghost " & integer'image(k)
                 & " (rows 1-14):";
            for r in 1 to MAP_ROWS-1 loop
                for c in 0 to MAP_COLS-1 loop
                    v := visits(k)(r*MAP_COLS + c);
                    if WALL_ROM(r)(c) = '1' then
                        line_s(c+1) := '#';
                    elsif v = 0 then
                        line_s(c+1) := ' ';
                    else
                        line_s(c+1) := character'val(
                            character'pos('1') + ((v-1)*9)/maxv);
                    end if;
                end loop;
                report "  |" & line_s & "|";
            end loop;
        end loop;

        for k in 0 to NUM_GHOSTS-1 loop
            if checked(k) < 100 then
                report "Ghost " & integer'image(k)
                     & ": too few decisions checked" severity error;
                errors := errors + 1;
            end if;
        end loop;

        report "Samples in phase C: " & integer'image(samples);
        if errors = 0 then
            report "ghost_sim: PASS (every turn matched the spec model: "
                 & integer'image(checked(0)) & ", "
                 & integer'image(checked(1)) & ", "
                 & integer'image(checked(2)) & ", "
                 & integer'image(checked(3)) & " decisions)";
        else
            report "ghost_sim: FAIL, " & integer'image(errors)
                 & " error(s)" severity error;
        end if;
        wait;
    end process;

end arch;
