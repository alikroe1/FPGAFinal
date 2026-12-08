--------------------------------------------------------------------------
-- Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
-- Engineer:       Person A (Video)
-- Create Date:    2026-12-04
-- Design Name:    pacman
-- Module Name:    renderer_sim
-- Project Name:   FPGA Pac-Man (simple version)
-- Target Devices: simulation only
-- Tool versions:  GHDL 4.1 (--std=08), Vivado 2026.1 simulator
-- Description:
--   Test bench for vga_sync + renderer.  Drives fixed game inputs,
--   lets the design draw frames and writes two of them to text image
--   files (PPM "P3" format, one pixel = "r g b", 0..15) with
--   std.textio (Lecture 10):
--     frame 1: state READY,    lives "11" -> frame_ready.ppm
--     frame 2: state GAMEOVER, lives "10" -> frame_gameover.ppm
--     frame 3: state WIN,      lives "00", Pac-Man moved 8 px right
--              and facing up (half-open mouth) -> frame_win.ppm
--     frame 4: PLAYING in maze 1, cherry, INV, ghost 0 frightened,
--              ghost 1 eaten, ghost 2 across the tunnel -> frame_play.ppm,
--              with pixel checks
--     frames 2 and 3 (GAME OVER, WIN) and 5 (TITLE): every pixel below
--     the HUD must equal the art_pkg picture
--   (inputs change on frame_tick, like the real game logic does).
--   The beam position from vga_sync is delayed by LATENCY clocks in
--   the test bench so each output sample is matched to its pixel.
--   Assertions check that hsync_o/vsync_o equal the delayed vga_sync
--   syncs (proves the latency) and that RGB is 0 during blanking.
-- Dependencies:   pacman_pkg, art_pkg, vga_sync, renderer
-- Revision:
-- Revision 0.03 - Full-screen picture checks, frame 5 TITLE
-- Revision 0.02 - Frame 4 and pixel checks for the new features
-- Revision 0.01 - File Created
-- Additional Comments:
--   Files are written to the directory the simulator runs in.
--   Convert to PNG with sim/video/ppm2png.py.
--------------------------------------------------------------------------
library IEEE;
use std.textio.all;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.pacman_pkg.all;
use work.art_pkg.all;

entity renderer_sim is
end renderer_sim;

architecture arch of renderer_sim is

    constant PERIOD:  time    := 39.683 ns;  -- 25.2 MHz
    constant LATENCY: natural := 4;          -- renderer pipeline depth

    signal clock:      std_logic := '0';
    signal reset:      std_logic := '1';
    signal done:       boolean   := false;

    -- vga_sync outputs
    signal hsync_s:    std_logic;
    signal vsync_s:    std_logic;
    signal video_on:   std_logic;
    signal pixel_x:    std_logic_vector(9 downto 0);
    signal pixel_y:    std_logic_vector(9 downto 0);
    signal frame_tick: std_logic;

    -- game inputs
    signal pellets:    std_logic_vector(NUM_TILES-1 downto 0);
    signal pac_x:      std_logic_vector(9 downto 0);
    signal pac_y:      std_logic_vector(9 downto 0);
    signal pac_dir:    std_logic_vector(1 downto 0);
    signal ghost_x:    std_logic_vector(10*NUM_GHOSTS-1 downto 0);
    signal ghost_y:    std_logic_vector(10*NUM_GHOSTS-1 downto 0);
    signal score:      std_logic_vector(15 downto 0);
    signal lives:      std_logic_vector(1 downto 0);
    signal state:      std_logic_vector(2 downto 0);
    signal maze:       std_logic_vector(1 downto 0) := "00";
    signal ghost_mode: std_logic_vector(2*NUM_GHOSTS-1 downto 0)
                       := (others => '0');
    signal cherry:     std_logic := '0';
    signal invincible: std_logic := '0';

    -- renderer outputs
    signal red:        std_logic_vector(3 downto 0);
    signal green:      std_logic_vector(3 downto 0);
    signal blue:       std_logic_vector(3 downto 0);
    signal hsync:      std_logic;
    signal vsync:      std_logic;

    function px(col: natural) return std_logic_vector is
    begin
        return std_logic_vector(to_unsigned(col*TILE_SIZE, 10));
    end px;

