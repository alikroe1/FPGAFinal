library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.pacman_pkg.all;
use work.art_pkg.all;

entity renderer is
    generic(
        ART_BRAM: std_logic_vector(NUM_ART-1 downto 0) := (others => '0')
    );
    port(
        clock_i:    in  std_logic;
        reset_i:    in  std_logic;
        pixel_x_i:  in  std_logic_vector(9 downto 0);
        pixel_y_i:  in  std_logic_vector(9 downto 0);
        video_on_i: in  std_logic;
        hsync_i:    in  std_logic;
        vsync_i:    in  std_logic;
        pellets_i:  in  std_logic_vector(NUM_TILES-1 downto 0);
        pac_x_i:    in  std_logic_vector(9 downto 0);
        pac_y_i:    in  std_logic_vector(9 downto 0);
        pac_dir_i:  in  std_logic_vector(1 downto 0);
        ghost_x_i:  in  std_logic_vector(10*NUM_GHOSTS-1 downto 0);
        ghost_y_i:  in  std_logic_vector(10*NUM_GHOSTS-1 downto 0);
        score_i:    in  std_logic_vector(15 downto 0);
        lives_i:    in  std_logic_vector(1 downto 0);
        state_i:    in  std_logic_vector(2 downto 0);
        maze_i:       in  std_logic_vector(1 downto 0);
        ghost_mode_i: in  std_logic_vector(2*NUM_GHOSTS-1 downto 0);
        cherry_i:     in  std_logic;
        invincible_i: in  std_logic;
        red_o:      out std_logic_vector(3 downto 0);
        green_o:    out std_logic_vector(3 downto 0);
        blue_o:     out std_logic_vector(3 downto 0);
        hsync_o:    out std_logic;
        vsync_o:    out std_logic
    );
end renderer;

