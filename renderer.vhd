--------------------------------------------------------------------------
-- Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
-- Engineer:       Person A (Video)
-- Create Date:    2026-12-04
-- Design Name:    pacman
-- Module Name:    renderer
-- Project Name:   FPGA Pac-Man (simple version)
-- Target Devices: Digilent Cmod A7-35T (xc7a35tcpg236-1)
-- Tool versions:  Vivado 2026.1 (also checked with GHDL, --std=08)
-- Description:
--   "Race the beam" renderer (Lecture 7): no frame buffer.  For every
--   pixel it checks which objects the beam is on and picks a 4-bit
--   per channel color.  The work is split into a 4-stage pipeline
--   (Lecture 9); hsync, vsync and video_on travel down the same
--   pipeline so red/green/blue/hsync/vsync leave aligned.
--     S1: tile lookups (walls + 8 neighbors, pellet index), sprite
--         box offsets, HUD character code, icon slot.
--     S2: pellet bit, ghost bitmap ROM, font ROM, squares for the
--         Pac-Man circles (dx*dx+dy*dy, Lecture 5 multiplication).
--     S3: circle/mouth compares, font bit, ghost priority.
--     S4: priority color mux, blanking, output registers.
--   Latency: outputs belong to the pixel that was on pixel_x_i /
--   pixel_y_i 4 clocks earlier (hsync_o/vsync_o are delayed by 4 too).
--   Drawing priority (front to back):
--     HUD text / life icons (row 0 only), ghost 0..3 (0 in front),
--     Pac-Man, pellets, walls, black background.
-- Dependencies:   pacman_pkg
-- Revision:
-- Revision 0.01 - File Created
-- Additional Comments:
--   Pac-Man mouth animation: phase = bits 4..3 of (pac_x xor pac_y):
--   "00" wide open, "01" half open, "10" closed, "11" half open.  It
--   changes every 8 pixels of movement and freezes when he stops.
--   DYING: Pac-Man blinks (frame counter bit 3, about 4 Hz).
--------------------------------------------------------------------------
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.pacman_pkg.all;

entity renderer is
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
end renderer;