begin

    u_sync: vga_sync
        port map(
            clock_i      => clock,
            reset_i      => reset,
            hsync_o      => hsync_s,
            vsync_o      => vsync_s,
            video_on_o   => video_on,
            pixel_x_o    => pixel_x,
            pixel_y_o    => pixel_y,
            frame_tick_o => frame_tick
        );

    u_ren: renderer
        port map(
            clock_i    => clock,
            reset_i    => reset,
            pixel_x_i  => pixel_x,
            pixel_y_i  => pixel_y,
            video_on_i => video_on,
            hsync_i    => hsync_s,
            vsync_i    => vsync_s,
            pellets_i  => pellets,
            pac_x_i    => pac_x,
            pac_y_i    => pac_y,
            pac_dir_i  => pac_dir,
            ghost_x_i  => ghost_x,
            ghost_y_i  => ghost_y,
            score_i    => score,
            lives_i    => lives,
            state_i    => state,
            maze_i       => maze,
            ghost_mode_i => ghost_mode,
            cherry_i     => cherry,
            invincible_i => invincible,
            red_o      => red,
            green_o    => green,
            blue_o     => blue,
            hsync_o    => hsync,
            vsync_o    => vsync
        );

    -- Clock process
    process
    begin
        if (done) then
            wait;
        end if;
        clock <= '1';
        wait for PERIOD/2;
        clock <= '0';
        wait for PERIOD/2;
    end process;

    -- Reset process: released between clock edges
    process
    begin
        reset <= '1';
        wait for 4.25*PERIOD;
        reset <= '0';
        wait;
    end process;

    -- Stimulus: fixed game objects; state changes on frame_tick
    process
        variable p: std_logic_vector(NUM_TILES-1 downto 0);
    begin
        -- pellets: initial map with the three to the right of
        -- Pac-Man already eaten
        p := PELLET_INIT;
        p(12*MAP_COLS+10) := '0';
        p(12*MAP_COLS+11) := '0';
        p(12*MAP_COLS+12) := '0';
        pellets <= p;
        -- Pac-Man at tile (9,12) facing left
        pac_x   <= px(9);
        pac_y   <= px(12);
        pac_dir <= DIR_LEFT;
        -- ghosts 0..2 at their start tiles, ghost 3 half way between
        -- tiles (4,4) and (5,4)
        for k in 0 to NUM_GHOSTS-2 loop
            ghost_x(10*k+9 downto 10*k) <= px(GHOST_START_COL(k));
            ghost_y(10*k+9 downto 10*k) <= px(GHOST_START_ROW(k));
        end loop;
        ghost_x(39 downto 30) <= std_logic_vector(to_unsigned(4*32+16, 10));
        ghost_y(39 downto 30) <= px(4);
        score <= x"1230";
        lives <= "11";
        state <= ST_READY;

        -- frame 0 (after reset) and frame 1 are READY
        wait until rising_edge(clock) and frame_tick = '1';
        wait until rising_edge(clock) and frame_tick = '1';
        -- frame 2 is GAME OVER
        state <= ST_GAMEOVER;
        lives <= "10";
        wait until rising_edge(clock) and frame_tick = '1';
        -- frame 3 is WIN, Pac-Man 8 px further right, facing up
        state   <= ST_WIN;
        lives   <= "00";
        pac_x   <= std_logic_vector(to_unsigned(9*32+8, 10));
        pac_dir <= DIR_UP;

        wait until rising_edge(clock) and frame_tick = '1';
        -- frame 4 is PLAYING in maze 1 with the new features
        state      <= ST_PLAYING;
        maze       <= "01";
        pellets    <= MAZE_PELLETS(1);
        pac_x      <= px(9);
        pac_dir    <= DIR_LEFT;
        cherry     <= '1';
        invincible <= '1';
        ghost_mode <= GM_NORMAL & GM_NORMAL & GM_EATEN & GM_FRIGHT;
        ghost_x(29 downto 20) <= std_logic_vector(to_unsigned(630, 10));
        ghost_y(29 downto 20) <= px(8);   -- tunnel row of maze 1

        wait until rising_edge(clock) and frame_tick = '1';
        state <= ST_TITLE;               -- frame 5
        wait;
    end process;

    -- Capture and check, on the falling edge (outputs are stable)
    process
        type nat_hist_t is array (0 to LATENCY) of natural;
        type sl_hist_t  is array (0 to LATENCY) of std_logic;
        variable hx, hy:      nat_hist_t := (others => 0);
        variable hvid:        sl_hist_t  := (others => '0');
        variable hhs, hvs:    sl_hist_t  := (others => '1');
        variable dx, dy:      natural;
        variable frame_no:    integer := -1;
        variable writing:     boolean := false;
        variable errors:      natural := 0;
        variable pixels:      natural := 0;
        variable rgb:         std_logic_vector(11 downto 0);
        variable inv_px:      natural := 0;
        variable art_bad:     natural := 0;
        variable img:         integer;
        file     ofile:       text;
        variable oline:       line;

        procedure expect(x, y: natural; c1, c2: std_logic_vector(11 downto 0);
                         msg: string) is
        begin
            if (dx = x) and (dy = y) and (rgb /= c1) and (rgb /= c2) then
                errors := errors+1;
                report msg & ": pixel (" & integer'image(x) & "," &
                    integer'image(y) & ") = " & to_hstring(rgb)
                    severity error;
            end if;
        end procedure;
    begin
        wait until reset = '0';
        loop
            wait until clock = '0';

            -- history of the beam position: index 0 = now
            for i in LATENCY downto 1 loop
                hx(i)   := hx(i-1);
                hy(i)   := hy(i-1);
                hvid(i) := hvid(i-1);
                hhs(i)  := hhs(i-1);
                hvs(i)  := hvs(i-1);
            end loop;
            hx(0)   := to_integer(unsigned(pixel_x));
            hy(0)   := to_integer(unsigned(pixel_y));
            hvid(0) := video_on;
            hhs(0)  := hsync_s;
            hvs(0)  := vsync_s;
            -- renderer output now belongs to pixel (dx,dy)
            dx := hx(LATENCY);
            dy := hy(LATENCY);

            if (hsync /= hhs(LATENCY)) or (vsync /= hvs(LATENCY)) then
                errors := errors+1;
                report "sync not aligned at (" & integer'image(dx)
                    & "," & integer'image(dy) & ")" severity error;
            end if;
            if (hvid(LATENCY) = '0') and
               (red & green & blue /= x"000") then
                errors := errors+1;
                report "RGB not black in blanking at ("
                    & integer'image(dx) & "," & integer'image(dy) & ")"
                    severity error;
            end if;
            rgb := red & green & blue;
            if (frame_no = 4) and (hvid(LATENCY) = '1') then
                expect(5,   272, x"0FF", x"0FF", "ghost 2 left half (tunnel)");
                expect(634, 272, x"0FF", x"0FF", "ghost 2 right half (tunnel)");
                expect(335, 244, x"FFF", x"FFF", "eaten ghost 1 not white");
                expect(303, 244, x"22F", x"FFF", "frightened ghost 0 colour");
                expect(330, 408, x"F00", x"F00", "cherry");
                expect(48,  80,  x"FCA", x"FCA", "power pellet");
                expect(43,  80,  x"FCA", x"FCA",
                       "power pellet dot (tile 1,2, off-centre)");
                expect(75,  80,  x"000", x"000",
                       "normal pellet tile (2,2) not a power dot");
                if (dy >= 8) and (dy < 24) and (dx >= 192) and (dx < 240) and
                   (rgb /= x"000") then
                    inv_px := inv_px + 1;
                end if;
            end if;

            if (frame_no = 2) then
                img := 2;
            elsif (frame_no = 3) then
                img := 1;
            elsif (frame_no = 5) then
                img := 0;
            else
                img := -1;
            end if;
            if (img >= 0) and (hvid(LATENCY) = '1') and (dy >= TILE_SIZE) then
                if (unsigned(rgb) /= ART_PALETTE(img)(to_integer(unsigned(
                        ART_ROWS(img)((dy-TILE_SIZE)/2)
                                (2*(dx/2)+1 downto 2*(dx/2)))))) then
                    if (art_bad = 0) then
                        report "picture " & integer'image(img) &
                            " wrong at (" & integer'image(dx) & "," &
                            integer'image(dy) & ")" severity error;
                    end if;
                    art_bad := art_bad + 1;
                end if;
            end if;

            -- start of a frame: open the file for frames 1 and 2
            if (hvid(LATENCY) = '1') and (dx = 0) and (dy = 0) then
                frame_no := frame_no+1;
                if (frame_no = 1) then
                    file_open(ofile, "frame_ready.ppm", write_mode);
                    writing := true;
                elsif (frame_no = 2) then
                    file_open(ofile, "frame_gameover.ppm", write_mode);
                    writing := true;
                elsif (frame_no = 3) then
                    file_open(ofile, "frame_win.ppm", write_mode);
                    writing := true;
                elsif (frame_no = 4) then
                    file_open(ofile, "frame_play.ppm", write_mode);
                    writing := true;
                elsif (frame_no = 5) then
                    file_open(ofile, "frame_title.ppm", write_mode);
                    writing := true;
                end if;
                if (writing) then
                    write(oline, string'("P3"));
                    writeline(ofile, oline);
                    write(oline, string'("640 480"));
                    writeline(ofile, oline);
                    write(oline, string'("15"));
                    writeline(ofile, oline);
                end if;
            end if;

            -- one text line per pixel row
            if (writing) and (hvid(LATENCY) = '1') then
                write(oline, to_integer(unsigned(red)));
                write(oline, ' ');
                write(oline, to_integer(unsigned(green)));
                write(oline, ' ');
                write(oline, to_integer(unsigned(blue)));
                write(oline, ' ');
                pixels := pixels+1;
                if (dx = SCREEN_W-1) then
                    writeline(ofile, oline);
                    if (dy = SCREEN_H-1) then
                        file_close(ofile);
                        writing := false;
                        report "renderer_sim: wrote frame "
                            & integer'image(frame_no) severity note;
                    end if;
                end if;
            end if;
            exit when (frame_no = 5) and (not writing);
        end loop;

        if (inv_px = 0) then
            errors := errors+1;
            report "INV not drawn in the HUD" severity error;
        end if;

        if (art_bad /= 0) then
            errors := errors+1;
            report integer'image(art_bad) & " picture pixels wrong"
                severity error;
        end if;

        assert pixels = 5*SCREEN_W*SCREEN_H
            report "wrong number of pixels written: "
                & integer'image(pixels) severity error;
        if (errors = 0) and (pixels = 5*SCREEN_W*SCREEN_H) then
            report "renderer_sim: PASS" severity note;
        else
            report "renderer_sim: FAIL, " & integer'image(errors)
                & " errors" severity failure;
        end if;
        done <= true;
        wait;
    end process;

end arch;