architecture arch of renderer is

    subtype color_t is unsigned(11 downto 0);
    constant C_BLACK:     color_t := x"000";
    constant C_WALL_LINE: color_t := x"33F";
    constant C_WALL_FILL: color_t := x"003";
    constant C_PELLET:    color_t := x"FCA";
    constant C_PAC:       color_t := x"FF0";
    constant C_EYE:       color_t := x"FFF";
    constant C_PUPIL:     color_t := x"22C";
    constant C_TEXT:      color_t := x"FFF";
    constant C_TEXT_RED:  color_t := x"F00";
    constant C_FRIGHT:      color_t := x"22F";
    constant C_FRIGHT_FACE: color_t := x"FCA";
    constant C_EATEN:       color_t := x"FFF";
    constant C_CHERRY:      color_t := x"F00";
    constant C_STEM:        color_t := x"0A0";
    type ghost_color_t is array (0 to NUM_GHOSTS-1) of color_t;
    constant GHOST_COLOR: ghost_color_t := (
        x"F00",
        x"FBD",
        x"0FF",
        x"FB4"
    );

    constant R2_PAC:  natural := 729;
    constant R2_ICON: natural := 441;
    constant R2_POWER: natural := 144;  -- power pellet, radius 6 px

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
        "00111000", "01000100", "01001100", "01010100",
        "01100100", "01000100", "00111000", "00000000",
        
        "00010000", "00110000", "00010000", "00010000",
        "00010000", "00010000", "00111000", "00000000",
        
        "00111000", "01000100", "00000100", "00001000",
        "00010000", "00100000", "01111100", "00000000",
       
        "01111100", "00001000", "00010000", "00001000",
        "00000100", "01000100", "00111000", "00000000",
        
        "00001000", "00011000", "00101000", "01001000",
        "01111100", "00001000", "00001000", "00000000",
        
        "01111100", "01000000", "01111000", "00000100",
        "00000100", "01000100", "00111000", "00000000",
        
        "00011000", "00100000", "01000000", "01111000",
        "01000100", "01000100", "00111000", "00000000",
        
        "01111100", "00000100", "00001000", "00010000",
        "00100000", "00100000", "00100000", "00000000",
        
        "00111000", "01000100", "01000100", "00111000",
        "01000100", "01000100", "00111000", "00000000",
        
        "00111000", "01000100", "01000100", "00111100",
        "00000100", "00001000", "00110000", "00000000",
       
        "00111000", "01000100", "01000100", "01111100",
        "01000100", "01000100", "01000100", "00000000",
        
        "00111000", "01000100", "01000000", "01000000",
        "01000000", "01000100", "00111000", "00000000",
        
        "01110000", "01001000", "01000100", "01000100",
        "01000100", "01001000", "01110000", "00000000",
        
        "01111100", "01000000", "01000000", "01111000",
        "01000000", "01000000", "01111100", "00000000",
        
        "00111000", "01000100", "01000000", "01011100",
        "01000100", "01000100", "00111100", "00000000",
        
        "00111000", "00010000", "00010000", "00010000",
        "00010000", "00010000", "00111000", "00000000",
        
        "01000100", "01101100", "01010100", "01010100",
        "01000100", "01000100", "01000100", "00000000",
        
        "01000100", "01000100", "01100100", "01010100",
        "01001100", "01000100", "01000100", "00000000",
        
        "00111000", "01000100", "01000100", "01000100",
        "01000100", "01000100", "00111000", "00000000",
        
        "01111000", "01000100", "01000100", "01111000",
        "01010000", "01001000", "01000100", "00000000",
        
        "00111100", "01000000", "01000000", "00111000",
        "00000100", "00000100", "01111000", "00000000",
        
        "01000100", "01000100", "01000100", "01000100",
        "01000100", "01000100", "00111000", "00000000",
        
        "01000100", "01000100", "01000100", "01000100",
        "01000100", "00101000", "00010000", "00000000",
        
        "01000100", "01000100", "01000100", "01010100",
        "01010100", "01010100", "00101000", "00000000",
        
        "01000100", "01000100", "00101000", "00010000",
        "00010000", "00010000", "00010000", "00000000",
        
        "00010000", "00010000", "00010000", "00010000",
        "00010000", "00000000", "00010000", "00000000",
        others => (others => '0')
    );

    type sprite_txt_t is array (0 to 31) of string(1 to 32);
    constant GHOST_TXT: sprite_txt_t := (
        "................................",
        "................................",
        "............########............",
        ".........##############.........",
        "........################........",
        "......####################......",
        ".....######################.....",
        ".....######################.....",
        "....########################....",
        "...#####WWWW########WWWW#####...",
        "...####WWWWWW######WWWWWW####...",
        "...####WBBBBW######WBBBBW####...",
        "..#####WBBBBW######WBBBBW#####..",
        "..#####WBBBBW######WBBBBW#####..",
        "..#####WBBBBW######WBBBBW#####..",
        "..#####WWWWWW######WWWWWW#####..",
        "..######WWWW########WWWW######..",
        "..############################..",
        "..############################..",
        "..############################..",
        "..############################..",
        "..############################..",
        "..############################..",
        "..############################..",
        "..############################..",
        "..############################..",
        "..############################..",
        "...#####..#####..#####..#####...",
        "....###....###....###....###....",
        ".....#......#......#......#.....",
        "................................",
        "................................"
    );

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

    constant GHOST_LO: sprite_rom_t := build_sprite(GHOST_TXT, "#B");
    constant GHOST_HI: sprite_rom_t := build_sprite(GHOST_TXT, "WB");

    -- second skirt for the walking animation
    function with_skirt(txt: sprite_txt_t; a, b, c: string)
        return sprite_txt_t is
        variable ret: sprite_txt_t := txt;
    begin
        ret(27) := a;
        ret(28) := b;
        ret(29) := c;
        return ret;
    end with_skirt;
    constant GHOST2_TXT: sprite_txt_t := with_skirt(GHOST_TXT,
        "..##..#####..#####..#####..###..",
        "..#....###....###....###....##..",
        "........#......#......#.........");
    constant GHOST2_LO: sprite_rom_t := build_sprite(GHOST2_TXT, "#B");
    constant GHOST2_HI: sprite_rom_t := build_sprite(GHOST2_TXT, "WB");

    -- 'R' red, 'G' stem, 'W' highlight
    constant CHERRY_TXT: sprite_txt_t := (
        "................................",
        "................................",
        "........................GGGG....",
        "......................GGG.......",
        ".....................GGG........",
        "....................GGGG........",
        "...................GG.GG........",
        "...................GG.GG........",
        "..................GG..GG........",
        ".................GG...GG........",
        "................GG....GG........",
        "...............GG.....GG........",
        "..............GG......GG........",
        ".............GG.......GG........",
        ".............GG.......GG........",
        "..........R.GG........GG........",
        ".......RRRRRRR........RG........",
        "......RRRRRRRRR....RRRRRRR......",
        ".....RRWRRRRRRRR..RRRRRRRRR.....",
        "....RRWWWRRRRRRRRRRWRRRRRRRR....",
        "....RRRWRRRRRRRRRRWWWRRRRRRRR...",
        "....RRRRRRRRRRRRRRRWRRRRRRRRR...",
        "...RRRRRRRRRRRRRRRRRRRRRRRRRR...",
        "....RRRRRRRRRRRRRRRRRRRRRRRRRR..",
        "....RRRRRRRRRRRRRRRRRRRRRRRRR...",
        "....RRRRRRRRRRRRRRRRRRRRRRRRR...",
        ".....RRRRRRRRRRRRRRRRRRRRRRRR...",
        "......RRRRRRRRR..RRRRRRRRRRR....",
        ".......RRRRRRR....RRRRRRRRR.....",
        "..........R........RRRRRRR......",
        "......................R.........",
        "................................"
    );
    constant CHERRY_LO: sprite_rom_t := build_sprite(CHERRY_TXT, "RW");
    constant CHERRY_HI: sprite_rom_t := build_sprite(CHERRY_TXT, "GW");

    function hud_char(cell:  unsigned(5 downto 0);
                      state: std_logic_vector(2 downto 0);
                      score: std_logic_vector(15 downto 0);
                      inv:   std_logic)
        return natural is
        variable c:   natural;
        variable ret: natural;
    begin
        c   := to_integer(cell);
        ret := CH_BLANK;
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
        if (inv = '1') then
            case c is
                when 12 => ret := CH_I;
                when 13 => ret := CH_N;
                when 14 => ret := CH_V;
                when others => null;
            end case;
        end if;
        if (state = ST_READY) then
            case c is
                when 17 => ret := CH_R;
                when 18 => ret := CH_E;
                when 19 => ret := CH_A;
                when 20 => ret := CH_D;
                when 21 => ret := CH_Y;
                when 22 => ret := CH_BANG;
                when others => null;
            end case;
        elsif (state = ST_GAMEOVER) then
            case c is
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
            case c is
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

    type u5_ghost_t  is array (0 to NUM_GHOSTS-1) of unsigned(4 downto 0);
    type u2_ghost_t  is array (0 to NUM_GHOSTS-1) of unsigned(1 downto 0);

    signal frame_cnt:   unsigned(3 downto 0);

    signal s1_vid:      std_logic;
    signal s1_hs:       std_logic;
    signal s1_vs:       std_logic;
    signal s1_hud:      std_logic;
    signal s1_lx:       unsigned(4 downto 0);
    signal s1_ly:       unsigned(4 downto 0);
    signal s1_wall:     unsigned(8 downto 0);
    signal s1_pel_ok:   std_logic;
    signal s1_pel_idx:  unsigned(8 downto 0);
    signal s1_pac_in:   std_logic;
    signal s1_pac_lx:   unsigned(4 downto 0);
    signal s1_pac_ly:   unsigned(4 downto 0);
    signal s1_gh_in:    unsigned(NUM_GHOSTS-1 downto 0);
    signal s1_gh_lx:    u5_ghost_t;
    signal s1_gh_ly:    u5_ghost_t;
    signal s1_txt:      std_logic;
    signal s1_char:     unsigned(4 downto 0);
    signal s1_grow:     unsigned(2 downto 0);
    signal s1_gcol:     unsigned(2 downto 0);
    signal s1_txt_cls:  unsigned(1 downto 0);
    signal s1_icon:     std_logic;
    signal s1_pow:        std_logic;
    signal s1_cherry_in:  std_logic;


    signal s2_vid:      std_logic;
    signal s2_hs:       std_logic;
    signal s2_vs:       std_logic;
    signal s2_hud:      std_logic;
    signal s2_wall:     unsigned(1 downto 0);
    signal s2_pellet:   std_logic;
    signal s2_pac_in:   std_logic;
    signal s2_pac_r2:   unsigned(10 downto 0);
    signal s2_pac_f:    signed(6 downto 0);
    signal s2_pac_s:    signed(6 downto 0);
    signal s2_phase:    unsigned(1 downto 0);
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
    signal s2_power:    std_logic;
    signal s2_cherry:   unsigned(1 downto 0);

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
    signal s3_power:    std_logic;
    signal s3_cherry:   unsigned(1 downto 0);

    signal out_color:   color_t;
    signal out_hs:      std_logic;
    signal out_vs:      std_logic;

    type art_px_t is array (0 to NUM_ART-1) of std_logic_vector(1 downto 0);
    signal art_addr:   std_logic_vector(16 downto 0);
    signal art_px:     art_px_t;            -- valid with the s1 signals
    signal s2_art_on:  std_logic;
    signal s2_art_sel: unsigned(1 downto 0);
    signal s2_art_px:  std_logic_vector(1 downto 0);
    signal s3_art_on:  std_logic;
    signal s3_art_sel: unsigned(1 downto 0);
    signal s3_art_px:  std_logic_vector(1 downto 0);

    function center_offset(d: unsigned(4 downto 0)) return signed is
    begin
        return signed('0' & d & '1') - 32;
    end center_offset;

    function magnitude(a: signed(6 downto 0)) return signed is
    begin
        if (a < 0) then
            return -a;
        else
            return a;
        end if;
    end magnitude;

    -- offset of pixel p from a sprite's left edge s, round the 640 px
    -- screen, so a sprite in the tunnel shows on both edges
    function wrap_offset(p: unsigned(9 downto 0); s: unsigned(9 downto 0))
        return unsigned is
        variable d: unsigned(10 downto 0);
    begin
        d := ('0' & p) - ('0' & s);
        if (d(10) = '1') then
            d := d + SCREEN_W;
        end if;
        return d;
    end wrap_offset;

