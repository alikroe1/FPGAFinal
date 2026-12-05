--------------------------------------------------------------------------
-- Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
-- Engineer:       Person D (game logic and integration)
-- Create Date:    2026-12-04
-- Design Name:    pacman
-- Module Name:    game_state
-- Project Name:   FPGA Pac-Man (simple version)
-- Target Devices: Digilent Cmod A7-35T (xc7a35tcpg236-1)
-- Tool versions:  Vivado 2026.1 (also checked with GHDL, --std=08)
-- Description:
--   Game rules.  Holds the pellet map, the pellets-left counter, the
--   4-digit BCD score, the number of lives and the game FSM
--   (READY, PLAYING, DYING, WIN, GAMEOVER).
--
--   Everything is updated once per frame.  The update is done on the
--   clock AFTER tick_i (tick_d1), so the movement modules, which move
--   on tick_i itself, have already put their new positions on the
--   pac/ghost inputs when we look at them.
--
--   READY    respawn_o='1', enable_o='0'.  Leave on a start_i pulse.
--            After a death (not on the first game, and not after
--            WIN / GAMEOVER) also leave automatically after 120 ticks.
--   PLAYING  enable_o='1'.  Each tick: eat the pellet under Pac-Man's
--            centre (+10 points), go to WIN when the last pellet is
--            eaten, go to DYING (lives-1) when a ghost is closer than
--            20 pixels in both x and y.
--   DYING    everything frozen for 90 ticks, then GAMEOVER if no lives
--            are left, else READY (pellets and score are kept).
--   WIN,
--   GAMEOVER enable_o='0'.  start_i reloads pellets, score and lives
--            and goes to READY, which then waits for start_i again.
-- Dependencies:   IEEE.std_logic_1164, IEEE.numeric_std, work.pacman_pkg
-- Revision:
-- Revision 0.02 - Ghost mode timer (scatter_o)
-- Revision 0.01 - File Created
-- Additional Comments:
--   Ghost mode timer (arcade level 1): scatter 7 s, chase 20 s,
--   scatter 7 s, chase 20 s, scatter 5 s, chase 20 s, scatter 5 s,
--   then chase for the rest of the life.  It counts frames only while
--   PLAYING and restarts from the first scatter at every new life
--   (whenever respawn_o='1').
--   FSM style: user enumeration type with registered (Mealy) outputs
--   and a counter for the delayed transitions (Lecture 7).
--   Score: cascaded BCD counters with combinational carries (Lecture 4
--   "counter in the middle of a chain").
--------------------------------------------------------------------------
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.pacman_pkg.all;

entity game_state is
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
end game_state;

