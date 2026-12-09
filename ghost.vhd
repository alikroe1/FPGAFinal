--------------------------------------------------------------------------
-- Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
-- Engineer:       Daniel Guo (Ghosts)
-- Create Date:    2026-11-04
-- Design Name:    pacman
-- Module Name:    ghost
-- Project Name:   FPGA Pac-Man 
-- Target Devices: Digilent Cmod A7-35T (xc7a35tcpg236-1)
-- Tool versions:  Vivado 2026.1 (also checked with GHDL, --std=08)
-- Description:
--   One ghost.  Holds the ghost position (x,y = top-left pixel of the
--   32x32 sprite) and its current direction.  On frame ticks it moves
--   2 px, but skips every 4th tick, so its speed is 1.5 px per frame
--   (Pac-Man moves 2 px per frame).
--
--   Target tile (generic PERSONALITY, team spec):
--     0 "Blinky": Pac-Man's tile.
--     1 "Pinky":  4 tiles ahead of Pac-Man in his direction (walls are
--                 ignored; the target may be off the map).
--     2 "Inky":   2 x (the tile 2 ahead of Pac-Man) - Blinky's tile.
--     3 "Clyde":  Pac-Man's tile if Clyde is more than 8 tiles away
--                 from him (straight-line), else the bottom-left
--                 corner tile (0,14).
--   "Pac-Man's tile" is the tile under his center, (p+16)>>5.
--   Scatter mode (scatter_i='1', timed by game_state): every ghost
--   targets its own corner instead: Blinky top-right (19,0), Pinky
--   top-left (0,0), Inky bottom-right (19,14), Clyde bottom-left
--   (0,14).  When scatter_i changes, the ghost reverses on its next
--   move (arcade rule), unless it is at a tile center facing a wall
--   behind it; then it just makes a normal decision.
--   The target is recomputed every clock into a register (signed tile
--   coordinates, because it can be off the map or negative).
--
--   Modes (mode_o, GM_* in pacman_pkg):
--     GM_NORMAL  the targets above.
--     GM_FRIGHT  set by power_i (unless eaten), with a forced reversal.
--                Target = a random tile from rand_i (lfsr16, Lecture 9),
--                rotated by 4*PERSONALITY so the ghosts differ.  Moves
--                2 px every other tick.  Back to normal when fright_i
--                is '0'.
--     GM_EATEN   set by eaten_i.  Target = own start tile, 2 px every
--                tick; back to normal on reaching the start tile.
--   respawn_i puts every ghost back to GM_NORMAL.
--
--   At aligned positions the ghost takes the open neighbor tile with
--   the smallest straight-line distance to the target, compared as
--   dx*dx+dy*dy (no square root needed; multiplication from L5).  It
--   never reverses unless it is in a dead end.  Ties are broken in the
--   arcade order up, left, down, right.  Movement is otherwise
--   deterministic; the only randomness is the frightened-mode target
--   tile, taken from rand_i (lfsr16).
-- Dependencies:   IEEE.std_logic_1164, IEEE.numeric_std, pacman_pkg
-- Revision:
-- Revision 0.06 - Header: corrected the "no random numbers" claim,
--                 since GM_FRIGHT uses rand_i
-- Revision 0.05 - Frightened and eaten modes, rand_i, mode_o
-- Revision 0.04 - maze_i (four mazes); tunnel: x wraps at the screen
--                 edge and neighbour distances use column -1 / 20
--                 across the tunnel
-- Revision 0.03 - Scatter mode (corner targets, reverse on switch)
-- Revision 0.02 - Targeting changed to the team's four-ghost spec
-- Revision 0.01 - File Created
-- Additional Comments:
--   Directions: "00" right, "01" left, "10" up, "11" down.  The
--   reverse of a direction is that direction with bit 0 inverted.
--   blinky_x_i/blinky_y_i are only used by PERSONALITY 2; connect
--   ghost 0's position to them for every ghost.
--------------------------------------------------------------------------
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.pacman_pkg.all;

