library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.pacman_pkg.all;

entity game_state is
    port(
        clock_i:   in  std_logic;
        reset_i:   in  std_logic;
        tick_i:    in  std_logic;
        start_i:   in  std_logic;  
        pac_x_i:   in  std_logic_vector(9 downto 0);
        pac_y_i:   in  std_logic_vector(9 downto 0);
        ghost_x_i: in  std_logic_vector(10*NUM_GHOSTS-1 downto 0);
        ghost_y_i: in  std_logic_vector(10*NUM_GHOSTS-1 downto 0);
        pellets_o: out std_logic_vector(NUM_TILES-1 downto 0);
        score_o:   out std_logic_vector(15 downto 0);
        lives_o:   out std_logic_vector(1 downto 0);
        state_o:   out std_logic_vector(2 downto 0);
        enable_o:  out std_logic; 
        respawn_o: out std_logic; 
        scatter_o: out std_logic  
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
    signal pellets:      unsigned(NUM_TILES-1 downto 0)
                         := unsigned(PELLET_INIT);
    signal pellets_left: unsigned(8 downto 0)
                         := to_unsigned(PELLET_TOTAL, 9);
    signal lives:        unsigned(1 downto 0) := "11";
    signal count:        unsigned(6 downto 0) := (others => '0');
    signal auto_start:   std_logic := '0'; 
    signal enable_r:     std_logic := '0';
    signal respawn_r:    std_logic := '1';
    signal state_code:   std_logic_vector(2 downto 0) := ST_READY;

    type bcd_t is array (0 to 3) of unsigned(3 downto 0);
    signal digit:      bcd_t := (others => (others => '0'));
    signal digit_next: bcd_t;
    signal carry_in:   std_logic_vector(3 downto 0);
    signal carry_out:  std_logic_vector(3 downto 0);

    signal pac_cx:    unsigned(10 downto 0);  
    signal pac_cy:    unsigned(10 downto 0);  
    signal tile_col:  unsigned(5 downto 0);
    signal tile_row:  unsigned(5 downto 0);
    signal tile_idx:  natural range 0 to NUM_TILES-1;
    signal pel_here:  std_logic;
    signal eat:       std_logic;

    signal near:      std_logic_vector(NUM_GHOSTS-1 downto 0);
    signal hit:       std_logic;

begin
    pac_cx   <= ('0' & unsigned(pac_x_i)) + 16;
    pac_cy   <= ('0' & unsigned(pac_y_i)) + 16;
    tile_col <= pac_cx(10 downto 5);
    tile_row <= pac_cy(10 downto 5);

    process(tile_col, tile_row, pellets)
    begin
        tile_idx <= 0;
        pel_here <= '0';
        if (tile_col < MAP_COLS) and (tile_row < MAP_ROWS) then
            tile_idx <= tile_index(tile_col, tile_row);
            pel_here <= pellets(tile_index(tile_col, tile_row));
        end if;
    end process;

    eat <= '1' when (tick_d1 = '1') and (state = PLAYING) and
                    (pel_here = '1') else '0';


    collide: for k in 0 to NUM_GHOSTS-1 generate
        signal px, py, gx, gy: unsigned(9 downto 0);
        signal dx, dy:         unsigned(9 downto 0);
    begin
        px <= unsigned(pac_x_i);
        py <= unsigned(pac_y_i);
        gx <= unsigned(ghost_x_i(10*k+9 downto 10*k));
        gy <= unsigned(ghost_y_i(10*k+9 downto 10*k));
        dx <= px - gx when (px >= gx) else gx - px;
        dy <= py - gy when (py >= gy) else gy - py;
        near(k) <= '1' when (dx < HIT_DIST) and (dy < HIT_DIST) else '0';
    end generate;

    hit <= '0' when (near = (near'range => '0')) else '1';

    carry_in(0) <= '0';
    carry_in(1) <= eat or carry_out(0);
    carry_in(2) <= carry_out(1);
    carry_in(3) <= carry_out(2);

    bcd: for i in 0 to 3 generate
        process(digit, carry_in)
        begin
            if (carry_in(i) = '1') then
                if (digit(i) = 9) then
                    digit_next(i) <= (others => '0');
                    carry_out(i)  <= '1';
                else
                    digit_next(i) <= digit(i) + 1;
                    carry_out(i)  <= '0';
                end if;
            else
                digit_next(i) <= digit(i);
                carry_out(i)  <= '0';
            end if;
        end process;
    end generate;

    
    process(clock_i, reset_i)
    begin
        if (reset_i = '1') then
            tick_d1      <= '0';
            state        <= READY;
            pellets      <= unsigned(PELLET_INIT);
            pellets_left <= to_unsigned(PELLET_TOTAL, 9);
            lives        <= "11";
            count        <= (others => '0');
            auto_start   <= '0';
            digit        <= (others => (others => '0'));
            enable_r     <= '0';
            respawn_r    <= '1';
            state_code   <= ST_READY;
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

                when WIN | GAMEOVER =>
                    if (start_i = '1') then
                        state        <= READY;
                        pellets      <= unsigned(PELLET_INIT);
                        pellets_left <= to_unsigned(PELLET_TOTAL, 9);
                        lives        <= "11";
                        auto_start   <= '0';
                        count        <= (others => '0');
                        digit        <= (others => (others => '0'));
                        enable_r     <= '0';
                        respawn_r    <= '1';
                        state_code   <= ST_READY;
                    end if;

                when others =>
                    null;
            end case;
        end if;
    end process;

    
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
                  (mode_phase /= 7) then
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

   
    pellets_o <= std_logic_vector(pellets);
    score_o   <= std_logic_vector(digit(3)) & std_logic_vector(digit(2)) &
                 std_logic_vector(digit(1)) & std_logic_vector(digit(0));
    lives_o   <= std_logic_vector(lives);
    state_o   <= state_code;
    enable_o  <= enable_r;
    respawn_o <= respawn_r;
    scatter_o <= scatter_r;

end arch;