architecture arch of renderer is

    ----------------------------------------------------------------------
    -- Colors: 12 bits = red & green & blue, 4 bits each
    ----------------------------------------------------------------------
    subtype color_t is unsigned(11 downto 0);
    constant C_BLACK:     color_t := x"000";
    constant C_WALL_LINE: color_t := x"33F";  -- bright blue outline
    constant C_WALL_FILL: color_t := x"003";  -- dark blue fill
    constant C_PELLET:    color_t := x"FCA";  -- light peach
    constant C_PAC:       color_t := x"FF0";  -- yellow
    constant C_EYE:       color_t := x"FFF";  -- white
    constant C_PUPIL:     color_t := x"22C";  -- blue
    constant C_TEXT:      color_t := x"FFF";  -- white
    constant C_TEXT_RED:  color_t := x"F00";
    type ghost_color_t is array (0 to NUM_GHOSTS-1) of color_t;
    constant GHOST_COLOR: ghost_color_t := (
        x"F00",   -- 0 red
        x"FBD",   -- 1 pink
        x"0FF",   -- 2 cyan
        x"FB4"    -- 3 orange
    );

    ----------------------------------------------------------------------
    -- Sizes for the circle tests.  The offset from the box center is
    -- kept doubled so it is a whole number: u = 2*dx-31 (odd, -31..31).
    -- A pixel is inside a circle of radius r when u*u+v*v <= (2r)^2.
    ----------------------------------------------------------------------
    constant R2_PAC:  natural := 729;  -- radius 13.5 -> 27*27
    constant R2_ICON: natural := 441;  -- radius 10.5 -> 21*21

    ----------------------------------------------------------------------
    -- Font ROM (Lecture 5/6 style user-defined array type).
    -- 26 glyphs, 8 rows of 8 bits each, bit 7 = leftmost pixel.
    -- Glyphs are 5x7 in columns 1..5 and rows 0..6.  Address =
    -- code*8 + row.  Codes 0..9 are the digits, so a BCD digit is its
    -- own code.  Code 31 (and every unused code) is blank.
    ----------------------------------------------------------------------
    constant CH_A:     natural := 10;
    constant CH_C:     natural := 11;
    constant CH_D:     natural := 12;
    constant CH_E:     natural := 13;
    constant CH_G:     natural := 14;
    constant CH_I:     natural := 15;
    constant CH_M:     natural := 16;
    constant CH_N:     natural := 17;
    constant CH_O:     natural := 18;
    constant CH_R:     natural := 19;
    constant CH_S:     natural := 20;
    constant CH_U:     natural := 21;
    constant CH_V:     natural := 22;
    constant CH_W:     natural := 23;
    constant CH_Y:     natural := 24;
    constant CH_BANG:  natural := 25;
    constant CH_BLANK: natural := 31;

    type font_rom_t is array (0 to 255) of unsigned(7 downto 0);
    constant FONT_ROM: font_rom_t := (
        --  0: '0'
        "00111000", "01000100", "01001100", "01010100",
        "01100100", "01000100", "00111000", "00000000",
        --  1: '1'
        "00010000", "00110000", "00010000", "00010000",
        "00010000", "00010000", "00111000", "00000000",
        --  2: '2'
        "00111000", "01000100", "00000100", "00001000",
        "00010000", "00100000", "01111100", "00000000",
        --  3: '3'
        "01111100", "00001000", "00010000", "00001000",
        "00000100", "01000100", "00111000", "00000000",
        --  4: '4'
        "00001000", "00011000", "00101000", "01001000",
        "01111100", "00001000", "00001000", "00000000",
        --  5: '5'
        "01111100", "01000000", "01111000", "00000100",
        "00000100", "01000100", "00111000", "00000000",
        --  6: '6'
        "00011000", "00100000", "01000000", "01111000",
        "01000100", "01000100", "00111000", "00000000",
        --  7: '7'
        "01111100", "00000100", "00001000", "00010000",
        "00100000", "00100000", "00100000", "00000000",
        --  8: '8'
        "00111000", "01000100", "01000100", "00111000",
        "01000100", "01000100", "00111000", "00000000",
        --  9: '9'
        "00111000", "01000100", "01000100", "00111100",
        "00000100", "00001000", "00110000", "00000000",
        -- 10: 'A'
        "00111000", "01000100", "01000100", "01111100",
        "01000100", "01000100", "01000100", "00000000",
        -- 11: 'C'
        "00111000", "01000100", "01000000", "01000000",
        "01000000", "01000100", "00111000", "00000000",
        -- 12: 'D'
        "01110000", "01001000", "01000100", "01000100",
        "01000100", "01001000", "01110000", "00000000",
        -- 13: 'E'
        "01111100", "01000000", "01000000", "01111000",
        "01000000", "01000000", "01111100", "00000000",
        -- 14: 'G'
        "00111000", "01000100", "01000000", "01011100",
        "01000100", "01000100", "00111100", "00000000",
        -- 15: 'I'
        "00111000", "00010000", "00010000", "00010000",
        "00010000", "00010000", "00111000", "00000000",
        -- 16: 'M'
        "01000100", "01101100", "01010100", "01010100",
        "01000100", "01000100", "01000100", "00000000",
        -- 17: 'N'
        "01000100", "01000100", "01100100", "01010100",
        "01001100", "01000100", "01000100", "00000000",
        -- 18: 'O'
        "00111000", "01000100", "01000100", "01000100",
        "01000100", "01000100", "00111000", "00000000",
        -- 19: 'R'
        "01111000", "01000100", "01000100", "01111000",
        "01010000", "01001000", "01000100", "00000000",
        -- 20: 'S'
        "00111100", "01000000", "01000000", "00111000",
        "00000100", "00000100", "01111000", "00000000",
        -- 21: 'U'
        "01000100", "01000100", "01000100", "01000100",
        "01000100", "01000100", "00111000", "00000000",
        -- 22: 'V'
        "01000100", "01000100", "01000100", "01000100",
        "01000100", "00101000", "00010000", "00000000",
        -- 23: 'W'
        "01000100", "01000100", "01000100", "01010100",
        "01010100", "01010100", "00101000", "00000000",
        -- 24: 'Y'
        "01000100", "01000100", "00101000", "00010000",
        "00010000", "00010000", "00010000", "00000000",
        -- 25: '!'
        "00010000", "00010000", "00010000", "00010000",
        "00010000", "00000000", "00010000", "00000000",
        others => (others => '0')
    );

    ----------------------------------------------------------------------
    -- Ghost bitmap, 32x32, written as text and turned into two bit ROMs
    -- at elaboration time (same idea as the maze in pacman_pkg).
    --   '.' transparent, '#' body, 'W' eye white, 'B' pupil
    ----------------------------------------------------------------------
    type sprite_txt_t is array (0 to 31) of string(1 to 32);
    constant GHOST_TXT: sprite_txt_t := (
        "................................",  --  0
        "................................",  --  1
        "............########............",  --  2
        ".........##############.........",  --  3
        "........################........",  --  4
        "......####################......",  --  5
        ".....######################.....",  --  6
        ".....######################.....",  --  7
        "....########################....",  --  8
        "...#####WWWW########WWWW#####...",  --  9
        "...####WWWWWW######WWWWWW####...",  -- 10
        "...####WBBBBW######WBBBBW####...",  -- 11
        "..#####WBBBBW######WBBBBW#####..",  -- 12
        "..#####WBBBBW######WBBBBW#####..",  -- 13
        "..#####WBBBBW######WBBBBW#####..",  -- 14
        "..#####WWWWWW######WWWWWW#####..",  -- 15
        "..######WWWW########WWWW######..",  -- 16
        "..############################..",  -- 17
        "..############################..",  -- 18
        "..############################..",  -- 19
        "..############################..",  -- 20
        "..############################..",  -- 21
        "..############################..",  -- 22
        "..############################..",  -- 23
        "..############################..",  -- 24
        "..############################..",  -- 25
        "..############################..",  -- 26
        "...#####..#####..#####..#####...",  -- 27
        "....###....###....###....###....",  -- 28
        ".....#......#......#......#.....",  -- 29
        "................................",  -- 30
        "................................"   -- 31
    );

    -- ROM(row)(col) = '1' when the character at (row,col) is in chars
    type sprite_rom_t is array (0 to 31) of unsigned(31 downto 0);
    function build_sprite(txt: sprite_txt_t; chars: string)
        return sprite_rom_t is
        variable ret: sprite_rom_t := (others => (others => '0'));
    begin
        for r in 0 to 31 loop
            for c in 0 to 31 loop
                for k in chars'range loop
                    if (txt(r)(c+1) = chars(k)) then
                        ret(r)(c) := '1';
                    end if;
                end loop;
            end loop;
        end loop;
        return ret;
    end build_sprite;

    -- 2-bit pixel class = HI & LO:
    --   "00" none, "01" body, "10" eye white, "11" pupil
    constant GHOST_LO: sprite_rom_t := build_sprite(GHOST_TXT, "#B");
    constant GHOST_HI: sprite_rom_t := build_sprite(GHOST_TXT, "WB");

    ----------------------------------------------------------------------
    -- HUD text: character code for text cell 0..39 (16 px wide each)
    ----------------------------------------------------------------------
    function hud_char(cell:  unsigned(5 downto 0);
                      state: std_logic_vector(2 downto 0);
                      score: std_logic_vector(15 downto 0))
        return natural is
        variable c:   natural;
        variable ret: natural;
    begin
        c   := to_integer(cell);
        ret := CH_BLANK;
        -- left: "SCORE dddd" in cells 1..10
        case c is
            when 1  => ret := CH_S;
            when 2  => ret := CH_C;
            when 3  => ret := CH_O;
            when 4  => ret := CH_R;
            when 5  => ret := CH_E;
            when 7  => ret := to_integer(unsigned(score(15 downto 12)));
            when 8  => ret := to_integer(unsigned(score(11 downto 8)));
            when 9  => ret := to_integer(unsigned(score(7 downto 4)));
            when 10 => ret := to_integer(unsigned(score(3 downto 0)));
            when others => null;
        end case;
        -- center: message for the current game state
        if (state = ST_READY) then
            case c is                      -- "READY!" in cells 17..22
                when 17 => ret := CH_R;
                when 18 => ret := CH_E;
                when 19 => ret := CH_A;
                when 20 => ret := CH_D;
                when 21 => ret := CH_Y;
                when 22 => ret := CH_BANG;
                when others => null;
            end case;
        elsif (state = ST_GAMEOVER) then
            case c is                      -- "GAME OVER" in cells 15..23
                when 15 => ret := CH_G;
                when 16 => ret := CH_A;
                when 17 => ret := CH_M;
                when 18 => ret := CH_E;
                when 20 => ret := CH_O;
                when 21 => ret := CH_V;
                when 22 => ret := CH_E;
                when 23 => ret := CH_R;
                when others => null;
            end case;
        elsif (state = ST_WIN) then
            case c is                      -- "YOU WIN!" in cells 16..23
                when 16 => ret := CH_Y;
                when 17 => ret := CH_O;
                when 18 => ret := CH_U;
                when 20 => ret := CH_W;
                when 21 => ret := CH_I;
                when 22 => ret := CH_N;
                when 23 => ret := CH_BANG;
                when others => null;
            end case;
        end if;
        return ret;
    end hud_char;

    ----------------------------------------------------------------------
    -- Pipeline registers
    ----------------------------------------------------------------------
    type u5_ghost_t  is array (0 to NUM_GHOSTS-1) of unsigned(4 downto 0);
    type u2_ghost_t  is array (0 to NUM_GHOSTS-1) of unsigned(1 downto 0);

    -- frame counter (for the DYING blink), counts at (0,480)
    signal frame_cnt:   unsigned(3 downto 0);

    -- Stage 1
    signal s1_vid:      std_logic;
    signal s1_hs:       std_logic;
    signal s1_vs:       std_logic;
    signal s1_hud:      std_logic;   -- beam in map row 0
    signal s1_lx:       unsigned(4 downto 0);  -- position inside tile
    signal s1_ly:       unsigned(4 downto 0);
    signal s1_wall:     unsigned(8 downto 0);  -- see wall bit order
    signal s1_pel_ok:   std_logic;
    signal s1_pel_idx:  unsigned(8 downto 0);
    signal s1_pac_in:   std_logic;
    signal s1_pac_lx:   unsigned(4 downto 0);
    signal s1_pac_ly:   unsigned(4 downto 0);
    signal s1_gh_in:    unsigned(NUM_GHOSTS-1 downto 0);
    signal s1_gh_lx:    u5_ghost_t;
    signal s1_gh_ly:    u5_ghost_t;
    signal s1_txt:      std_logic;   -- beam in the text band
    signal s1_char:     unsigned(4 downto 0);
    signal s1_grow:     unsigned(2 downto 0);  -- glyph row
    signal s1_gcol:     unsigned(2 downto 0);  -- glyph column
    signal s1_txt_cls:  unsigned(1 downto 0);  -- 0 white,1 yellow,2 red
    signal s1_icon:     std_logic;   -- beam in a life-icon tile

    -- Stage 2
    signal s2_vid:      std_logic;
    signal s2_hs:       std_logic;
    signal s2_vs:       std_logic;
    signal s2_hud:      std_logic;
    signal s2_wall:     unsigned(1 downto 0);  -- 0 none,1 fill,2 line
    signal s2_pellet:   std_logic;
    signal s2_pac_in:   std_logic;
    signal s2_pac_r2:   unsigned(10 downto 0);
    signal s2_pac_f:    signed(6 downto 0);    -- forward offset
    signal s2_pac_s:    signed(6 downto 0);    -- |side offset|
    signal s2_phase:    unsigned(1 downto 0);  -- mouth phase
    signal s2_pac_show: std_logic;
    signal s2_gh_cls:   u2_ghost_t;
    signal s2_txt:      std_logic;
    signal s2_font:     unsigned(7 downto 0);
    signal s2_gcol:     unsigned(2 downto 0);
    signal s2_txt_cls:  unsigned(1 downto 0);
    signal s2_icon:     std_logic;
    signal s2_icon_r2:  unsigned(10 downto 0);
    signal s2_icon_f:   signed(6 downto 0);
    signal s2_icon_s:   signed(6 downto 0);

    -- Stage 3
    signal s3_vid:      std_logic;
    signal s3_hs:       std_logic;
    signal s3_vs:       std_logic;
    signal s3_hud:      std_logic;
    signal s3_wall:     unsigned(1 downto 0);
    signal s3_pellet:   std_logic;
    signal s3_pac:      std_logic;
    signal s3_gh_cls:   unsigned(1 downto 0);
    signal s3_gh_id:    unsigned(1 downto 0);
    signal s3_txt:      std_logic;
    signal s3_txt_cls:  unsigned(1 downto 0);
    signal s3_icon:     std_logic;

    -- Stage 4 (outputs)
    signal out_color:   color_t;
    signal out_hs:      std_logic;
    signal out_vs:      std_logic;

    -- Doubled offset from the center of a 32 px box: 2*d-31
    function center_offset(d: unsigned(4 downto 0)) return signed is
    begin
        return signed('0' & d & '1') - 32;   -- 7 bits, -31..31
    end center_offset;

    -- Magnitude of a center offset (-31..31 -> 0..31)
    function magnitude(a: signed(6 downto 0)) return signed is
    begin
        if (a < 0) then
            return -a;
        else
            return a;
        end if;
    end magnitude;

