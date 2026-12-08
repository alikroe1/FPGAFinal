library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.pacman_pkg.all;

entity game_state is
    port(
        clock_i:      in  std_logic;
        reset_i:      in  std_logic;
        tick_i:       in  std_logic;
        start_i:      in  std_logic;
        pac_x_i:      in  std_logic_vector(9 downto 0);
        pac_y_i:      in  std_logic_vector(9 downto 0);
        ghost_x_i:    in  std_logic_vector(10*NUM_GHOSTS-1 downto 0);
        ghost_y_i:    in  std_logic_vector(10*NUM_GHOSTS-1 downto 0);
        ghost_mode_i: in  std_logic_vector(2*NUM_GHOSTS-1 downto 0);
        pellets_o:    out std_logic_vector(NUM_TILES-1 downto 0);
        score_o:      out std_logic_vector(15 downto 0);
        lives_o:      out std_logic_vector(1 downto 0);
        state_o:      out std_logic_vector(2 downto 0);
        enable_o:     out std_logic;
        respawn_o:    out std_logic;
        scatter_o:    out std_logic;
        maze_o:       out std_logic_vector(1 downto 0);
        power_o:      out std_logic;
        fright_o:     out std_logic;
        eaten_o:      out std_logic_vector(NUM_GHOSTS-1 downto 0);
        cherry_o:     out std_logic;
        invincible_o: out std_logic
    );
end game_state;

architecture arch of game_state is
    constant DYING_TICKS: natural := 90;
    constant READY_TICKS: natural := 120;
    constant HIT_DIST:    natural := 20;

    type mode_len_t is array (0 to 6) of natural;
    constant MODE_LEN: mode_len_t := (420, 1200, 420, 1200, 300, 1200, 300);
    signal mode_phase: unsigned(2 downto 0)  := (others => '0');
    signal mode_count: unsigned(10 downto 0) := (others => '0');
    signal scatter_r:  std_logic := '1';

    type state_t is (READY, PLAYING, DYING, WIN, GAMEOVER);
    signal state: state_t := READY;
    signal tick_d1:      std_logic := '0';
    signal maze:         unsigned(1 downto 0) := "00";
    signal pellets:      unsigned(NUM_TILES-1 downto 0)
                         := unsigned(PELLET_INIT);
    signal pellets_left: unsigned(8 downto 0)
                         := to_unsigned(PELLET_TOTAL, 9);
    signal lives:        unsigned(1 downto 0) := "11";
    signal count:        unsigned(6 downto 0) := (others => '0');
    signal auto_start:   std_logic := '0';
    signal enable_r:     std_logic := '0';
    signal respawn_r:    std_logic := '1';
    signal state_code:   std_logic_vector(2 downto 0) := ST_TITLE;
    signal invincible:   std_logic := '0';
    signal fright_cnt:   unsigned(8 downto 0) := (others => '0');
    signal cherry_r:     std_logic := '0';
    signal cherry_cnt:   unsigned(9 downto 0) := (others => '0');

    type bcd_t is array (0 to 3) of unsigned(3 downto 0);
    signal digit:      bcd_t := (others => (others => '0'));
    signal digit_next: bcd_t;
    signal add:        bcd_t;   -- points this clock, one BCD digit each

    signal pac_cx:     unsigned(10 downto 0);
    signal pac_cy:     unsigned(10 downto 0);
    signal tile_col:   unsigned(5 downto 0);
    signal tile_row:   unsigned(5 downto 0);
    signal tile_idx:   natural range 0 to NUM_TILES-1;
    signal pel_here:   std_logic;
    signal pow_here:   std_logic;
    signal eat:        std_logic;
    signal eaten_cnt:  unsigned(8 downto 0);  -- pellets eaten in this maze
    signal eat_cherry: std_logic;

    signal near:       std_logic_vector(NUM_GHOSTS-1 downto 0);
    signal hit_k:      std_logic_vector(NUM_GHOSTS-1 downto 0);
    signal eat_ghost:  std_logic_vector(NUM_GHOSTS-1 downto 0);
    signal hit:        std_logic;
    signal n_ghosts:   unsigned(3 downto 0);

