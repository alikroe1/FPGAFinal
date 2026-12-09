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
-- Revision 0.07 - maze 2: tiles (4,3), (15,3), (6,5), (13,5) made walls
--                 so an EATEN ghost always reaches its home tile instead
--                 of looping (pacman_pkg_sim homing-convergence check);
--                 maze 2 pellet total changed from 130 to 126
-- Revision 0.06 - art_rom component; renderer ART_BRAM generic
--                 (Task 7, full-screen pictures)
-- Revision 0.05 - renderer component: maze_i/ghost_mode_i/cherry_i/
--                 invincible_i ports (Task 6)
-- Revision 0.04 - ghost component: power_i/fright_i/eaten_i/rand_i/
--                 mode_o ports (frightened and eaten modes, Task 5)
-- Revision 0.03 - Four mazes (MAZES), tunnel row with wrapping
--                 tile_is_wall, wrap_add / wrap_sub, power pellets
--                 ('o'), cherry tile ('C'), ST_TITLE, ghost modes,
--                 timing constants, new component ports (see CHANGES.md)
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

    -- The mazes.  '#' = wall, '.' = pellet, 'o' = power pellet,
    -- ' ' = empty floor, 'P' = Pac-Man start tile, 'G' = ghost start
    -- tiles (4), 'C' = cherry tile (empty floor).  Row 0 is the HUD and
    -- stays blank.  Rows 1 and 14 are walls.  Columns 0 and 19 are
    -- walls except on one tunnel row, whose end tiles are ' ' and where
    -- sprites wrap from one side of the screen to the other.
    -- P, G and C are on the same tiles in every maze (the start tiles
    -- are generics); pacman_pkg_sim checks this and that every open
    -- tile can be reached.
    ----------------------------------------------------------------------
    constant NUM_MAZES: natural := 4;
    type maze_txt_t is array (0 to MAP_ROWS-1) of string(1 to MAP_COLS);
    type maze_set_t is array (0 to NUM_MAZES-1) of maze_txt_t;
    constant MAZES: maze_set_t := (
        (   -- maze 0: the first maze, tunnel on row 10
            "                    ",   -- 0  HUD
            "####################",   -- 1
            "#o.......##.......o#",   -- 2
            "#.##.###.##.###.##.#",   -- 3
            "#..................#",   -- 4
            "#.##.#.######.#.##.#",   -- 5
            "#....#...##...#....#",   -- 6
            "####.###.GG.###.####",   -- 7
            "####.#..G..G..#.####",   -- 8
            "####.#.######.#.####",   -- 9
            " ........##........ ",   -- 10 tunnel
            "#.##.###.##.###.##.#",   -- 11
            "#o.......PC.......o#",   -- 12
            "#.#...#.####.#...#.#",   -- 13
            "####################"    -- 14
        ),
        (   -- maze 1: tunnel on row 8
            "                    ",
            "####################",
            "#o..#....##....#..o#",
            "#.#.#.##.##.##.#.#.#",
            "#.#..............#.#",
            "#...#.#.####.#.#...#",
            "###..#........#..###",
            "####.###.GG.###.####",
            " ....#..G..G..#.... ",
            "####.#.######.#.####",
            "#..................#",
            "#.##.#.######.#.##.#",
            "#o...#...PC...#...o#",
            "#...#..#....#..#...#",
            "####################"
        ),
        (   -- maze 2: tunnel on row 4
            "                    ",
            "####################",
            "#o....#......#....o#",
            "#.#####.#..#.#####.#",
            " .................. ",
            "#.#.############.#.#",
            "#.#...#......#...#.#",
            "####.###.GG.###.####",
            "####.#..G..G..#.####",
            "####.#.######.#.####",
            "#........##........#",
            "#.#.##.#....#.##.#.#",
            "#o#....#.PC.#....#o#",
            "#...#....##....#...#",
            "####################"
        ),
        (   -- maze 3: tunnel on row 6
            "                    ",
            "####################",
            "#o.#............#.o#",
            "#.#..#..####..#..#.#",
            "#.#.##........##.#.#",
            "#...#..#.##.#..#...#",
            " ....#........#.... ",
            "####.###.GG.###.####",
            "####.#..G..G..#.####",
            "####.#.######.#.####",
            "#....#........#....#",
            "#.##.#...##...#.##.#",
            "#o..#....PC....#..o#",
            "#.##..#.####.#..##.#",
            "####################"
        )
    );
    constant MAZE_TXT: maze_txt_t := MAZES(0);  -- first maze

    -- Wall ROMs: WALL_ROMS(maze)(row)(col) = '1' when that tile is a wall.
    type wall_rom_t is array (0 to MAP_ROWS-1)
        of std_logic_vector(MAP_COLS-1 downto 0);
    type wall_set_t is array (0 to NUM_MAZES-1) of wall_rom_t;
    function build_walls(txt: maze_txt_t) return wall_rom_t;
    constant WALL_ROMS: wall_set_t;
    constant WALL_ROM:  wall_rom_t;   -- maze 0

    -- One bit per tile, index = row*MAP_COLS+col.
    subtype tile_bits_t is std_logic_vector(NUM_TILES-1 downto 0);
    type tile_set_t is array (0 to NUM_MAZES-1) of tile_bits_t;
    type nat_maze_t is array (0 to NUM_MAZES-1) of natural;
    -- '1' on the tiles whose character is one of chars
    function build_tiles(txt: maze_txt_t; chars: string) return tile_bits_t;
    function count_tiles(txt: maze_txt_t; chars: string) return natural;
    constant MAZE_PELLETS:      tile_set_t;  -- '.' and 'o'
    constant MAZE_POWER:        tile_set_t;  -- 'o' only
    constant MAZE_PELLET_TOTAL: nat_maze_t;  -- 124, 134, 126, 130
    constant PELLET_INIT:       tile_bits_t; -- maze 0
    constant PELLET_TOTAL:      natural;     -- maze 0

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
    constant CHERRY_COL:      natural;
    constant CHERRY_ROW:      natural;

    ----------------------------------------------------------------------
    -- Helper functions (all synthesizable, pure)
    ----------------------------------------------------------------------
    -- '1' if tile (col,row) of the maze is a wall or outside the map.
    -- col = MAP_COLS (right of column 19) and col = 2**col'length-1
    -- (column 0 minus 1) are the tiles across the tunnel.
    function tile_is_wall(maze: unsigned; col: unsigned; row: unsigned)
        return std_logic;
    -- The same for maze 0 (used by the test benches).
    function tile_is_wall(col: unsigned; row: unsigned) return std_logic;
    -- row*MAP_COLS+col, for indexing the pellet vector.
    function tile_index(col: unsigned; row: unsigned) return natural;
    -- x+step and x-step on the 640 px wide screen, wrapping round for
    -- the tunnel.  x and the result are 0..SCREEN_W-1.
    function wrap_add(x: unsigned(9 downto 0); step: natural)
        return unsigned;
    function wrap_sub(x: unsigned(9 downto 0); step: natural)
        return unsigned;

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
    constant ST_TITLE:    std_logic_vector(2 downto 0) := "101";

    ----------------------------------------------------------------------
    -- Ghost modes (2 bits) driven by ghost, read by game_state, renderer
    ----------------------------------------------------------------------
    constant GM_NORMAL: std_logic_vector(1 downto 0) := "00";
    constant GM_FRIGHT: std_logic_vector(1 downto 0) := "01";
    constant GM_EATEN:  std_logic_vector(1 downto 0) := "10";

    -- Times in frame ticks (60 per second) and cherry pellet counts
    constant FRIGHT_TICKS: natural := 360;  -- frightened time, 6 s
    constant CHERRY_TICKS: natural := 600;  -- cherry stays 10 s
    constant CHERRY_AT_1:  natural := 30;   -- pellets eaten in a maze
    constant CHERRY_AT_2:  natural := 80;   -- when a cherry appears

    -- Full-screen pictures in art_pkg: 0 title, 1 win, 2 game over
    constant NUM_ART: natural := 3;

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
        generic(
            ART_BRAM: std_logic_vector(NUM_ART-1 downto 0) := (others => '0')
        );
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
            maze_i:       in  std_logic_vector(1 downto 0);
            ghost_mode_i: in  std_logic_vector(2*NUM_GHOSTS-1 downto 0);
            cherry_i:     in  std_logic;
            invincible_i: in  std_logic;
            -- to the VGA connector (all aligned, registered)
            red_o:      out std_logic_vector(3 downto 0);
            green_o:    out std_logic_vector(3 downto 0);
            blue_o:     out std_logic_vector(3 downto 0);
            hsync_o:    out std_logic;
            vsync_o:    out std_logic
        );
    end component;

    component art_rom
        generic(
            IMAGE:    natural := 0;      -- 0 title, 1 win, 2 game over
            USE_BRAM: boolean := false   -- true = block RAM
        );
        port(
            clock_i: in  std_logic;
            addr_i:  in  std_logic_vector(16 downto 0); -- row*320+col
            data_o:  out std_logic_vector(1 downto 0)   -- 1 clock later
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
            maze_i:    in  std_logic_vector(1 downto 0); -- maze number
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
            maze_i:     in  std_logic_vector(1 downto 0);
            pac_x_i:    in  std_logic_vector(9 downto 0);
            pac_y_i:    in  std_logic_vector(9 downto 0);
            pac_dir_i:  in  std_logic_vector(1 downto 0);
            scatter_i:  in  std_logic;  -- '1' = scatter mode
            power_i:    in  std_logic;  -- 1 clock: power pellet eaten
            fright_i:   in  std_logic;  -- '1' = frightened time running
            eaten_i:    in  std_logic;  -- 1 clock: this ghost was eaten
            rand_i:     in  std_logic_vector(15 downto 0); -- lfsr16
            blinky_x_i: in  std_logic_vector(9 downto 0); -- ghost 0
            blinky_y_i: in  std_logic_vector(9 downto 0);
            ghost_x_o:  out std_logic_vector(9 downto 0);
            ghost_y_o:  out std_logic_vector(9 downto 0);
            mode_o:     out std_logic_vector(1 downto 0)  -- GM_*
        );
    end component;

    -- Person D ----------------------------------------------------------
    component game_state
        port(
            clock_i:      in  std_logic;
            reset_i:      in  std_logic;
            tick_i:       in  std_logic;
            start_i:      in  std_logic;  -- 1-clock pulse (start button)
            pac_x_i:      in  std_logic_vector(9 downto 0);
            pac_y_i:      in  std_logic_vector(9 downto 0);
            ghost_x_i:    in  std_logic_vector(10*NUM_GHOSTS-1 downto 0);
            ghost_y_i:    in  std_logic_vector(10*NUM_GHOSTS-1 downto 0);
            ghost_mode_i: in  std_logic_vector(2*NUM_GHOSTS-1 downto 0);
            pellets_o:    out std_logic_vector(NUM_TILES-1 downto 0);
            score_o:      out std_logic_vector(15 downto 0); -- 4 BCD
            lives_o:      out std_logic_vector(1 downto 0);
            state_o:      out std_logic_vector(2 downto 0);
            enable_o:     out std_logic;  -- movement allowed
            respawn_o:    out std_logic;  -- hold everyone at start
            scatter_o:    out std_logic;  -- '1' = ghosts in scatter mode
            maze_o:       out std_logic_vector(1 downto 0);
            power_o:      out std_logic;  -- 1 clock: power pellet eaten
            fright_o:     out std_logic;  -- '1' = frightened time running
            eaten_o:      out std_logic_vector(NUM_GHOSTS-1 downto 0);
            cherry_o:     out std_logic;  -- '1' = cherry on its tile
            invincible_o: out std_logic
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

    function build_tiles(txt: maze_txt_t; chars: string)
        return tile_bits_t is
        variable ret: tile_bits_t := (others => '0');
    begin
        for r in 0 to MAP_ROWS-1 loop
            for c in 0 to MAP_COLS-1 loop
                for k in chars'range loop
                    if (txt(r)(c+1) = chars(k)) then
                        ret(r*MAP_COLS+c) := '1';
                    end if;
                end loop;
            end loop;
        end loop;
        return ret;
    end build_tiles;

    function count_tiles(txt: maze_txt_t; chars: string) return natural is
        variable n: natural := 0;
    begin
        for r in 0 to MAP_ROWS-1 loop
            for c in 0 to MAP_COLS-1 loop
                for k in chars'range loop
                    if (txt(r)(c+1) = chars(k)) then
                        n := n+1;
                    end if;
                end loop;
            end loop;
        end loop;
        return n;
    end count_tiles;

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

    constant WALL_ROMS: wall_set_t := (
        build_walls(MAZES(0)), build_walls(MAZES(1)),
        build_walls(MAZES(2)), build_walls(MAZES(3)));
    constant WALL_ROM: wall_rom_t := WALL_ROMS(0);
    constant MAZE_PELLETS: tile_set_t := (
        build_tiles(MAZES(0), ".o"), build_tiles(MAZES(1), ".o"),
        build_tiles(MAZES(2), ".o"), build_tiles(MAZES(3), ".o"));
    constant MAZE_POWER: tile_set_t := (
        build_tiles(MAZES(0), "o"), build_tiles(MAZES(1), "o"),
        build_tiles(MAZES(2), "o"), build_tiles(MAZES(3), "o"));
    constant MAZE_PELLET_TOTAL: nat_maze_t := (
        count_tiles(MAZES(0), ".o"), count_tiles(MAZES(1), ".o"),
        count_tiles(MAZES(2), ".o"), count_tiles(MAZES(3), ".o"));
    constant PELLET_INIT:  tile_bits_t := MAZE_PELLETS(0);
    constant PELLET_TOTAL: natural     := MAZE_PELLET_TOTAL(0);

    constant PAC_START_COL: natural := find_col(MAZE_TXT, 'P', 0);
    constant PAC_START_ROW: natural := find_row(MAZE_TXT, 'P', 0);
    constant GHOST_START_COL: nat_array_t := (
        find_col(MAZE_TXT, 'G', 0), find_col(MAZE_TXT, 'G', 1),
        find_col(MAZE_TXT, 'G', 2), find_col(MAZE_TXT, 'G', 3));
    constant GHOST_START_ROW: nat_array_t := (
        find_row(MAZE_TXT, 'G', 0), find_row(MAZE_TXT, 'G', 1),
        find_row(MAZE_TXT, 'G', 2), find_row(MAZE_TXT, 'G', 3));
    constant CHERRY_COL: natural := find_col(MAZE_TXT, 'C', 0);
    constant CHERRY_ROW: natural := find_row(MAZE_TXT, 'C', 0);

    function tile_is_wall(maze: unsigned; col: unsigned; row: unsigned)
        return std_logic is
        variable c: natural;
    begin
        c := to_integer(col);
        if (c = MAP_COLS) then
            c := 0;                       -- right of column 19
        elsif (c = 2**col'length - 1) then
            c := MAP_COLS-1;              -- left of column 0
        end if;
        if (c >= MAP_COLS) or (to_integer(row) >= MAP_ROWS) then
            return '1';
        end if;
        return WALL_ROMS(to_integer(maze))(to_integer(row))(c);
    end tile_is_wall;

    function tile_is_wall(col: unsigned; row: unsigned) return std_logic is
    begin
        return tile_is_wall(to_unsigned(0, 2), col, row);
    end tile_is_wall;

    function tile_index(col: unsigned; row: unsigned) return natural is
    begin
        return to_integer(row)*MAP_COLS + to_integer(col);
    end tile_index;

    function wrap_add(x: unsigned(9 downto 0); step: natural)
        return unsigned is
    begin
        if (to_integer(x) + step >= SCREEN_W) then
            return x + step - SCREEN_W;
        end if;
        return x + step;
    end wrap_add;

    function wrap_sub(x: unsigned(9 downto 0); step: natural)
        return unsigned is
    begin
        if (to_integer(x) < step) then
            return x + (SCREEN_W - step);
        end if;
        return x - step;
    end wrap_sub;

end package body pacman_pkg;
