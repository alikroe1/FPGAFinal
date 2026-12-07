
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.pacman_pkg.all;

entity pacman_ctrl is
    generic(
        STEP: natural := 2   -- pixels moved per frame tick
    );
    port(
        clock_i:   in  std_logic;
        reset_i:   in  std_logic;
        tick_i:    in  std_logic;  -- frame tick (1 clock pulse)
        enable_i:  in  std_logic;  -- '1' = movement allowed
        respawn_i: in  std_logic;  -- '1' = hold at start tile
        up_i:      in  std_logic;  -- debounced levels, '1'=pressed
        down_i:    in  std_logic;
        left_i:    in  std_logic;
        right_i:   in  std_logic;
        pac_x_o:   out std_logic_vector(9 downto 0);
        pac_y_o:   out std_logic_vector(9 downto 0);
        pac_dir_o: out std_logic_vector(1 downto 0)
    );
end pacman_ctrl;

architecture arch of pacman_ctrl is
    constant START_X: unsigned(9 downto 0)
                      := to_unsigned(PAC_START_COL*TILE_SIZE, 10);
    constant START_Y: unsigned(9 downto 0)
                      := to_unsigned(PAC_START_ROW*TILE_SIZE, 10);
    constant STEP_U:  unsigned(9 downto 0) := to_unsigned(STEP, 10);

    -- register signals
    signal x:        unsigned(9 downto 0) := START_X;
    signal y:        unsigned(9 downto 0) := START_Y;
    signal dir:      std_logic_vector(1 downto 0) := DIR_LEFT;
    signal req:      std_logic_vector(1 downto 0) := DIR_LEFT;
    signal x_next:   unsigned(9 downto 0);
    signal y_next:   unsigned(9 downto 0);
    signal dir_next: std_logic_vector(1 downto 0);
    signal req_next: std_logic_vector(1 downto 0);

    -- current tile
    signal col:      unsigned(5 downto 0);
    signal row:      unsigned(5 downto 0);
    signal aligned:  std_logic;

    -- wall flags
    signal wall_r:   std_logic;
    signal wall_l:   std_logic;
    signal wall_u:   std_logic;
    signal wall_d:   std_logic;
    signal wall_req: std_logic;  -- whats next in req_next direction
    signal wall_dir: std_logic;  -- whats next in current direction

    -- ,ovement decision
    signal move:     std_logic;  -- '1' = move STEP pixels this clock
    signal move_dir: std_logic_vector(1 downto 0);
begin

    --tile position
    col     <= '0' & x(9 downto 5); 
    row     <= '0' & y(9 downto 5);
    aligned <= '1' when (x(4 downto 0) = "00000") and
                        (y(4 downto 0) = "00000") else '0'; --center of tile

   -- is wall a tile 1 for yes 0 for no
    wall_r  <= tile_is_wall(col+1, row); 
    wall_l  <= tile_is_wall(col-1, row);
    wall_u  <= tile_is_wall(col, row-1);
    wall_d  <= tile_is_wall(col, row+1);

    -- flags for the request and for dir
    process(req_next, dir, wall_r, wall_l, wall_u, wall_d)
    begin
        --if direction player requests is __ is that direction a wall
        case req_next is
            when DIR_RIGHT => wall_req <= wall_r;
            when DIR_LEFT  => wall_req <= wall_l;
            when DIR_UP    => wall_req <= wall_u;
            when DIR_DOWN  => wall_req <= wall_d;
            when others    => wall_req <= '1';
        end case;
        --if direction pacman is already going in is __ is that a wall?
        case dir is
            when DIR_RIGHT => wall_dir <= wall_r;
            when DIR_LEFT  => wall_dir <= wall_l;
            when DIR_UP    => wall_dir <= wall_u;
            when DIR_DOWN  => wall_dir <= wall_d;
            when others    => wall_dir <= '1';
        end case;
    end process;

    --requested direction
    process(req, up_i, down_i, left_i, right_i)
    begin
        if (up_i = '1') then
            req_next <= DIR_UP;
        elsif (down_i = '1') then
            req_next <= DIR_DOWN;
        elsif (left_i = '1') then
            req_next <= DIR_LEFT;
        elsif (right_i = '1') then
            req_next <= DIR_RIGHT;
        else
            req_next <= req;           -- keep the last request
        end if;
    end process;

    
    -- Movement decision
    
    -- Uses req_next (the request including a button pressed during
    -- this very clock), so a press on the tick clock is not missed.
    process(tick_i, enable_i, respawn_i, aligned, req_next, dir,
            wall_req, wall_dir)
    begin
        -- default: nothing happens
        dir_next <= dir;
        move     <= '0';
        move_dir <= dir;
        if (tick_i = '1') and (enable_i = '1') and
           (respawn_i = '0') then
            if (aligned = '1') then
                if (wall_req = '0') then       -- turn 
                    dir_next <= req_next;
                    move_dir <= req_next;
                    move     <= '1';
                elsif (wall_dir = '0') then    -- keep going
                    move     <= '1';
                end if;                        -- else stand still
            else
                --  exact reverse 
                if (req_next = (dir(1) & (not dir(0)))) then
                    dir_next <= req_next;
                    move_dir <= req_next;
                end if;
                move <= '1';
            end if;
        end if;
    end process;

    -- updating position/coordinates
  
    process(x, y, move, move_dir)
    begin
        x_next <= x;
        y_next <= y;
        if (move = '1') then
            case move_dir is
                when DIR_RIGHT => x_next <= x+STEP_U;
                when DIR_LEFT  => x_next <= x-STEP_U;
                when DIR_UP    => y_next <= y-STEP_U;
                when DIR_DOWN  => y_next <= y+STEP_U;
                when others    => null;
            end case;
        end if;
    end process;

   
    -- Clocked segment
    
    process(clock_i, reset_i)
    begin
        if (reset_i = '1') then
            x   <= START_X;
            y   <= START_Y;
            dir <= DIR_LEFT;
            req <= DIR_LEFT;
        elsif rising_edge(clock_i) then
            if (respawn_i = '1') then      -- synchronous load
                x   <= START_X;
                y   <= START_Y;
                dir <= DIR_LEFT;
                req <= DIR_LEFT;
            else
                x   <= x_next;
                y   <= y_next;
                dir <= dir_next;
                req <= req_next;
            end if;
        end if;
    end process;

    pac_x_o   <= std_logic_vector(x);
    pac_y_o   <= std_logic_vector(y);
    pac_dir_o <= dir;

end arch;