begin
    pac_cx   <= ('0' & unsigned(pac_x_i)) + 16;
    pac_cy   <= ('0' & unsigned(pac_y_i)) + 16;
    tile_col <= pac_cx(10 downto 5);
    tile_row <= pac_cy(10 downto 5);

    process(tile_col, tile_row, pellets, maze)
    begin
        tile_idx <= 0;
        pel_here <= '0';
        pow_here <= '0';
        if (tile_col < MAP_COLS) and (tile_row < MAP_ROWS) then
            tile_idx <= tile_index(tile_col, tile_row);
            pel_here <= pellets(tile_index(tile_col, tile_row));
            pow_here <= MAZE_POWER(to_integer(maze))
                                  (tile_index(tile_col, tile_row));
        end if;
    end process;

    eat <= '1' when (tick_d1 = '1') and (state = PLAYING) and
                    (pel_here = '1') else '0';

    eaten_cnt <= to_unsigned(MAZE_PELLET_TOTAL(to_integer(maze)), 9)
                 - pellets_left;

    eat_cherry <= '1' when (tick_d1 = '1') and (state = PLAYING) and
                           (cherry_r = '1') and
                           (tile_col = CHERRY_COL) and
                           (tile_row = CHERRY_ROW) else '0';

    collide: for k in 0 to NUM_GHOSTS-1 generate
        signal px, py, gx, gy: unsigned(9 downto 0);
        signal dx, dy, dxw:    unsigned(9 downto 0);
        signal mode:           std_logic_vector(1 downto 0);
    begin
        px <= unsigned(pac_x_i);
        py <= unsigned(pac_y_i);
        gx <= unsigned(ghost_x_i(10*k+9 downto 10*k));
        gy <= unsigned(ghost_y_i(10*k+9 downto 10*k));
        dx <= px - gx when (px >= gx) else gx - px;
        dy <= py - gy when (py >= gy) else gy - py;
        -- across the tunnel the short way round is 640 - dx
        dxw <= to_unsigned(SCREEN_W, 10) - dx when (dx > SCREEN_W/2)
               else dx;
        near(k) <= '1' when (dxw < HIT_DIST) and (dy < HIT_DIST) else '0';
        mode <= ghost_mode_i(2*k+1 downto 2*k);
        hit_k(k) <= near(k) when (mode = GM_NORMAL) else '0';
        eat_ghost(k) <= '1' when (tick_d1 = '1') and (state = PLAYING) and
                                 (near(k) = '1') and (mode = GM_FRIGHT)
                        else '0';
    end generate;

    hit <= '1' when (hit_k /= (hit_k'range => '0')) and
                    (invincible = '0') else '0';

    process(eat_ghost)
        variable n: unsigned(3 downto 0);
    begin
        n := (others => '0');
        for k in 0 to NUM_GHOSTS-1 loop
            if (eat_ghost(k) = '1') then
                n := n + 1;
            end if;
        end loop;
        n_ghosts <= n;
    end process;

    -- pellet 10, power pellet 50, cherry 100, each ghost 200
    process(eat, pow_here, eat_cherry, n_ghosts)
    begin
        add <= (others => (others => '0'));
        if (eat = '1') then
            if (pow_here = '1') then
                add(1) <= to_unsigned(5, 4);
            else
                add(1) <= to_unsigned(1, 4);
            end if;
        end if;
        add(2) <= shift_left(n_ghosts, 1) + ("000" & eat_cherry);
    end process;

    process(digit, add)
        variable carry: unsigned(0 downto 0);
        variable s:     unsigned(4 downto 0);
    begin
        carry := "0";
        for i in 0 to 3 loop
            s := ('0' & digit(i)) + ('0' & add(i)) + carry;
            if (s > 9) then
                digit_next(i) <= resize(s - 10, 4);
                carry := "1";
            else
                digit_next(i) <= s(3 downto 0);
                carry := "0";
            end if;
        end loop;
    end process;

    process(clock_i, reset_i)
    begin
        if (reset_i = '1') then
            tick_d1      <= '0';
            state        <= READY;
            maze         <= "00";
            pellets      <= unsigned(MAZE_PELLETS(0));
            pellets_left <= to_unsigned(MAZE_PELLET_TOTAL(0), 9);
            lives        <= "11";
            count        <= (others => '0');
            auto_start   <= '0';
            digit        <= (others => (others => '0'));
            enable_r     <= '0';
            respawn_r    <= '1';
            state_code   <= ST_TITLE;
            invincible   <= '0';
        elsif rising_edge(clock_i) then
            tick_d1 <= tick_i;
            digit   <= digit_next;

            case state is
                when READY =>
                    if (start_i = '1') then
                        state      <= PLAYING;
                        enable_r   <= '1';
                        respawn_r  <= '0';
                        state_code <= ST_PLAYING;
                    elsif (tick_d1 = '1') and (auto_start = '1') then
                        if (count = 0) then
                            state      <= PLAYING;
                            enable_r   <= '1';
                            respawn_r  <= '0';
                            state_code <= ST_PLAYING;
                        else
                            count <= count - 1;
                        end if;
                    end if;

                when PLAYING =>
                    if (start_i = '1') then
                        invincible <= not invincible;
                    end if;
                    if (tick_d1 = '1') then
                        if (eat = '1') then
                            pellets(tile_idx) <= '0';
                            pellets_left      <= pellets_left - 1;
                        end if;
                        if (eat = '1') and (pellets_left = 1) then
                            state      <= WIN;
                            enable_r   <= '0';
                            respawn_r  <= '0';
                            state_code <= ST_WIN;
                        elsif (hit = '1') then
                            state      <= DYING;
                            lives      <= lives - 1;
                            count      <= to_unsigned(DYING_TICKS-1, 7);
                            enable_r   <= '0';
                            respawn_r  <= '0';
                            state_code <= ST_DYING;
                        end if;
                    end if;

                when DYING =>
                    if (tick_d1 = '1') then
                        if (count = 0) then
                            if (lives = 0) then
                                state      <= GAMEOVER;
                                enable_r   <= '0';
                                respawn_r  <= '0';
                                state_code <= ST_GAMEOVER;
                            else
                                state      <= READY;
                                auto_start <= '1';
                                count      <= to_unsigned(READY_TICKS-1, 7);
                                enable_r   <= '0';
                                respawn_r  <= '1';
                                state_code <= ST_READY;
                            end if;
                        else
                            count <= count - 1;
                        end if;
                    end if;

                when WIN =>
                    -- next maze; score and lives are kept
                    if (start_i = '1') then
                        state        <= READY;
                        maze         <= maze + 1;
                        pellets      <= unsigned(MAZE_PELLETS(
                                            to_integer(maze + 1)));
                        pellets_left <= to_unsigned(MAZE_PELLET_TOTAL(
                                            to_integer(maze + 1)), 9);
                        auto_start   <= '1';
                        count        <= to_unsigned(READY_TICKS-1, 7);
                        enable_r     <= '0';
                        respawn_r    <= '1';
                        state_code   <= ST_READY;
                    end if;

                when GAMEOVER =>
                    if (start_i = '1') then
                        state        <= READY;
                        maze         <= "00";
                        pellets      <= unsigned(MAZE_PELLETS(0));
                        pellets_left <= to_unsigned(MAZE_PELLET_TOTAL(0), 9);
                        lives        <= "11";
                        auto_start   <= '0';
                        count        <= (others => '0');
                        digit        <= (others => (others => '0'));
                        enable_r     <= '0';
                        respawn_r    <= '1';
                        state_code   <= ST_TITLE;
                    end if;

                when others =>
                    null;
            end case;
        end if;
    end process;

    -- frightened time and cherry, both only while PLAYING
    process(clock_i, reset_i)
    begin
        if (reset_i = '1') then
            fright_cnt <= (others => '0');
            cherry_r   <= '0';
            cherry_cnt <= (others => '0');
        elsif rising_edge(clock_i) then
            if (state /= PLAYING) then
                fright_cnt <= (others => '0');
                cherry_r   <= '0';
                cherry_cnt <= (others => '0');
            elsif (tick_d1 = '1') then
                if (eat = '1') and (pow_here = '1') then
                    fright_cnt <= to_unsigned(FRIGHT_TICKS, 9);
                elsif (fright_cnt /= 0) then
                    fright_cnt <= fright_cnt - 1;
                end if;
                if (eat_cherry = '1') then
                    cherry_r   <= '0';
                    cherry_cnt <= (others => '0');
                elsif (eat = '1') and ((eaten_cnt = CHERRY_AT_1-1) or
                                       (eaten_cnt = CHERRY_AT_2-1)) then
                    cherry_r   <= '1';
                    cherry_cnt <= to_unsigned(CHERRY_TICKS-1, 10);
                elsif (cherry_r = '1') then
                    if (cherry_cnt = 0) then
                        cherry_r <= '0';
                    else
                        cherry_cnt <= cherry_cnt - 1;
                    end if;
                end if;
            end if;
        end if;
    end process;

    -- scatter / chase timer, paused while frightened
    process(clock_i, reset_i)
    begin
        if (reset_i = '1') then
            mode_phase <= (others => '0');
            mode_count <= (others => '0');
            scatter_r  <= '1';
        elsif rising_edge(clock_i) then
            if (respawn_r = '1') then
                mode_phase <= (others => '0');
                mode_count <= (others => '0');
                scatter_r  <= '1';
            elsif (tick_d1 = '1') and (state = PLAYING) and
                  (fright_cnt = 0) and (mode_phase /= 7) then
                if (mode_count = MODE_LEN(to_integer(mode_phase)) - 1) then
                    mode_count <= (others => '0');
                    mode_phase <= mode_phase + 1;
                    scatter_r  <= mode_phase(0);
                else
                    mode_count <= mode_count + 1;
                end if;
            end if;
        end if;
    end process;

    pellets_o    <= std_logic_vector(pellets);
    score_o      <= std_logic_vector(digit(3)) & std_logic_vector(digit(2)) &
                    std_logic_vector(digit(1)) & std_logic_vector(digit(0));
    lives_o      <= std_logic_vector(lives);
    state_o      <= state_code;
    enable_o     <= enable_r;
    respawn_o    <= respawn_r;
    scatter_o    <= scatter_r;
    maze_o       <= std_logic_vector(maze);
    power_o      <= eat and pow_here;
    fright_o     <= '0' when (fright_cnt = 0) else '1';
    eaten_o      <= eat_ghost;
    cherry_o     <= cherry_r;
    invincible_o <= invincible;

end arch;
