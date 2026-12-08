library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.pacman_pkg.all;

entity pacman_top is
    generic(
        DEBOUNCE_PRESCALE: natural := 25200
    );
    port(
        clock_i:   in  std_logic;  
        reset_i:   in  std_logic; 
        dir_btn_i: in  std_logic_vector(3 downto 0); 
                                                     
        start_i:   in  std_logic; 
        red_o:     out std_logic_vector(3 downto 0);
        green_o:   out std_logic_vector(3 downto 0);
        blue_o:    out std_logic_vector(3 downto 0);
        hsync_o:   out std_logic;
        vsync_o:   out std_logic;
        led_o:     out std_logic_vector(1 downto 0)
    );
end pacman_top;

architecture arch of pacman_top is

    --ghosts : 0 red, 1 pink, 2 cyan, 3 orange
    constant GHOST_PERSONALITY: nat_array_t := (0, 1, 2, 3);

    signal dir_pressed: std_logic_vector(3 downto 0); 
    signal start_raw:   std_logic_vector(0 downto 0);
    signal start_pulse: std_logic_vector(0 downto 0);

    signal vga_hsync:   std_logic;
    signal vga_vsync:   std_logic;
    signal video_on:    std_logic;
    signal pixel_x:     std_logic_vector(9 downto 0);
    signal pixel_y:     std_logic_vector(9 downto 0);
    signal frame_tick:  std_logic;

    signal pac_x:       std_logic_vector(9 downto 0);
    signal pac_y:       std_logic_vector(9 downto 0);
    signal pac_dir:     std_logic_vector(1 downto 0);
    signal ghost_x:     std_logic_vector(10*NUM_GHOSTS-1 downto 0);
    signal ghost_y:     std_logic_vector(10*NUM_GHOSTS-1 downto 0);

    signal pellets:     std_logic_vector(NUM_TILES-1 downto 0);
    signal score:       std_logic_vector(15 downto 0);
    signal lives:       std_logic_vector(1 downto 0);
    signal state:       std_logic_vector(2 downto 0);
    signal enable:      std_logic;
    signal respawn:     std_logic;
    signal scatter:     std_logic;
    signal maze:        std_logic_vector(1 downto 0);
    signal ghost_mode:  std_logic_vector(2*NUM_GHOSTS-1 downto 0);
    signal power:       std_logic;
    signal fright:      std_logic;
    signal eaten:       std_logic_vector(NUM_GHOSTS-1 downto 0);
    signal cherry:      std_logic;
    signal invincible:  std_logic;
    signal rand:        std_logic_vector(15 downto 0);

begin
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
            rising_o  => open          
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
            pressed_o => open,     
            rising_o  => start_pulse
        );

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
            maze_i    => maze,
            up_i      => dir_pressed(3),
            down_i    => dir_pressed(2),
            left_i    => dir_pressed(1),
            right_i   => dir_pressed(0),
            pac_x_o   => pac_x,
            pac_y_o   => pac_y,
            pac_dir_o => pac_dir
        );


    -- random numbers for frightened ghosts (lfsr16, Lecture 9)
    u_rand: lfsr16
        port map(
            clock_i  => clock_i,
            reset_i  => reset_i,
            enable_i => '1',
            value_o  => rand
        );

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
                maze_i    => maze,
                pac_x_i   => pac_x,
                pac_y_i   => pac_y,
                pac_dir_i => pac_dir,
                scatter_i => scatter,
                power_i   => power,
                fright_i  => fright,
                eaten_i   => eaten(k),
                rand_i    => rand,
                blinky_x_i => ghost_x(9 downto 0),
                blinky_y_i => ghost_y(9 downto 0),
                ghost_x_o => ghost_x(10*k+9 downto 10*k),
                ghost_y_o => ghost_y(10*k+9 downto 10*k),
                mode_o    => ghost_mode(2*k+1 downto 2*k)
            );
    end generate;

    u_game: game_state
        port map(
            clock_i      => clock_i,
            reset_i      => reset_i,
            tick_i       => frame_tick,
            start_i      => start_pulse(0),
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
            maze_i       => maze,
            ghost_mode_i => ghost_mode,
            cherry_i     => cherry,
            invincible_i => invincible,
            red_o      => red_o,
            green_o    => green_o,
            blue_o     => blue_o,
            hsync_o    => hsync_o,
            vsync_o    => vsync_o
        );


    led_o(0) <= '1' when (state = ST_PLAYING) else '0';
    led_o(1) <= '1' when (state = ST_GAMEOVER) or (state = ST_WIN)
                else '0';

end arch;
