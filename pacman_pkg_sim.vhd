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
--   tile_is_wall at the tunnel ends and wrap_add / wrap_sub.
-- Dependencies:   pacman_pkg
-- Revision:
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
              (MAZE_PELLET_TOTAL(2) = 130) and (MAZE_PELLET_TOTAL(3) = 130),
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
