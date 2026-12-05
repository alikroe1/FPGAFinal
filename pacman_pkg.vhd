--------------------------------------------------------------------------
-- Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
-- Engineer:       Pac-Man team (shared file - owned by the whole team)
-- Create Date:    2026-12-04
-- Design Name:    pacman
-- Module Name:    pacman_pkg
-- Project Name:   FPGA Pac-Man (simple version)
-- Target Devices: Digilent Cmod A7-35T (xc7a35tcpg236-1)
-- Tool versions:  Vivado 2026.1 (also checked with GHDL, --std=08)
-- Description:
--   Shared package (Lecture 10: "VHDL Packages ... can be used to
--   control definitions across a team project").  It holds:
--     * screen / tile constants
--     * the maze, written as readable text and converted at
--       elaboration time into a wall ROM and an initial pellet map
--     * direction and game-state codes
--     * helper functions (tile_is_wall, tile_index)
--     * the component declarations = the interface contract between
--       the four team members.  DO NOT change a component without
--       telling the whole team.
-- Dependencies:   IEEE.std_logic_1164, IEEE.numeric_std
-- Revision:
-- Revision 0.02 - ghost: PERSONALITY generic, pac_dir_i and
--                 blinky_x_i/blinky_y_i ports (team ghost spec);
--                 scatter_i (ghost) and scatter_o (game_state)
-- Revision 0.01 - File Created
-- Additional Comments:
--   Coordinate system: x grows right, y grows down, (0,0) is the
--   top-left visible pixel.  Every sprite is one tile (32x32) and its
--   position is the screen pixel of its top-left corner.
--   tile column = x(9 downto 5), tile row = y(9 downto 5).
--------------------------------------------------------------------------
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

package pacman_pkg is

    ----------------------------------------------------------------------
    -- Screen and tile geometry
    ----------------------------------------------------------------------
    constant SCREEN_W:   natural := 640;  -- visible pixels per line
    constant SCREEN_H:   natural := 480;  -- visible lines per frame
    constant TILE_SIZE:  natural := 32;   -- pixels per tile side
    constant TILE_BITS:  natural := 5;    -- log2(TILE_SIZE)
    constant MAP_COLS:   natural := 20;   -- 640 / 32
    constant MAP_ROWS:   natural := 15;   -- 480 / 32 (row 0 = HUD)
    constant NUM_TILES:  natural := MAP_COLS*MAP_ROWS;  -- 300
    constant NUM_GHOSTS: natural := 4;

    ----------------------------------------------------------------------
    -- The maze.  '#' = wall, '.' = pellet, ' ' = empty floor,
    -- 'P' = Pac-Man start tile, 'G' = ghost start tiles (4 of them).
    -- Row 0 is the heads-up display (score / lives / message) and must
    -- stay blank.  Rows 1 and 14 and columns 0 and 19 are the border.
    ----------------------------------------------------------------------
    type maze_txt_t is array (0 to MAP_ROWS-1) of string(1 to MAP_COLS);
    constant MAZE_TXT: maze_txt_t := (
        "                    ",   -- 0  HUD
        "####################",   -- 1
        "#........##........#",   -- 2
        "#.##.###.##.###.##.#",   -- 3
        "#..................#",   -- 4
        "#.##.#.######.#.##.#",   -- 5
        "#....#...##...#....#",   -- 6
        "####.###.GG.###.####",   -- 7
        "####.#..G..G..#.####",   -- 8
        "####.#.######.#.####",   -- 9
        "#........##........#",   -- 10
        "#.##.###.##.###.##.#",   -- 11
        "#........P.........#",   -- 12
        "#.#...#.####.#...#.#",   -- 13
        "####################"    -- 14
    );

    -- Wall ROM: WALL_ROM(row)(col) = '1' when that tile is a wall.
    type wall_rom_t is array (0 to MAP_ROWS-1)
        of std_logic_vector(MAP_COLS-1 downto 0);
    function build_walls(txt: maze_txt_t) return wall_rom_t;
    constant WALL_ROM: wall_rom_t;

    -- Initial pellet map, one bit per tile, index = row*MAP_COLS+col.
    function build_pellets(txt: maze_txt_t) return std_logic_vector;
    function count_pellets(txt: maze_txt_t) return natural;
    constant PELLET_INIT:  std_logic_vector(NUM_TILES-1 downto 0);
    constant PELLET_TOTAL: natural;  -- 125 for the maze above

    -- Start tiles found in the maze text (n = which occurrence, 0..)
    function find_col(txt: maze_txt_t; ch: character; n: natural)
        return natural;
    function find_row(txt: maze_txt_t; ch: character; n: natural)
        return natural;
    type nat_array_t is array (0 to NUM_GHOSTS-1) of natural;
    constant PAC_START_COL:   natural;
    constant PAC_START_ROW:   natural;
    constant GHOST_START_COL: nat_array_t;
    constant GHOST_START_ROW: nat_array_t;

    ----------------------------------------------------------------------
    -- Helper functions (all synthesizable, pure)
    ----------------------------------------------------------------------
    -- '1' if tile (col,row) is a wall OR is outside the map.
    function tile_is_wall(col: unsigned; row: unsigned) return std_logic;
    -- row*MAP_COLS+col, for indexing the pellet vector.
    function tile_index(col: unsigned; row: unsigned) return natural;

    ----------------------------------------------------------------------
    -- Direction codes (2 bits)
    ----------------------------------------------------------------------
    constant DIR_RIGHT: std_logic_vector(1 downto 0) := "00";
    constant DIR_LEFT:  std_logic_vector(1 downto 0) := "01";
    constant DIR_UP:    std_logic_vector(1 downto 0) := "10";
    constant DIR_DOWN:  std_logic_vector(1 downto 0) := "11";
    -- Note: the reverse of a direction is obtained by inverting bit 0.

    ----------------------------------------------------------------------
    -- Game state codes (3 bits) driven by game_state, read by renderer
    ----------------------------------------------------------------------
    constant ST_READY:    std_logic_vector(2 downto 0) := "000";
    constant ST_PLAYING:  std_logic_vector(2 downto 0) := "001";
    constant ST_DYING:    std_logic_vector(2 downto 0) := "010";
    constant ST_WIN:      std_logic_vector(2 downto 0) := "011";
    constant ST_GAMEOVER: std_logic_vector(2 downto 0) := "100";

    ----------------------------------------------------------------------
    -- Component declarations: the team interface contract
    ----------------------------------------------------------------------
    -- Person A ----------------------------------------------------------
    component vga_sync
        port(
            clock_i:     in  std_logic;  -- 25.2 MHz pixel clock
            reset_i:     in  std_logic;  -- asynchronous, active high
            hsync_o:     out std_logic;  -- active low
            vsync_o:     out std_logic;  -- active low
            video_on_o:  out std_logic;  -- '1' inside 640x480
            pixel_x_o:   out std_logic_vector(9 downto 0); -- 0..799
            pixel_y_o:   out std_logic_vector(9 downto 0); -- 0..524
            frame_tick_o: out std_logic  -- 1 clock pulse at (0,480)
        );
    end component;

    component renderer
        port(
            clock_i:    in  std_logic;
            reset_i:    in  std_logic;
            -- beam position from vga_sync (same clock cycle)
            pixel_x_i:  in  std_logic_vector(9 downto 0);
            pixel_y_i:  in  std_logic_vector(9 downto 0);
            video_on_i: in  std_logic;
            hsync_i:    in  std_logic;
            vsync_i:    in  std_logic;
            -- game objects
            pellets_i:  in  std_logic_vector(NUM_TILES-1 downto 0);
            pac_x_i:    in  std_logic_vector(9 downto 0);
            pac_y_i:    in  std_logic_vector(9 downto 0);
            pac_dir_i:  in  std_logic_vector(1 downto 0);
            ghost_x_i:  in  std_logic_vector(10*NUM_GHOSTS-1 downto 0);
            ghost_y_i:  in  std_logic_vector(10*NUM_GHOSTS-1 downto 0);
            score_i:    in  std_logic_vector(15 downto 0); -- 4 BCD
            lives_i:    in  std_logic_vector(1 downto 0);
            state_i:    in  std_logic_vector(2 downto 0);
            -- to the VGA connector (all aligned, registered)
            red_o:      out std_logic_vector(3 downto 0);
            green_o:    out std_logic_vector(3 downto 0);
            blue_o:     out std_logic_vector(3 downto 0);
            hsync_o:    out std_logic;
            vsync_o:    out std_logic
        );
    end component;

    -- Person B ----------------------------------------------------------
    component btn_debounce
        generic(
            NBTN:     natural   := 4;      -- number of buttons
            ACTIVE:   std_logic := '0';    -- level when pressed
            PRESCALE: natural   := 25200   -- clocks per sample (1 kHz)
        );
        port(
            clock_i:   in  std_logic;
            reset_i:   in  std_logic;
            buttons_i: in  std_logic_vector(NBTN-1 downto 0); -- raw pins
            pressed_o: out std_logic_vector(NBTN-1 downto 0); -- '1'=down
            rising_o:  out std_logic_vector(NBTN-1 downto 0)  -- 1 pulse
        );
    end component;

    component pacman_ctrl
        generic(
            STEP: natural := 2   -- pixels moved per frame tick
        );
        port(
            clock_i:   in  std_logic;
            reset_i:   in  std_logic;
            tick_i:    in  std_logic;  -- frame tick (1 clock pulse)
            enable_i:  in  std_logic;  -- '1' = movement allowed
            respawn_i: in  std_logic;  -- '1' = hold at start tile
            up_i:      in  std_logic;  -- debounced levels, '1'=pressed
            down_i:    in  std_logic;
            left_i:    in  std_logic;
            right_i:   in  std_logic;
            pac_x_o:   out std_logic_vector(9 downto 0);
            pac_y_o:   out std_logic_vector(9 downto 0);
            pac_dir_o: out std_logic_vector(1 downto 0)
        );
    end component;

    -- Person C ----------------------------------------------------------
    component lfsr16
        generic(
            SEED: std_logic_vector(15 downto 0) := x"ACE1" -- not zero!
        );
        port(
            clock_i:  in  std_logic;
            reset_i:  in  std_logic;
            enable_i: in  std_logic;
            value_o:  out std_logic_vector(15 downto 0)
        );
    end component;

    component ghost
        generic(
            START_COL:   natural := 9;
            START_ROW:   natural := 7;
            PERSONALITY: natural := 0  -- 0 Blinky, 1 Pinky, 2 Inky,
                                       -- 3 Clyde (see ghost.vhd)
        );
        port(
            clock_i:    in  std_logic;
            reset_i:    in  std_logic;
            tick_i:     in  std_logic;
            enable_i:   in  std_logic;
            respawn_i:  in  std_logic;
            pac_x_i:    in  std_logic_vector(9 downto 0);
            pac_y_i:    in  std_logic_vector(9 downto 0);
            pac_dir_i:  in  std_logic_vector(1 downto 0);
            scatter_i:  in  std_logic;  -- '1' = scatter mode
            blinky_x_i: in  std_logic_vector(9 downto 0); -- ghost 0
            blinky_y_i: in  std_logic_vector(9 downto 0);
            ghost_x_o:  out std_logic_vector(9 downto 0);
            ghost_y_o:  out std_logic_vector(9 downto 0)
        );
    end component;

    -- Person D ----------------------------------------------------------
    component game_state
        port(
            clock_i:   in  std_logic;
            reset_i:   in  std_logic;
            tick_i:    in  std_logic;
            start_i:   in  std_logic;  -- 1-clock pulse (start button)
            pac_x_i:   in  std_logic_vector(9 downto 0);
            pac_y_i:   in  std_logic_vector(9 downto 0);
            ghost_x_i: in  std_logic_vector(10*NUM_GHOSTS-1 downto 0);
            ghost_y_i: in  std_logic_vector(10*NUM_GHOSTS-1 downto 0);
            pellets_o: out std_logic_vector(NUM_TILES-1 downto 0);
            score_o:   out std_logic_vector(15 downto 0); -- 4 BCD
            lives_o:   out std_logic_vector(1 downto 0);
            state_o:   out std_logic_vector(2 downto 0);
            enable_o:  out std_logic;  -- movement allowed
            respawn_o: out std_logic;  -- hold everyone at start
            scatter_o: out std_logic   -- '1' = ghosts in scatter mode
        );
    end component;

    component pacman_top
        generic(
            DEBOUNCE_PRESCALE: natural := 25200
        );
        port(
            clock_i:   in  std_logic;  -- 25.2 MHz pixel clock
            reset_i:   in  std_logic;  -- synchronized, active high
            dir_btn_i: in  std_logic_vector(3 downto 0); -- U,D,L,R raw
                                                         -- active low
            start_i:   in  std_logic;  -- raw, active high (BTN1)
            red_o:     out std_logic_vector(3 downto 0);
            green_o:   out std_logic_vector(3 downto 0);
            blue_o:    out std_logic_vector(3 downto 0);
            hsync_o:   out std_logic;
            vsync_o:   out std_logic;
            led_o:     out std_logic_vector(1 downto 0)
        );
    end component;

end package pacman_pkg;

package body pacman_pkg is

    function build_walls(txt: maze_txt_t) return wall_rom_t is
        variable ret: wall_rom_t := (others => (others => '0'));
    begin
        for r in 0 to MAP_ROWS-1 loop
            for c in 0 to MAP_COLS-1 loop
                if (txt(r)(c+1) = '#') then
                    ret(r)(c) := '1';
                end if;
            end loop;
        end loop;
        return ret;
    end build_walls;

    function build_pellets(txt: maze_txt_t) return std_logic_vector is
        variable ret: std_logic_vector(NUM_TILES-1 downto 0)
            := (others => '0');
    begin
        for r in 0 to MAP_ROWS-1 loop
            for c in 0 to MAP_COLS-1 loop
                if (txt(r)(c+1) = '.') then
                    ret(r*MAP_COLS+c) := '1';
                end if;
            end loop;
        end loop;
        return ret;
    end build_pellets;

    function count_pellets(txt: maze_txt_t) return natural is
        variable n: natural := 0;
    begin
        for r in 0 to MAP_ROWS-1 loop
            for c in 0 to MAP_COLS-1 loop
                if (txt(r)(c+1) = '.') then
                    n := n+1;
                end if;
            end loop;
        end loop;
        return n;
    end count_pellets;

    function find_col(txt: maze_txt_t; ch: character; n: natural)
        return natural is
        variable k: natural := 0;
    begin
        for r in 0 to MAP_ROWS-1 loop
            for c in 0 to MAP_COLS-1 loop
                if (txt(r)(c+1) = ch) then
                    if (k = n) then
                        return c;
                    end if;
                    k := k+1;
                end if;
            end loop;
        end loop;
        return 0;
    end find_col;

    function find_row(txt: maze_txt_t; ch: character; n: natural)
        return natural is
        variable k: natural := 0;
    begin
        for r in 0 to MAP_ROWS-1 loop
            for c in 0 to MAP_COLS-1 loop
                if (txt(r)(c+1) = ch) then
                    if (k = n) then
                        return r;
                    end if;
                    k := k+1;
                end if;
            end loop;
        end loop;
        return 0;
    end find_row;

    constant WALL_ROM:     wall_rom_t := build_walls(MAZE_TXT);
    constant PELLET_INIT:  std_logic_vector(NUM_TILES-1 downto 0)
                           := build_pellets(MAZE_TXT);
    constant PELLET_TOTAL: natural := count_pellets(MAZE_TXT);

    constant PAC_START_COL: natural := find_col(MAZE_TXT, 'P', 0);
    constant PAC_START_ROW: natural := find_row(MAZE_TXT, 'P', 0);
    constant GHOST_START_COL: nat_array_t := (
        find_col(MAZE_TXT, 'G', 0), find_col(MAZE_TXT, 'G', 1),
        find_col(MAZE_TXT, 'G', 2), find_col(MAZE_TXT, 'G', 3));
    constant GHOST_START_ROW: nat_array_t := (
        find_row(MAZE_TXT, 'G', 0), find_row(MAZE_TXT, 'G', 1),
        find_row(MAZE_TXT, 'G', 2), find_row(MAZE_TXT, 'G', 3));

    function tile_is_wall(col: unsigned; row: unsigned) return std_logic is
    begin
        if (to_integer(col) >= MAP_COLS) or
           (to_integer(row) >= MAP_ROWS) then
            return '1';
        end if;
        return WALL_ROM(to_integer(row))(to_integer(col));
    end tile_is_wall;

    function tile_index(col: unsigned; row: unsigned) return natural is
    begin
        return to_integer(row)*MAP_COLS + to_integer(col);
    end tile_index;

end package body pacman_pkg;