entity ghost is
    generic(
        START_COL: natural := 9;       -- start tile column
        START_ROW: natural := 7;       -- start tile row
        PERSONALITY: natural := 0      -- 0..3, see description
    );
    port(
        clock_i:   in  std_logic;  -- 25.2 MHz system clock
        reset_i:   in  std_logic;  -- asynchronous, active high
        tick_i:    in  std_logic;  -- frame tick (1 clock pulse)
        enable_i:  in  std_logic;  -- '1' = movement allowed
        respawn_i: in  std_logic;  -- '1' = hold at start tile
        maze_i:    in  std_logic_vector(1 downto 0); -- maze number
        pac_x_i:   in  std_logic_vector(9 downto 0); -- Pac-Man x
        pac_y_i:   in  std_logic_vector(9 downto 0); -- Pac-Man y
        pac_dir_i: in  std_logic_vector(1 downto 0); -- Pac-Man dir
        scatter_i: in  std_logic;                    -- '1' = scatter
        power_i:   in  std_logic;                     -- power pellet eaten
        fright_i:  in  std_logic;                     -- frightened time
        eaten_i:   in  std_logic;                     -- this ghost eaten
        rand_i:    in  std_logic_vector(15 downto 0); -- lfsr16 value
        blinky_x_i: in std_logic_vector(9 downto 0); -- ghost 0 x ( you need blinky as a seperate input b/c inky )
        blinky_y_i: in std_logic_vector(9 downto 0); -- ghost 0 y
        ghost_x_o: out std_logic_vector(9 downto 0); -- ghost x
        ghost_y_o: out std_logic_vector(9 downto 0); -- ghost y
        mode_o:    out std_logic_vector(1 downto 0)  -- GM_* mode
    );
end ghost;