architecture arch of game_state is

    -- Timed states, in frame ticks
    constant DYING_TICKS: natural := 90;   -- 1.5 s at 60 Hz
    constant READY_TICKS: natural := 120;  -- 2.0 s at 60 Hz
    constant HIT_DIST:    natural := 20;   -- collision distance (pixels)

    -- Ghost mode schedule in frame ticks (60 per second).  Even phases
    -- are scatter, odd phases chase; after phase 6 it stays in chase.
    type mode_len_t is array (0 to 6) of natural;
    constant MODE_LEN: mode_len_t := (420, 1200, 420, 1200, 300, 1200, 300);
    signal mode_phase: unsigned(2 downto 0)  := (others => '0'); -- 0..7
    signal mode_count: unsigned(10 downto 0) := (others => '0'); -- <2048
    signal scatter_r:  std_logic := '1';

    type state_t is (READY, PLAYING, DYING, WIN, GAMEOVER);
    signal state: state_t := READY;

    -- Registers
    signal tick_d1:      std_logic := '0';  -- tick_i delayed 1 clock
    signal pellets:      unsigned(NUM_TILES-1 downto 0)
                         := unsigned(PELLET_INIT);
    signal pellets_left: unsigned(8 downto 0)
                         := to_unsigned(PELLET_TOTAL, 9);
    signal lives:        unsigned(1 downto 0) := "11";
    signal count:        unsigned(6 downto 0) := (others => '0');
    signal auto_start:   std_logic := '0';  -- '1' = READY after a death
    signal enable_r:     std_logic := '0';
    signal respawn_r:    std_logic := '1';
    signal state_code:   std_logic_vector(2 downto 0) := ST_READY;

    -- Score: 4 BCD digits, digit 0 = units, digit 3 = thousands
    type bcd_t is array (0 to 3) of unsigned(3 downto 0);
    signal digit:      bcd_t := (others => (others => '0'));
    signal digit_next: bcd_t;
    signal carry_in:   std_logic_vector(3 downto 0);
    signal carry_out:  std_logic_vector(3 downto 0);

    -- Pellet lookup (combinational)
    signal pac_cx:    unsigned(10 downto 0);  -- pac_x+16, padded
    signal pac_cy:    unsigned(10 downto 0);  -- pac_y+16, padded
    signal tile_col:  unsigned(5 downto 0);
    signal tile_row:  unsigned(5 downto 0);
    signal tile_idx:  natural range 0 to NUM_TILES-1;
    signal pel_here:  std_logic;
    signal eat:       std_logic;

    -- Collision (combinational)
    signal near:      std_logic_vector(NUM_GHOSTS-1 downto 0);
    signal hit:       std_logic;

begin

    ----------------------------------------------------------------------
    -- Tile under Pac-Man's centre: col=(x+16)>>5, row=(y+16)>>5.
    -- One extra bit is added before the +16 so it can't overflow (L4).
    ----------------------------------------------------------------------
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

    -- One pellet eaten on this (delayed) tick
    eat <= '1' when (tick_d1 = '1') and (state = PLAYING) and
                    (pel_here = '1') else '0';

    ----------------------------------------------------------------------
    -- Collision: |pac_x-ghost_x|<20 and |pac_y-ghost_y|<20 for ghost k.
    -- The larger value is always subtracted from, so no underflow (L4).
    ----------------------------------------------------------------------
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

    ----------------------------------------------------------------------
    -- Score: four cascaded BCD counters (L4, counter in the middle of a
    -- chain).  A pellet is worth 10, so it is the carry INTO the tens
    -- digit.  The units digit has carry-in '0' and therefore stays 0.
    ----------------------------------------------------------------------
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

    ----------------------------------------------------------------------
    -- Game FSM with registered outputs (L7) and delayed transitions
    -- using "count" (L7).  Timed states load count with N-1 and leave on
    -- the tick that finds count=0, i.e. exactly N ticks after entry.
    ----------------------------------------------------------------------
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
            digit   <= digit_next;  -- only changes when eat='1'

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
                            -- last pellet eaten: WIN has priority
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

    ----------------------------------------------------------------------
    -- Ghost mode timer: nested counters (L5), counting frame ticks
    -- while PLAYING.  The inner counter runs to MODE_LEN(phase)-1, then
    -- the phase advances.  Phase 7 is the last (chase forever).
    ----------------------------------------------------------------------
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
                    -- the next phase is scatter when it is even
                    scatter_r  <= mode_phase(0);  -- odd now -> even next
                else
                    mode_count <= mode_count + 1;
                end if;
            end if;
        end if;
    end process;

    ----------------------------------------------------------------------
    -- Outputs (from internal registers only)
    ----------------------------------------------------------------------
    pellets_o <= std_logic_vector(pellets);
    score_o   <= std_logic_vector(digit(3)) & std_logic_vector(digit(2)) &
                 std_logic_vector(digit(1)) & std_logic_vector(digit(0));
    lives_o   <= std_logic_vector(lives);
    state_o   <= state_code;
    enable_o  <= enable_r;
    respawn_o <= respawn_r;
    scatter_o <= scatter_r;

end arch;
