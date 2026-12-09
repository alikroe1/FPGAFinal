--------------------------------------------------------------------------
-- Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
-- Engineer:       Pac-Man team (shared package test)
-- Create Date:    2026-12-08
-- Design Name:    pacman
-- Module Name:    pacman_pkg_sim
-- Project Name:   FPGA Pac-Man
-- Target Devices: simulation only
-- Tool versions:  Vivado 2025.1 simulator (--2008)
-- Description:
--   Self-checking test of the maze data and helpers in pacman_pkg
--   (Lecture 10 test bench style).  For every maze it checks: blank
--   HUD row, wall rows 1 and 14, exactly one tunnel row with open
--   ends, 4 power pellets, P / G / C on the same tiles as maze 0,
--   every open tile reachable from P (with tunnel wrap), the pellet
--   totals, and that the wall ROM matches the text.  It also checks
--   tile_is_wall at the tunnel ends and wrap_add / wrap_sub, and
--   (homing-convergence check) that an eaten ghost following
--   ghost.vhd's direction rule reaches its own start tile from every
--   possible (tile, incoming direction) state, in every maze, without
--   the state repeating or exceeding 400 steps (F1 regression guard).
-- Dependencies:   pacman_pkg
-- Revision:
-- Revision 0.02 - Homing-convergence check for GM_EATEN added (F1);
--                 maze 2 pellet total updated from 130 to 126
-- Revision 0.01 - File Created
--------------------------------------------------------------------------
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.pacman_pkg.all;

entity pacman_pkg_sim is
end pacman_pkg_sim;

