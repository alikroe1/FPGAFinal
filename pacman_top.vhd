--------------------------------------------------------------------------
-- Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
-- Engineer:       Person D (game logic and integration)
-- Create Date:    2026-12-04
-- Design Name:    pacman
-- Module Name:    pacman_top
-- Project Name:   FPGA Pac-Man (simple version)
-- Target Devices: Digilent Cmod A7-35T (xc7a35tcpg236-1)
-- Tool versions:  Vivado 2026.1 (also checked with GHDL, --std=08)
-- Description:
--   Structural top of the whole game.  Everything runs on the 25.2 MHz
--   pixel clock.  This is the level that is simulated (pacman_sim);
--   pacman_imp adds the MMCM, the reset synchronizer and the pins.
--
--   Instances:
--     u_dirbtn   btn_debounce (4 direction buttons, active low)
--     u_startbtn btn_debounce (start button, active high)
--     u_vga      vga_sync     (beam position, syncs, frame_tick)
--     u_pac      pacman_ctrl  (Pac-Man movement)
--     g_ghost(k) ghost        (4 ghosts, for-generate)
--     u_game     game_state   (pellets, score, lives, FSM)
--     u_render   renderer     (colour of each pixel)
--
--   dir_btn_i bit order: 3 = up, 2 = down, 1 = left, 0 = right.
--   led_o(0) = '1' while PLAYING.
--   led_o(1) = '1' in GAMEOVER or WIN.
-- Dependencies:   pacman_pkg, btn_debounce, vga_sync, renderer,
--                 pacman_ctrl, ghost, game_state
-- Revision:
-- Revision 0.02 - ghosts use PERSONALITY (team ghost spec)
-- Revision 0.01 - File Created
-- Additional Comments:
--   frame_tick (one clock at the start of vertical blanking) is the
--   tick for pacman_ctrl, the ghosts and game_state.  The movement
--   modules move on the tick; game_state checks one clock later.
--------------------------------------------------------------------------
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.pacman_pkg.all;

entity pacman_top is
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
end pacman_top;

architecture arch of pacman_top is

    -- Ghost personalities: 0 Blinky (red), 1 Pinky (pink),
    -- 2 Inky (cyan), 3 Clyde (orange).  See ghost.vhd.
    constant GHOST_PERSONALITY: nat_array_t := (0, 1, 2, 3);

    -- Buttons
    signal dir_pressed: std_logic_vector(3 downto 0); -- '1' = pressed
    signal start_raw:   std_logic_vector(0 downto 0);
    signal start_pulse: std_logic_vector(0 downto 0);

    -- Beam
    signal vga_hsync:   std_logic;
    signal vga_vsync:   std_logic;
    signal video_on:    std_logic;
    signal pixel_x:     std_logic_vector(9 downto 0);
    signal pixel_y:     std_logic_vector(9 downto 0);
    signal frame_tick:  std_logic;

    -- Objects
    signal pac_x:       std_logic_vector(9 downto 0);
    signal pac_y:       std_logic_vector(9 downto 0);
    signal pac_dir:     std_logic_vector(1 downto 0);
    signal ghost_x:     std_logic_vector(10*NUM_GHOSTS-1 downto 0);
    signal ghost_y:     std_logic_vector(10*NUM_GHOSTS-1 downto 0);

    -- Game state
    signal pellets:     std_logic_vector(NUM_TILES-1 downto 0);
    signal score:       std_logic_vector(15 downto 0);
    signal lives:       std_logic_vector(1 downto 0);
    signal state:       std_logic_vector(2 downto 0);
    signal enable:      std_logic;
    signal respawn:     std_logic;
    signal scatter:     std_logic;  -- ghost mode from game_state