begin

    -- picture address: 2x2 screen pixels per picture pixel, rows 32..479
    process(pixel_x_i, pixel_y_i)
        variable x, y, ar, ac: unsigned(16 downto 0);
    begin
        x  := resize(unsigned(pixel_x_i), 17);
        y  := resize(unsigned(pixel_y_i), 17);
        ar := shift_right(y - TILE_SIZE, 1);
        ac := shift_right(x, 1);
        if (y >= TILE_SIZE) and (y < SCREEN_H) and (x < SCREEN_W) then
            art_addr <= std_logic_vector(shift_left(ar, 8) +
                                         shift_left(ar, 6) + ac);
        else
            art_addr <= (others => '0');
        end if;
    end process;

    g_art: for i in 0 to NUM_ART-1 generate
        u_art: art_rom
            generic map(
                IMAGE    => i,
                USE_BRAM => (ART_BRAM(i) = '1')
            )
            port map(
                clock_i => clock_i,
                addr_i  => art_addr,
                data_o  => art_px(i)
            );
    end generate;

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
            s1_pow       <= '0';
            s1_cherry_in <= '0';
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

            s1_wall(0) <= tile_is_wall(unsigned(maze_i), col,   row);
            s1_wall(1) <= tile_is_wall(unsigned(maze_i), col-1, row);
            s1_wall(2) <= tile_is_wall(unsigned(maze_i), col+1, row);
            s1_wall(3) <= tile_is_wall(unsigned(maze_i), col,   row-1);
            s1_wall(4) <= tile_is_wall(unsigned(maze_i), col,   row+1);
            s1_wall(5) <= tile_is_wall(unsigned(maze_i), col-1, row-1);
            s1_wall(6) <= tile_is_wall(unsigned(maze_i), col+1, row-1);
            s1_wall(7) <= tile_is_wall(unsigned(maze_i), col-1, row+1);
            s1_wall(8) <= tile_is_wall(unsigned(maze_i), col+1, row+1);

            if (row < MAP_ROWS) and (col < MAP_COLS) then
                s1_pel_ok  <= '1';
                s1_pel_idx <= to_unsigned(tile_index(col, row), 9);
                s1_pow <= MAZE_POWER(to_integer(unsigned(maze_i)))
                                     (tile_index(col, row));
            else
                s1_pel_ok  <= '0';
                s1_pel_idx <= (others => '0');
                s1_pow <= '0';
            end if;

            dx := wrap_offset(x, unsigned(pac_x_i));
            dy := ('0' & y) - ('0' & unsigned(pac_y_i));
            s1_pac_lx <= dx(4 downto 0);
            s1_pac_ly <= dy(4 downto 0);
            if (dx(10 downto 5) = 0) and (dy(10 downto 5) = 0) then
                s1_pac_in <= '1';
            else
                s1_pac_in <= '0';
            end if;

            for k in 0 to NUM_GHOSTS-1 loop
                dx := wrap_offset(x,
                    unsigned(ghost_x_i(10*k+9 downto 10*k)));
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

            hy   := y - 8;
            cell := x(9 downto 4);
            if (y >= 8) and (y < 24) then
                s1_txt <= '1';
            else
                s1_txt <= '0';
            end if;
            s1_char <= to_unsigned(hud_char(cell, state_i, score_i,
                                             invincible_i), 5);
            s1_grow <= hy(3 downto 1);
            s1_gcol <= x(3 downto 1);
            if (cell <= 10) then
                s1_txt_cls <= "00";
            elsif (state_i = ST_GAMEOVER) then
                s1_txt_cls <= "10";
            else
                s1_txt_cls <= "01";
            end if;

            if (row = 0) and (col >= 17) and (col <= 19) and
               (19 - to_integer(col) < to_integer(unsigned(lives_i))) then
                s1_icon <= '1';
            else
                s1_icon <= '0';
            end if;

            if (cherry_i = '1') and (col = CHERRY_COL) and
               (row = CHERRY_ROW) then
                s1_cherry_in <= '1';
            else
                s1_cherry_in <= '0';
            end if;
        end if;
    end process;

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
            s2_power    <= '0';
            s2_cherry   <= (others => '0');
            s2_art_on   <= '0';
            s2_art_sel  <= (others => '0');
            s2_art_px   <= (others => '0');
        elsif rising_edge(clock_i) then
            s2_vid <= s1_vid;
            s2_hs  <= s1_hs;
            s2_vs  <= s1_vs;
            s2_hud <= s1_hud;
            lx := s1_lx;
            ly := s1_ly;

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

            s2_pellet <= '0';
            s2_power  <= '0';
            if (s1_pel_ok = '1') and
               (pellets_i(to_integer(s1_pel_idx)) = '1') then
                if (s1_pow = '1') then
                    s2_power <= '1';
                elsif (lx >= 13) and (lx <= 18) and
                      (ly >= 13) and (ly <= 18) then
                    s2_pellet <= '1';
                end if;
            end if;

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
                when others =>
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

            for k in 0 to NUM_GHOSTS-1 loop
                if (frame_cnt(2) = '0') then
                    cls := GHOST_HI(to_integer(s1_gh_ly(k)))
                                   (to_integer(s1_gh_lx(k)))
                         & GHOST_LO(to_integer(s1_gh_ly(k)))
                                   (to_integer(s1_gh_lx(k)));
                else
                    cls := GHOST2_HI(to_integer(s1_gh_ly(k)))
                                    (to_integer(s1_gh_lx(k)))
                         & GHOST2_LO(to_integer(s1_gh_ly(k)))
                                    (to_integer(s1_gh_lx(k)));
                end if;
                if (s1_gh_in(k) = '1') then
                    s2_gh_cls(k) <= cls;
                else
                    s2_gh_cls(k) <= "00";
                end if;
            end loop;

            if (s1_cherry_in = '1') then
                s2_cherry <= CHERRY_HI(to_integer(ly))(to_integer(lx))
                           & CHERRY_LO(to_integer(ly))(to_integer(lx));
            else
                s2_cherry <= "00";
            end if;

            s2_txt     <= s1_txt;
            s2_font    <= FONT_ROM(to_integer(s1_char & s1_grow));
            s2_gcol    <= s1_gcol;
            s2_txt_cls <= s1_txt_cls;

            u  := center_offset(lx);
            v  := center_offset(ly);
            r2 := u*u + v*v;
            s2_icon    <= s1_icon;
            s2_icon_r2 <= unsigned(r2(10 downto 0));
            s2_icon_f  <= -u;
            s2_icon_s  <= magnitude(v);

            s2_art_on <= '1';
            if (state_i = ST_TITLE) then
                s2_art_sel <= "00";
                s2_art_px  <= art_px(0);
            elsif (state_i = ST_WIN) then
                s2_art_sel <= "01";
                s2_art_px  <= art_px(1);
            elsif (state_i = ST_GAMEOVER) then
                s2_art_sel <= "10";
                s2_art_px  <= art_px(2);
            else
                s2_art_on  <= '0';
                s2_art_sel <= "00";
                s2_art_px  <= "00";
            end if;
        end if;
    end process;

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
            s3_power   <= '0';
            s3_cherry  <= (others => '0');
            s3_art_on  <= '0';
            s3_art_sel <= (others => '0');
            s3_art_px  <= (others => '0');
        elsif rising_edge(clock_i) then
            s3_vid    <= s2_vid;
            s3_hs     <= s2_hs;
            s3_vs     <= s2_vs;
            s3_hud    <= s2_hud;
            s3_wall   <= s2_wall;
            s3_pellet <= s2_pellet;

            case s2_phase is
                when "00" =>
                    mouth := (s2_pac_f > 0) and (s2_pac_s <= s2_pac_f);
                when "01" | "11" =>
                    mouth := (s2_pac_f > 0) and
                             (s2_pac_s + s2_pac_s <= s2_pac_f);
                when others =>
                    mouth := false;
            end case;
            if (s2_pac_in = '1') and (s2_pac_show = '1') and
               (s2_pac_r2 <= R2_PAC) and (not mouth) then
                s3_pac <= '1';
            else
                s3_pac <= '0';
            end if;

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

            if (s2_txt = '1') and
               (s2_font(7 - to_integer(s2_gcol)) = '1') then
                s3_txt <= '1';
            else
                s3_txt <= '0';
            end if;
            s3_txt_cls <= s2_txt_cls;

            if (s2_icon = '1') and (s2_icon_r2 <= R2_ICON) and
               not ((s2_icon_f > 0) and (s2_icon_s <= s2_icon_f)) then
                s3_icon <= '1';
            else
                s3_icon <= '0';
            end if;

            if (s2_power = '1') and (s2_icon_r2 <= R2_POWER) then
                s3_power <= '1';
            else
                s3_power <= '0';
            end if;
            s3_cherry <= s2_cherry;
            s3_art_on  <= s2_art_on;
            s3_art_sel <= s2_art_sel;
            s3_art_px  <= s2_art_px;
        end if;
    end process;

    process(clock_i, reset_i)
        variable gm: std_logic_vector(1 downto 0);
    begin
        if (reset_i = '1') then
            out_color <= C_BLACK;
            out_hs    <= '1';
            out_vs    <= '1';
        elsif rising_edge(clock_i) then
            out_hs <= s3_hs;
            out_vs <= s3_vs;
            if (s3_vid = '0') then
                out_color <= C_BLACK;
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
            elsif (s3_art_on = '1') then
                out_color <= ART_PALETTE(to_integer(s3_art_sel))
                                        (to_integer(unsigned(s3_art_px)));
            elsif (s3_gh_cls /= "00") then
                gm := GM_NORMAL;
                for k in 0 to NUM_GHOSTS-1 loop
                    if (s3_gh_id = k) then
                        gm := ghost_mode_i(2*k+1 downto 2*k);
                    end if;
                end loop;
                if (gm = GM_FRIGHT) then
                    -- flash blue / white the whole frightened time
                    if (s3_gh_cls /= "01") then
                        out_color <= C_FRIGHT_FACE;
                    elsif (frame_cnt(3) = '0') then
                        out_color <= C_FRIGHT;
                    else
                        out_color <= C_EATEN;
                    end if;
                else
                    case s3_gh_cls is
                        when "01" =>
                            if (gm = GM_EATEN) then
                                out_color <= C_EATEN;
                            else
                                out_color <= GHOST_COLOR(to_integer(s3_gh_id));
                            end if;
                        when "10"   => out_color <= C_EYE;
                        when others => out_color <= C_PUPIL;
                    end case;
                end if;
            elsif (s3_pac = '1') then
                out_color <= C_PAC;
            elsif (s3_cherry /= "00") then
                case s3_cherry is
                    when "01"   => out_color <= C_CHERRY;
                    when "10"   => out_color <= C_STEM;
                    when others => out_color <= C_EYE;
                end case;
            elsif (s3_pellet = '1') or (s3_power = '1') then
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

    red_o   <= std_logic_vector(out_color(11 downto 8));
    green_o <= std_logic_vector(out_color(7 downto 4));
    blue_o  <= std_logic_vector(out_color(3 downto 0));
    hsync_o <= out_hs;
    vsync_o <= out_vs;

end arch;