architecture arch of pacman_pkg_sim is
begin
    process
        variable errors: natural := 0;
        variable checks: natural := 0;
        type int_tiles_t is array (0 to NUM_TILES-1) of integer;
        variable seen:   int_tiles_t;
        variable queue:  int_tiles_t;
        variable qh, qt, cur, c, r, nc, nr, n, tun: integer;
        type int4_t is array (0 to 3) of integer;
        constant DC: int4_t := (1, -1, 0, 0);
        constant DR: int4_t := (0, 0, -1, 1);
        constant ZERO: tile_bits_t := (others => '0');

        -- Homing-convergence check state: (row*MAP_COLS+col)*4+dir
        type visit_t is array (0 to MAP_ROWS*MAP_COLS*4 - 1) of boolean;
        variable visited: visit_t;
        variable hcol, hrow, gc, gr, gd, idx, nstep, nc2, nr2, nd2: integer;
        variable reached: boolean;

        procedure check(cond: boolean; msg: string) is
        begin
            checks := checks + 1;
            if (not cond) then
                errors := errors + 1;
                report "CHECK FAILED: " & msg severity error;
            end if;
        end procedure;

        function ch(m: natural; rr: natural; cc: natural) return character is
        begin
            return MAZES(m)(rr)(cc+1);
        end function;

        function u(v: natural; w: natural) return unsigned is
        begin
            return to_unsigned(v, w);
        end function;

        -- '1' when tile (col,row) of maze mz is open; col may be -1
        -- (left of column 0) or MAP_COLS (right of column MAP_COLS-1),
        -- which tile_is_wall treats as the tunnel straddle.
        function open_at(mz: natural; col, row: integer) return boolean is
            variable cu: unsigned(5 downto 0);
        begin
            if (col = -1) then
                cu := to_unsigned(2**6 - 1, 6);   -- left of column 0
            else
                cu := to_unsigned(col, 6);         -- 0..MAP_COLS
            end if;
            return tile_is_wall(u(mz, 2), cu, u(row, 6)) = '0';
        end function;

        -- One step of the ghost.vhd direction rule (GM_EATEN target =
        -- (tc,tr)): among the open neighbours of (c,r), excluding the
        -- reverse of the incoming direction d unless that reverse is
        -- the only open neighbour (dead end), pick the smallest squared
        -- distance to the target; ties broken in order up, left, down,
        -- right.  The distance column is -1 left of column 0 and
        -- MAP_COLS right of column MAP_COLS-1 (tunnel straddle); the
        -- resulting position wraps across the tunnel.  Direction codes
        -- match DIR_RIGHT/LEFT/UP/DOWN: 0=right, 1=left, 2=up, 3=down.
        procedure ghost_step(mz: natural; c, r, d, tc, tr: integer;
                              nc, nr, nd: out integer) is
            constant hdc: int4_t := (1, -1, 0, 0);
            constant hdr: int4_t := (0, 0, -1, 1);
            constant tie: int4_t := (2, 1, 3, 0);  -- up, left, down, right
            variable opn:  int4_t;
            variable cand: int4_t;
            variable pcc, prr, rev, best, dist, dc, i, dd: integer;
            variable any_cand: boolean;
        begin
            for i in 0 to 3 loop
                if open_at(mz, c + hdc(i), r + hdr(i)) then
                    opn(i) := 1;
                else
                    opn(i) := 0;
                end if;
            end loop;
            if (d mod 2 = 0) then    -- reverse: invert bit 0 (no xor on integer)
                rev := d + 1;
            else
                rev := d - 1;
            end if;
            cand := opn;
            cand(rev) := 0;
            any_cand := (cand(0) = 1) or (cand(1) = 1) or
                        (cand(2) = 1) or (cand(3) = 1);
            if (not any_cand) then
                cand := opn;
            end if;
            best := integer'high;
            dd   := d;
            for i in 0 to 3 loop
                dc := tie(i);
                if (cand(dc) = 1) then
                    pcc := c + hdc(dc);   -- unwrapped neighbour column
                    prr := r + hdr(dc);
                    dist := (pcc - tc)*(pcc - tc) + (prr - tr)*(prr - tr);
                    if (dist < best) then
                        best := dist;
                        dd   := dc;
                    end if;
                end if;
            end loop;
            nc := (c + hdc(dd) + MAP_COLS) mod MAP_COLS;
            nr := r + hdr(dd);
            nd := dd;
        end procedure;
    begin
        for m in 0 to NUM_MAZES-1 loop
            check(MAZES(m)(0) = (1 to MAP_COLS => ' '),
                  "maze " & integer'image(m) & ": row 0 not blank");
            check(MAZES(m)(1) = (1 to MAP_COLS => '#'),
                  "maze " & integer'image(m) & ": row 1 not wall");
            check(MAZES(m)(MAP_ROWS-1) = (1 to MAP_COLS => '#'),
                  "maze " & integer'image(m) & ": last row not wall");

            -- exactly one tunnel row, both ends ' '
            n := 0;
            tun := -1;
            for rr in 1 to MAP_ROWS-1 loop
                if (ch(m, rr, 0) /= '#') or (ch(m, rr, MAP_COLS-1) /= '#') then
                    n := n + 1;
                    tun := rr;
                    check((ch(m, rr, 0) = ' ') and (ch(m, rr, MAP_COLS-1) = ' '),
                          "maze " & integer'image(m) & ": tunnel ends not ' '");
                end if;
            end loop;
            check(n = 1, "maze " & integer'image(m) & ": " &
                  integer'image(n) & " tunnel rows");

            -- fixed tiles and counts
            check(build_tiles(MAZES(m), "P") = build_tiles(MAZES(0), "P"),
                  "maze " & integer'image(m) & ": P moved");
            check(build_tiles(MAZES(m), "G") = build_tiles(MAZES(0), "G"),
                  "maze " & integer'image(m) & ": G moved");
            check(build_tiles(MAZES(m), "C") = build_tiles(MAZES(0), "C"),
                  "maze " & integer'image(m) & ": C moved");
            check(count_tiles(MAZES(m), "o") = 4,
                  "maze " & integer'image(m) & ": not 4 power pellets");
            check(count_tiles(MAZES(m), ".o") = MAZE_PELLET_TOTAL(m),
                  "maze " & integer'image(m) & ": MAZE_PELLET_TOTAL wrong");
            check(MAZE_PELLET_TOTAL(m) > CHERRY_AT_2,
                  "maze " & integer'image(m) & ": too few pellets");
            check((MAZE_POWER(m) and not MAZE_PELLETS(m)) = ZERO,
                  "maze " & integer'image(m) & ": power tile not a pellet");

            -- wall ROM equals the text
            n := 0;
            for rr in 0 to MAP_ROWS-1 loop
                for cc in 0 to MAP_COLS-1 loop
                    if ((ch(m, rr, cc) = '#') xor
                        (tile_is_wall(u(m, 2), u(cc, 6), u(rr, 6)) = '1')) then
                        n := n + 1;
                    end if;
                end loop;
            end loop;
            check(n = 0, "maze " & integer'image(m) & ": wall ROM differs");

            -- every open tile reachable from P (columns wrap)
            for i in 0 to NUM_TILES-1 loop
                seen(i) := 0;
            end loop;
            queue(0) := PAC_START_ROW*MAP_COLS + PAC_START_COL;
            seen(queue(0)) := 1;
            qh := 0;
            qt := 1;
            while (qh < qt) loop
                cur := queue(qh);
                qh := qh + 1;
                c := cur mod MAP_COLS;
                r := cur / MAP_COLS;
                for d in 0 to 3 loop
                    nc := (c + DC(d) + MAP_COLS) mod MAP_COLS;
                    nr := r + DR(d);
                    if (nr >= 1) and (nr < MAP_ROWS) then
                        if (ch(m, nr, nc) /= '#') and
                           (seen(nr*MAP_COLS+nc) = 0) then
                            seen(nr*MAP_COLS+nc) := 1;
                            queue(qt) := nr*MAP_COLS+nc;
                            qt := qt + 1;
                        end if;
                    end if;
                end loop;
            end loop;
            n := 0;
            for rr in 1 to MAP_ROWS-1 loop
                for cc in 0 to MAP_COLS-1 loop
                    if (ch(m, rr, cc) /= '#') and (seen(rr*MAP_COLS+cc) = 0) then
                        n := n + 1;
                    end if;
                end loop;
            end loop;
            check(n = 0, "maze " & integer'image(m) & ": " &
                  integer'image(n) & " unreachable tiles");

            -- tunnel ends seen through tile_is_wall
            if (tun > 0) then
                check(tile_is_wall(u(m, 2), u(MAP_COLS, 6), u(tun, 6)) = '0',
                      "maze " & integer'image(m) & ": col 20 on tunnel row");
                check(tile_is_wall(u(m, 2), u(63, 6), u(tun, 6)) = '0',
                      "maze " & integer'image(m) & ": col -1 (6 bit)");
                check(tile_is_wall(u(m, 2), u(31, 5), u(tun, 5)) = '0',
                      "maze " & integer'image(m) & ": col -1 (5 bit)");
            end if;
            check(tile_is_wall(u(m, 2), u(MAP_COLS, 6), u(2, 6)) = '1',
                  "maze " & integer'image(m) & ": col 20 on row 2");
            check(tile_is_wall(u(m, 2), u(63, 6), u(2, 6)) = '1',
                  "maze " & integer'image(m) & ": col -1 on row 2");
            check(tile_is_wall(u(m, 2), u(25, 6), u(4, 6)) = '1',
                  "maze " & integer'image(m) & ": col 25");
            check(tile_is_wall(u(m, 2), u(4, 6), u(MAP_ROWS, 6)) = '1',
                  "maze " & integer'image(m) & ": row 15");

            -- Homing-convergence check (F1): for this maze, every
            -- ghost's own start tile (GM_EATEN target) and every open
            -- tile x incoming-direction start state that could ever
            -- arise, following ghost.vhd's direction rule (ghost_step
            -- above) must reach the start tile without the (tile,
            -- direction) state repeating and without exceeding 400
            -- steps.  This is what makes an eaten ghost in maze 2
            -- always come home instead of looping forever (F1).
            for g in 0 to NUM_GHOSTS-1 loop
                hcol := GHOST_START_COL(g);
                hrow := GHOST_START_ROW(g);
                for r in 1 to MAP_ROWS-2 loop
                    for c in 0 to MAP_COLS-1 loop
                        if open_at(m, c, r) then
                            for d in 0 to 3 loop
                                if open_at(m, c - DC(d), r - DR(d)) then
                                    gc := c;
                                    gr := r;
                                    gd := d;
                                    for i in visited'range loop
                                        visited(i) := false;
                                    end loop;
                                    nstep   := 0;
                                    reached := false;
                                    homing: loop
                                        if (gc = hcol) and (gr = hrow) then
                                            reached := true;
                                            exit homing;
                                        end if;
                                        idx := (gr*MAP_COLS + gc)*4 + gd;
                                        if visited(idx) then
                                            exit homing;  -- state repeats
                                        end if;
                                        visited(idx) := true;
                                        nstep := nstep + 1;
                                        if nstep > 400 then
                                            exit homing;  -- too many steps
                                        end if;
                                        ghost_step(m, gc, gr, gd, hcol, hrow,
                                                   nc2, nr2, nd2);
                                        gc := nc2;
                                        gr := nr2;
                                        gd := nd2;
                                    end loop homing;
                                    check(reached,
                                        "maze " & integer'image(m) &
                                        " home " & integer'image(g) &
                                        " start (" & integer'image(c) & "," &
                                        integer'image(r) & "," &
                                        integer'image(d) &
                                        "): eaten ghost never reaches home" &
                                        " (loop or >400 steps, " &
                                        integer'image(nstep) & " taken)");
                                end if;
                            end loop;
                        end if;
                    end loop;
                end loop;
            end loop;
        end loop;

        check(wrap_add(u(SCREEN_W-2, 10), 2) = 0, "wrap_add at right edge");
        check(wrap_add(u(100, 10), 2) = 102, "wrap_add in the middle");
        check(wrap_sub(u(0, 10), 2) = SCREEN_W-2, "wrap_sub at left edge");
        check(wrap_sub(u(100, 10), 2) = 98, "wrap_sub in the middle");
        check((PAC_START_COL = 9) and (PAC_START_ROW = 12), "P tile");
        check((CHERRY_COL = 10) and (CHERRY_ROW = 12), "C tile");
        check((GHOST_START_COL(0) = 9) and (GHOST_START_ROW(0) = 7) and
              (GHOST_START_COL(3) = 11) and (GHOST_START_ROW(3) = 8),
              "G tiles");
        check(PELLET_INIT = MAZE_PELLETS(0), "PELLET_INIT alias");
        check(PELLET_TOTAL = MAZE_PELLET_TOTAL(0), "PELLET_TOTAL alias");
        check(WALL_ROM = WALL_ROMS(0), "WALL_ROM alias");
        check((MAZE_PELLET_TOTAL(0) = 124) and (MAZE_PELLET_TOTAL(1) = 134) and
              (MAZE_PELLET_TOTAL(2) = 126) and (MAZE_PELLET_TOTAL(3) = 130),
              "pellet totals");

        if (errors = 0) then
            report "pacman_pkg_sim: PASS (" & integer'image(checks) & " checks)";
        else
            report "pacman_pkg_sim: FAIL (" & integer'image(errors) & " of " &
                   integer'image(checks) & " checks failed)" severity error;
        end if;
        wait;
    end process;
end arch;