begin

    ----------------------------------------------------------------------
    -- Buttons
    ----------------------------------------------------------------------
    u_dirbtn: btn_debounce
        generic map(
            NBTN     => 4,
            ACTIVE   => '0',
            PRESCALE => DEBOUNCE_PRESCALE
        )
        port map(
            clock_i   => clock_i,
            reset_i   => reset_i,
            buttons_i => dir_btn_i,
            pressed_o => dir_pressed,
            rising_o  => open           -- not used
        );

    start_raw(0) <= start_i;

    u_startbtn: btn_debounce
        generic map(
            NBTN     => 1,
            ACTIVE   => '1',
            PRESCALE => DEBOUNCE_PRESCALE
        )
        port map(
            clock_i   => clock_i,
            reset_i   => reset_i,
            buttons_i => start_raw,
            pressed_o => open,          -- not used
            rising_o  => start_pulse
        );

    ----------------------------------------------------------------------
    -- VGA timing
    ----------------------------------------------------------------------
    u_vga: vga_sync
        port map(
            clock_i      => clock_i,
            reset_i      => reset_i,
            hsync_o      => vga_hsync,
            vsync_o      => vga_vsync,
            video_on_o   => video_on,
            pixel_x_o    => pixel_x,
            pixel_y_o    => pixel_y,
            frame_tick_o => frame_tick
        );

    ----------------------------------------------------------------------
    -- Pac-Man
    ----------------------------------------------------------------------
    u_pac: pacman_ctrl
        generic map(
            STEP => 2
        )
        port map(
            clock_i   => clock_i,
            reset_i   => reset_i,
            tick_i    => frame_tick,
            enable_i  => enable,
            respawn_i => respawn,
            up_i      => dir_pressed(3),
            down_i    => dir_pressed(2),
            left_i    => dir_pressed(1),
            right_i   => dir_pressed(0),
            pac_x_o   => pac_x,
            pac_y_o   => pac_y,
            pac_dir_o => pac_dir
        );

    ----------------------------------------------------------------------
    -- Ghosts (L3 generate + generics).  Ghost k uses bits 10k+9..10k.
    ----------------------------------------------------------------------
    g_ghost: for k in 0 to NUM_GHOSTS-1 generate
        u_ghost: ghost
            generic map(
                START_COL => GHOST_START_COL(k),
                START_ROW => GHOST_START_ROW(k),
                PERSONALITY => GHOST_PERSONALITY(k)
            )
            port map(
                clock_i   => clock_i,
                reset_i   => reset_i,
                tick_i    => frame_tick,
                enable_i  => enable,
                respawn_i => respawn,
                pac_x_i   => pac_x,
                pac_y_i   => pac_y,
                pac_dir_i => pac_dir,
                scatter_i => scatter,
                blinky_x_i => ghost_x(9 downto 0),
                blinky_y_i => ghost_y(9 downto 0),
                ghost_x_o => ghost_x(10*k+9 downto 10*k),
                ghost_y_o => ghost_y(10*k+9 downto 10*k)
            );
    end generate;

    ----------------------------------------------------------------------
    -- Game rules
    ----------------------------------------------------------------------
    u_game: game_state
        port map(
            clock_i   => clock_i,
            reset_i   => reset_i,
            tick_i    => frame_tick,
            start_i   => start_pulse(0),
            pac_x_i   => pac_x,
            pac_y_i   => pac_y,
            ghost_x_i => ghost_x,
            ghost_y_i => ghost_y,
            pellets_o => pellets,
            score_o   => score,
            lives_o   => lives,
            state_o   => state,
            enable_o  => enable,
            respawn_o => respawn,
            scatter_o => scatter
        );

    ----------------------------------------------------------------------
    -- Video output
    ----------------------------------------------------------------------
    u_render: renderer
        port map(
            clock_i    => clock_i,
            reset_i    => reset_i,
            pixel_x_i  => pixel_x,
            pixel_y_i  => pixel_y,
            video_on_i => video_on,
            hsync_i    => vga_hsync,
            vsync_i    => vga_vsync,
            pellets_i  => pellets,
            pac_x_i    => pac_x,
            pac_y_i    => pac_y,
            pac_dir_i  => pac_dir,
            ghost_x_i  => ghost_x,
            ghost_y_i  => ghost_y,
            score_i    => score,
            lives_i    => lives,
            state_i    => state,
            red_o      => red_o,
            green_o    => green_o,
            blue_o     => blue_o,
            hsync_o    => hsync_o,
            vsync_o    => vsync_o
        );

    ----------------------------------------------------------------------
    -- Status LEDs
    ----------------------------------------------------------------------
    led_o(0) <= '1' when (state = ST_PLAYING) else '0';
    led_o(1) <= '1' when (state = ST_GAMEOVER) or (state = ST_WIN)
                else '0';

end arch;