architecture arch of ghost is

    -- Start position in pixels
    constant START_X: unsigned(9 downto 0)
                      := to_unsigned(START_COL*TILE_SIZE, 10);
    constant START_Y: unsigned(9 downto 0)
                      := to_unsigned(START_ROW*TILE_SIZE, 10);

    -- Start / respawn direction
    constant D_UP:    unsigned(1 downto 0) := unsigned(DIR_UP);

    -- Tie-break order (arcade): up, left, down, right
    type order_t is array (0 to 3) of natural;
    constant TIE_ORDER: order_t := (2, 1, 3, 0);

    -- Scatter corners, indexed by PERSONALITY (also Clyde's "too
    -- close" target, which is his own corner, bottom-left)
    type corner_t is array (0 to 3) of integer;
    constant CORNER_COLS: corner_t := (MAP_COLS-1, 0, MAP_COLS-1, 0);
    constant CORNER_ROWS: corner_t := (0, 0, MAP_ROWS-1, MAP_ROWS-1);
    constant CORNER_COL: signed(7 downto 0)
                         := to_signed(CORNER_COLS(PERSONALITY), 8);
    constant CORNER_ROW: signed(7 downto 0)
                         := to_signed(CORNER_ROWS(PERSONALITY), 8);

    -- One entry per direction code
    type tile_arr_t is array (0 to 3) of unsigned(5 downto 0);
    type dist_arr_t is array (0 to 3) of unsigned(13 downto 0);
    type scol_arr_t is array (0 to 3) of signed(8 downto 0);

    -- Power-on values equal the reset values (L3)
    signal x:        unsigned(9 downto 0) := START_X; -- top-left pixel
    signal y:        unsigned(9 downto 0) := START_Y;
    signal dir:      unsigned(1 downto 0) := D_UP;    -- direction
    signal tick_cnt: unsigned(1 downto 0) := "00";    -- skip when 3
    signal tgt_col:  signed(7 downto 0) := (others => '0'); -- target
    signal tgt_row:  signed(7 downto 0) := (others => '0');
    signal scat_d:   std_logic := '1';     -- scatter_i one clock ago
    signal rev_pend: std_logic := '0';     -- reverse on next move
    signal mode:     std_logic_vector(1 downto 0) := GM_NORMAL;
    signal new_dir:  unsigned(1 downto 0);  -- decision (combinational)
    signal aligned:  std_logic;             -- x and y on a tile corner

    -- function to get the title under a pixel. wee add 16 to get to center b/ pac is 32 pixels wide, and then we divide by 32 to find which tile.
    function center_tile(p: std_logic_vector(9 downto 0))
        return signed is
        variable sum: unsigned(10 downto 0);
    begin
        sum := ('0' & unsigned(p)) + 16;
        return signed(resize(sum(10 downto 5), 8));
    end center_tile;

    -- d*d for a signed difference, as an unsigned number
    function square(d: signed(8 downto 0)) return unsigned is
        variable p: signed(17 downto 0);
    begin
        p := d * d;
        return unsigned(p(12 downto 0));   -- |d| <= 90, so d*d < 2**13
    end square;

begin

    aligned <= '1' when (x(4 downto 0) = "00000" and
                         y(4 downto 0) = "00000") else '0';

    ----------------------------------------------------------------------
    -- The target tile process. Target for each ghost is computed every clock 
    ----------------------------------------------------------------------
    process(clock_i, reset_i) -- async reset
        variable pc, pr:   signed(7 downto 0);  -- Pac-Man tile
        variable ac, ar:   signed(7 downto 0);  -- tile ahead of him
        variable bc, br:   signed(7 downto 0);  -- Blinky's tile
        variable gc, gr:   signed(7 downto 0);  -- own tile
        variable n:        natural range 0 to 4; -- how many tiles ahead to look
        variable dc, dr:   signed(8 downto 0); -- clyde to packman difference, 9 bits for edge case
        variable d2:       unsigned(13 downto 0); -- clyde's squared difference
        variable rnd:      unsigned(15 downto 0);
    begin
        if (reset_i = '1') then -- reset, clear the targt
            tgt_col <= (others => '0');
            tgt_row <= (others => '0');
        elsif rising_edge(clock_i) then -- otherwise recompute the target every clock
            pc := center_tile(pac_x_i);
            pr := center_tile(pac_y_i);

            -- How far ahead this personality looks
            if (PERSONALITY = 1) then -- Pinky (4 tiles ahead)
                n := 4;
            elsif (PERSONALITY = 2) then -- Inky (2 titles ahead)
                n := 2;
            else
                n := 0; -- no look ahead for clyde or blinky
            end if;
            ac := pc; -- copy pacman's position for now
            ar := pr;
            case pac_dir_i is -- based off which direction pacman is facing, the computation is different
                when "00"   => ac := pc + n;   -- right
                when "01"   => ac := pc - n;   -- left
                when "10"   => ar := pr - n;   -- up
                when others => ar := pr + n;   -- down
            end case;

            if (mode = GM_EATEN) then -- go home to the start tile
                tgt_col <= to_signed(START_COL, 8);
                tgt_row <= to_signed(START_ROW, 8);
            elsif (mode = GM_FRIGHT) then -- random tile from the LFSR
                rnd := rotate_left(unsigned(rand_i), 4*PERSONALITY);
                tgt_col <= signed(resize(rnd(4 downto 0), 8));
                tgt_row <= signed(resize(rnd(8 downto 5), 8));
            elsif (scatter_i = '1') then -- scatter mode, everyone goes to corner
                tgt_col <= CORNER_COL;
                tgt_row <= CORNER_ROW;
            elsif (PERSONALITY = 0) or (PERSONALITY = 1) then -- blinky or pinky are just chasing the person, so after the ac/r
                tgt_col <= ac; --calcuation above it just goes for that. 
                tgt_row <= ar;
            elsif (PERSONALITY = 2) then -- Inky is different because it has to take into blinky for account.
                -- 2*ahead - Blinky (shift left = times 2)
                bc := center_tile(blinky_x_i);
                br := center_tile(blinky_y_i);
                tgt_col <= shift_left(ac, 1) - bc;
                tgt_row <= shift_left(ar, 1) - br;
            else
                -- Clyde: chase only when more than 8 tiles away
                gc := center_tile(std_logic_vector(x));
                gr := center_tile(std_logic_vector(y));
                dc := resize(gc, 9) - resize(pc, 9); -- clyde's special distance resized to fit. (in case it overflows)
                dr := resize(gr, 9) - resize(pr, 9);
                d2 := ('0' & square(dc)) + ('0' & square(dr));
                if (d2 > 64) then
                    tgt_col <= pc;
                    tgt_row <= pr;
                else
                    tgt_col <= CORNER_COL;
                    tgt_row <= CORNER_ROW;
                end if;
            end if;
        end if;
    end process;

    ----------------------------------------------------------------------
    -- Direction decision (combinational, cool stuff). given where ghost is, where its facing, and the target, output best direction 
    ----------------------------------------------------------------------
    process(x, y, dir, tgt_col, tgt_row, maze_i) --reads every input
        variable col:      unsigned(5 downto 0);   -- ghost padded tile column
        variable row:      unsigned(5 downto 0);   -- ghost padded tile row
        variable ncol:     tile_arr_t;             -- neighbor tiles
        variable nrow:     tile_arr_t;
        variable open_d:   std_logic_vector(3 downto 0); -- not a wall (bit i = '1' if neighbor i is open)
        variable cand:     std_logic_vector(3 downto 0); -- bit i = '1' if neighbor i can be go through
        variable dist:     dist_arr_t;             -- squared distance
        variable dcol:     scol_arr_t;  -- neighbour column for the distance
        variable dc, dr:   signed(8 downto 0); -- dx, dy to target for each nyeighbor
        variable best:     unsigned(13 downto 0); -- smallest distance neighbor
        variable best_d:   unsigned(1 downto 0); -- directoin to that best neigbor
        variable d:        natural range 0 to 3; -- loop variable
        variable rev:      natural range 0 to 3; -- reverse of current direction to stop U-turns
    begin
        -- tile ghost is currently starnding on (exact, because we only use it when aligned)
        col := '0' & x(9 downto 5);
        row := '0' & y(9 downto 5);

        -- Neighbor tiles, indexed by direction code
        ncol(0) := col + 1;  nrow(0) := row;      -- right
        ncol(1) := col - 1;  nrow(1) := row;      -- left
        ncol(2) := col;      nrow(2) := row - 1;  -- up
        ncol(3) := col;      nrow(3) := row + 1;  -- down

        -- Open neighbors.  Out of map counts as a wall: tile_is_wall
        -- handles that, and col-1 / row-1 at 0 wrap to 63 (outside). tile_is_wall is in pacman_pkg.vhd
        for i in 0 to 3 loop
            open_d(i) := not tile_is_wall(unsigned(maze_i), ncol(i), nrow(i));
        end loop;

        -- Candidates: open, but not the reverse of dir, unless the
        -- reverse is the only open neighbor (dead end)
        rev  := to_integer(dir xor "01");
        cand := open_d;
        cand(rev) := '0';
        if (cand = "0000") then
            cand := open_d;
        end if;

        -- Squared distance from each neighbor to the target.  The
        -- distance column is -1 left of column 0 and 20 right of column
        -- 19, so a ghost in the tunnel measures across the edge.
        -- Neighbors are -1..20 and targets -23..42, so each difference
        -- fits in 9 signed bits and the sum in 14 bits.
        dcol(0) := signed(resize(col, 9)) + 1;
        dcol(1) := signed(resize(col, 9)) - 1;
        dcol(2) := signed(resize(col, 9));
        dcol(3) := signed(resize(col, 9));
        for i in 0 to 3 loop
            dc := dcol(i) - resize(tgt_col, 9);
            dr := signed(resize(nrow(i), 9)) - resize(tgt_row, 9);
            dist(i) := ('0' & square(dc)) + ('0' & square(dr));
        end loop;

        -- Smallest distance, ties in order U, L, D, R
        best   := (others => '1');
        best_d := dir;
        for i in 0 to 3 loop
            d := TIE_ORDER(i);
            if (cand(d) = '1') and (dist(d) < best) then
                best   := dist(d);
                best_d := to_unsigned(d, 2);
            end if;
        end loop;
        new_dir <= best_d;
    end process;

    ----------------------------------------------------------------------
    -- Position / direction registers. Changes x and y of the specific ghost's and the dir. Handles respawn, detects scatter, and mvoes it 2 px on 3/4 ticks. 
    -- it's 3/4 ticks to be slower than pacman. 
    ----------------------------------------------------------------------
    process(clock_i, reset_i)
        variable move_dir: unsigned(1 downto 0);
        variable back:     unsigned(1 downto 0);
        variable back_ok:  boolean;
        variable go:       boolean;
    begin
        if (reset_i = '1') then
            x        <= START_X;
            y        <= START_Y;
            dir      <= D_UP;
            tick_cnt <= (others => '0');
            scat_d   <= '1';
            rev_pend <= '0';
            mode     <= GM_NORMAL;
        elsif rising_edge(clock_i) then
            scat_d <= scatter_i;
            if (respawn_i = '1') then
                x        <= START_X;
                y        <= START_Y;
                dir      <= D_UP;
                tick_cnt <= (others => '0');
                rev_pend <= '0';
                mode     <= GM_NORMAL;
            else
                -- Mode switch or frightened start (edge detection, L3):
                -- reverse on the next move
                if (scatter_i /= scat_d) or
                   ((power_i = '1') and (mode /= GM_EATEN)) then
                    rev_pend <= '1';
                end if;
                if (eaten_i = '1') then
                    mode <= GM_EATEN;
                elsif (power_i = '1') and (mode /= GM_EATEN) then
                    mode <= GM_FRIGHT;
                elsif (mode = GM_FRIGHT) and (fright_i = '0') then
                    mode <= GM_NORMAL;
                elsif (mode = GM_EATEN) and (x = START_X) and
                      (y = START_Y) then
                    mode <= GM_NORMAL;
                end if;
            end if;
            if (respawn_i = '0') and (tick_i = '1') and
               (enable_i = '1') then
                tick_cnt <= tick_cnt + 1;      -- 0,1,2,3,0,...
                if (mode = GM_EATEN) then      -- every tick
                    go := true;
                elsif (mode = GM_FRIGHT) then  -- every other tick
                    go := (tick_cnt(0) = '0');
                else                           -- skip every 4th tick
                    go := (tick_cnt /= 3);
                end if;
                if go then
                    -- Can we turn around?  Always between tiles (we
                    -- came from there); at a tile center only if the
                    -- tile behind is open.
                    back := dir xor "01";
                    back_ok := true;
                    if (aligned = '1') then -- this is to check if you're on a tile center. You can't change directions if you're not on a tile cente.r 
                        case back is -- check back
                            when "00" =>
                                back_ok := tile_is_wall(unsigned(maze_i),
                                    x(9 downto 5) + 1, y(9 downto 5)) = '0';
                            when "01" =>
                                back_ok := tile_is_wall(unsigned(maze_i),
                                    x(9 downto 5) - 1, y(9 downto 5)) = '0';
                            when "10" =>
                                back_ok := tile_is_wall(unsigned(maze_i),
                                    x(9 downto 5), y(9 downto 5) - 1) = '0';
                            when others =>
                                back_ok := tile_is_wall(unsigned(maze_i),
                                    x(9 downto 5), y(9 downto 5) + 1) = '0';
                        end case;
                    end if;
                    if (rev_pend = '1') and back_ok then
                        move_dir := back;           -- forced reversal
                    elsif (aligned = '1') then
                        move_dir := new_dir;        -- turn at tile center
                    else
                        move_dir := dir;
                    end if;
                    rev_pend <= '0';
                    dir <= move_dir;
                    case move_dir is
                        when "00" =>  x <= wrap_add(x, 2);   -- right
                        when "01" =>  x <= wrap_sub(x, 2);   -- left
                        when "10" =>  y <= y - 2;   -- up
                        when "11" =>  y <= y + 2;   -- down
                        when others => null;
                    end case;
                end if;
            end if;
        end if;
    end process;

    ghost_x_o <= std_logic_vector(x);
    ghost_y_o <= std_logic_vector(y);
    mode_o    <= mode;

end arch;