begin

    ----------------------------------------------------------------------
    -- Frame counter: steps once per frame at (0,480)
    ----------------------------------------------------------------------
    process(clock_i, reset_i)
    begin
        if (reset_i = '1') then
            frame_cnt <= (others => '0');
        elsif rising_edge(clock_i) then
            if (unsigned(pixel_x_i) = 0) and
               (unsigned(pixel_y_i) = SCREEN_H) then
                frame_cnt <= frame_cnt+1;
            end if;
        end if;
    end process;

    ----------------------------------------------------------------------
    -- Stage 1: tile and box lookups
    -- s1_wall bits: 0 center, 1 left, 2 right, 3 up, 4 down,
    --               5 up-left, 6 up-right, 7 down-left, 8 down-right
    ----------------------------------------------------------------------
    process(clock_i, reset_i)
        variable x, y:     unsigned(9 downto 0);
        variable col, row: unsigned(4 downto 0);
        variable dx, dy:   unsigned(10 downto 0);
        variable hy:       unsigned(9 downto 0);
        variable cell:     unsigned(5 downto 0);
    begin
        if (reset_i = '1') then
            s1_vid     <= '0';
            s1_hs      <= '1';
            s1_vs      <= '1';
            s1_hud     <= '0';
            s1_lx      <= (others => '0');
            s1_ly      <= (others => '0');
            s1_wall    <= (others => '0');
            s1_pel_ok  <= '0';
            s1_pel_idx <= (others => '0');
            s1_pac_in  <= '0';
            s1_pac_lx  <= (others => '0');
            s1_pac_ly  <= (others => '0');
            s1_gh_in   <= (others => '0');
            s1_gh_lx   <= (others => (others => '0'));
            s1_gh_ly   <= (others => (others => '0'));
            s1_txt     <= '0';
            s1_char    <= (others => '0');
            s1_grow    <= (others => '0');
            s1_gcol    <= (others => '0');
            s1_txt_cls <= (others => '0');
            s1_icon    <= '0';
        elsif rising_edge(clock_i) then
            x   := unsigned(pixel_x_i);
            y   := unsigned(pixel_y_i);
            col := x(9 downto 5);
            row := y(9 downto 5);

            s1_vid <= video_on_i;
            s1_hs  <= hsync_i;
            s1_vs  <= vsync_i;
            s1_lx  <= x(4 downto 0);
            s1_ly  <= y(4 downto 0);
            if (row = 0) then
                s1_hud <= '1';
            else
                s1_hud <= '0';
            end if;

            -- walls of this tile and its 8 neighbors (col-1 / row-1
            -- wrap to 31, which tile_is_wall treats as a wall)
            s1_wall(0) <= tile_is_wall(col,   row);
            s1_wall(1) <= tile_is_wall(col-1, row);
            s1_wall(2) <= tile_is_wall(col+1, row);
            s1_wall(3) <= tile_is_wall(col,   row-1);
            s1_wall(4) <= tile_is_wall(col,   row+1);
            s1_wall(5) <= tile_is_wall(col-1, row-1);
            s1_wall(6) <= tile_is_wall(col+1, row-1);
            s1_wall(7) <= tile_is_wall(col-1, row+1);
            s1_wall(8) <= tile_is_wall(col+1, row+1);

            -- pellet bit index (only inside the map)
            if (row < MAP_ROWS) and (col < MAP_COLS) then
                s1_pel_ok  <= '1';
                s1_pel_idx <= to_unsigned(tile_index(col, row), 9);
            else
                s1_pel_ok  <= '0';
                s1_pel_idx <= (others => '0');
            end if;

            -- Pac-Man box: 0 <= x-pac_x < 32 and 0 <= y-pac_y < 32.
            -- With 11-bit unsigned subtraction a negative difference
            -- wraps to a large number, so the test is "upper bits zero".
            dx := ('0' & x) - ('0' & unsigned(pac_x_i));
            dy := ('0' & y) - ('0' & unsigned(pac_y_i));
            s1_pac_lx <= dx(4 downto 0);
            s1_pac_ly <= dy(4 downto 0);
            if (dx(10 downto 5) = 0) and (dy(10 downto 5) = 0) then
                s1_pac_in <= '1';
            else
                s1_pac_in <= '0';
            end if;

            -- Ghost boxes, same test
            for k in 0 to NUM_GHOSTS-1 loop
                dx := ('0' & x)
                    - ('0' & unsigned(ghost_x_i(10*k+9 downto 10*k)));
                dy := ('0' & y)
                    - ('0' & unsigned(ghost_y_i(10*k+9 downto 10*k)));
                s1_gh_lx(k) <= dx(4 downto 0);
                s1_gh_ly(k) <= dy(4 downto 0);
                if (dx(10 downto 5) = 0) and (dy(10 downto 5) = 0) then
                    s1_gh_in(k) <= '1';
                else
                    s1_gh_in(k) <= '0';
                end if;
            end loop;

            -- HUD text band: y = 8..23, glyphs scaled 2x (16x16 cells)
            hy   := y - 8;
            cell := x(9 downto 4);
            if (y >= 8) and (y < 24) then
                s1_txt <= '1';
            else
                s1_txt <= '0';
            end if;
            s1_char <= to_unsigned(hud_char(cell, state_i, score_i), 5);
            s1_grow <= hy(3 downto 1);
            s1_gcol <= x(3 downto 1);
            if (cell <= 10) then
                s1_txt_cls <= "00";               -- score: white
            elsif (state_i = ST_GAMEOVER) then
                s1_txt_cls <= "10";               -- red
            else
                s1_txt_cls <= "01";               -- yellow
            end if;

            -- Life icons: tiles 17..19 of row 0, right aligned
            if (row = 0) and (col >= 17) and (col <= 19) and
               (19 - to_integer(col) < to_integer(unsigned(lives_i))) then
                s1_icon <= '1';
            else
                s1_icon <= '0';
            end if;
        end if;
    end process;

    ----------------------------------------------------------------------
    -- Stage 2: ROM lookups and squares
    ----------------------------------------------------------------------
    process(clock_i, reset_i)
        variable lx, ly: unsigned(4 downto 0);
        variable edge:   boolean;
        variable u, v:   signed(6 downto 0);
        variable r2:     signed(13 downto 0);
        variable cls:    unsigned(1 downto 0);
    begin
        if (reset_i = '1') then
            s2_vid      <= '0';
            s2_hs       <= '1';
            s2_vs       <= '1';
            s2_hud      <= '0';
            s2_wall     <= (others => '0');
            s2_pellet   <= '0';
            s2_pac_in   <= '0';
            s2_pac_r2   <= (others => '0');
            s2_pac_f    <= (others => '0');
            s2_pac_s    <= (others => '0');
            s2_phase    <= (others => '0');
            s2_pac_show <= '0';
            s2_gh_cls   <= (others => (others => '0'));
            s2_txt      <= '0';
            s2_font     <= (others => '0');
            s2_gcol     <= (others => '0');
            s2_txt_cls  <= (others => '0');
            s2_icon     <= '0';
            s2_icon_r2  <= (others => '0');
            s2_icon_f   <= (others => '0');
            s2_icon_s   <= (others => '0');
        elsif rising_edge(clock_i) then
            s2_vid <= s1_vid;
            s2_hs  <= s1_hs;
            s2_vs  <= s1_vs;
            s2_hud <= s1_hud;
            lx := s1_lx;
            ly := s1_ly;

            -- Wall: dark fill, 3 px bright line on every side that
            -- faces open floor, plus a 3x3 corner where both straight
            -- neighbors are walls but the diagonal one is open.
            if (s1_wall(0) = '1') then
                edge := (s1_wall(1) = '0' and lx < 3) or
                        (s1_wall(2) = '0' and lx > 28) or
                        (s1_wall(3) = '0' and ly < 3) or
                        (s1_wall(4) = '0' and ly > 28) or
                        (s1_wall(5) = '0' and lx < 3 and ly < 3) or
                        (s1_wall(6) = '0' and lx > 28 and ly < 3) or
                        (s1_wall(7) = '0' and lx < 3 and ly > 28) or
                        (s1_wall(8) = '0' and lx > 28 and ly > 28);
                if (edge) then
                    s2_wall <= "10";
                else
                    s2_wall <= "01";
                end if;
            else
                s2_wall <= "00";
            end if;

            -- Pellet: 6x6 square in the middle of the tile (13..18)
            if (s1_pel_ok = '1') and (lx >= 13) and (lx <= 18) and
               (ly >= 13) and (ly <= 18) and
               (pellets_i(to_integer(s1_pel_idx)) = '1') then
                s2_pellet <= '1';
            else
                s2_pellet <= '0';
            end if;

            -- Pac-Man: squared distance from the box center, and the
            -- offsets turned so that "forward" is the facing direction
            u  := center_offset(s1_pac_lx);
            v  := center_offset(s1_pac_ly);
            r2 := u*u + v*v;
            s2_pac_in <= s1_pac_in;
            s2_pac_r2 <= unsigned(r2(10 downto 0));
            case pac_dir_i is
                when DIR_RIGHT =>
                    s2_pac_f <= u;
                    s2_pac_s <= magnitude(v);
                when DIR_LEFT =>
                    s2_pac_f <= -u;
                    s2_pac_s <= magnitude(v);
                when DIR_UP =>
                    s2_pac_f <= -v;
                    s2_pac_s <= magnitude(u);
                when others =>                      -- DIR_DOWN
                    s2_pac_f <= v;
                    s2_pac_s <= magnitude(u);
            end case;
            s2_phase <= unsigned(pac_x_i(4 downto 3))
                        xor unsigned(pac_y_i(4 downto 3));
            if (state_i = ST_DYING) and (frame_cnt(3) = '1') then
                s2_pac_show <= '0';
            else
                s2_pac_show <= '1';
            end if;

            -- Ghost bitmaps
            for k in 0 to NUM_GHOSTS-1 loop
                cls := GHOST_HI(to_integer(s1_gh_ly(k)))
                               (to_integer(s1_gh_lx(k)))
                     & GHOST_LO(to_integer(s1_gh_ly(k)))
                               (to_integer(s1_gh_lx(k)));
                if (s1_gh_in(k) = '1') then
                    s2_gh_cls(k) <= cls;
                else
                    s2_gh_cls(k) <= "00";
                end if;
            end loop;

            -- Font ROM row for the current character
            s2_txt     <= s1_txt;
            s2_font    <= FONT_ROM(to_integer(s1_char & s1_grow));
            s2_gcol    <= s1_gcol;
            s2_txt_cls <= s1_txt_cls;

            -- Life icon: small circle in the tile, mouth facing left
            u  := center_offset(lx);
            v  := center_offset(ly);
            r2 := u*u + v*v;
            s2_icon    <= s1_icon;
            s2_icon_r2 <= unsigned(r2(10 downto 0));
            s2_icon_f  <= -u;
            s2_icon_s  <= magnitude(v);
        end if;
    end process;

    ----------------------------------------------------------------------
    -- Stage 3: compares and ghost priority
    ----------------------------------------------------------------------
    process(clock_i, reset_i)
        variable mouth: boolean;
        variable cls:   unsigned(1 downto 0);
        variable id:    unsigned(1 downto 0);
    begin
        if (reset_i = '1') then
            s3_vid     <= '0';
            s3_hs      <= '1';
            s3_vs      <= '1';
            s3_hud     <= '0';
            s3_wall    <= (others => '0');
            s3_pellet  <= '0';
            s3_pac     <= '0';
            s3_gh_cls  <= (others => '0');
            s3_gh_id   <= (others => '0');
            s3_txt     <= '0';
            s3_txt_cls <= (others => '0');
            s3_icon    <= '0';
        elsif rising_edge(clock_i) then
            s3_vid    <= s2_vid;
            s3_hs     <= s2_hs;
            s3_vs     <= s2_vs;
            s3_hud    <= s2_hud;
            s3_wall   <= s2_wall;
            s3_pellet <= s2_pellet;

            -- Pac-Man: inside circle and not inside the mouth wedge.
            -- Wide mouth: |side| <= forward (90 degree wedge).
            -- Half mouth: 2*|side| <= forward (about 53 degrees).
            case s2_phase is
                when "00" =>
                    mouth := (s2_pac_f > 0) and (s2_pac_s <= s2_pac_f);
                when "01" | "11" =>
                    mouth := (s2_pac_f > 0) and
                             (s2_pac_s + s2_pac_s <= s2_pac_f);
                when others =>
                    mouth := false;                  -- closed
            end case;
            if (s2_pac_in = '1') and (s2_pac_show = '1') and
               (s2_pac_r2 <= R2_PAC) and (not mouth) then
                s3_pac <= '1';
            else
                s3_pac <= '0';
            end if;

            -- Ghosts: lowest number in front
            cls := "00";
            id  := "00";
            for k in NUM_GHOSTS-1 downto 0 loop
                if (s2_gh_cls(k) /= "00") then
                    cls := s2_gh_cls(k);
                    id  := to_unsigned(k, 2);
                end if;
            end loop;
            s3_gh_cls <= cls;
            s3_gh_id  <= id;

            -- Text: pick the glyph bit (bit 7 = leftmost column)
            if (s2_txt = '1') and
               (s2_font(7 - to_integer(s2_gcol)) = '1') then
                s3_txt <= '1';
            else
                s3_txt <= '0';
            end if;
            s3_txt_cls <= s2_txt_cls;

            -- Life icon (wide open mouth)
            if (s2_icon = '1') and (s2_icon_r2 <= R2_ICON) and
               not ((s2_icon_f > 0) and (s2_icon_s <= s2_icon_f)) then
                s3_icon <= '1';
            else
                s3_icon <= '0';
            end if;
        end if;
    end process;

    ----------------------------------------------------------------------
    -- Stage 4: priority color mux, blanking, output registers
    ----------------------------------------------------------------------
    process(clock_i, reset_i)
    begin
        if (reset_i = '1') then
            out_color <= C_BLACK;
            out_hs    <= '1';
            out_vs    <= '1';
        elsif rising_edge(clock_i) then
            out_hs <= s3_hs;
            out_vs <= s3_vs;
            if (s3_vid = '0') then
                out_color <= C_BLACK;              -- blanking
            elsif (s3_hud = '1') then
                if (s3_txt = '1') then
                    case s3_txt_cls is
                        when "00"   => out_color <= C_TEXT;
                        when "10"   => out_color <= C_TEXT_RED;
                        when others => out_color <= C_PAC;
                    end case;
                elsif (s3_icon = '1') then
                    out_color <= C_PAC;
                else
                    out_color <= C_BLACK;
                end if;
            elsif (s3_gh_cls /= "00") then
                case s3_gh_cls is
                    when "01"   =>
                        out_color <= GHOST_COLOR(to_integer(s3_gh_id));
                    when "10"   => out_color <= C_EYE;
                    when others => out_color <= C_PUPIL;
                end case;
            elsif (s3_pac = '1') then
                out_color <= C_PAC;
            elsif (s3_pellet = '1') then
                out_color <= C_PELLET;
            elsif (s3_wall = "10") then
                out_color <= C_WALL_LINE;
            elsif (s3_wall = "01") then
                out_color <= C_WALL_FILL;
            else
                out_color <= C_BLACK;
            end if;
        end if;
    end process;

    -- Output ports
    red_o   <= std_logic_vector(out_color(11 downto 8));
    green_o <= std_logic_vector(out_color(7 downto 4));
    blue_o  <= std_logic_vector(out_color(3 downto 0));
    hsync_o <= out_hs;
    vsync_o <= out_vs;

end arch;
