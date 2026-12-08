--------------------------------------------------------------------------
-- Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
-- Engineer:       Pac-Man team, Person B (Player)
-- Create Date:    2026-12-04
-- Design Name:    pacman
-- Module Name:    pacman_ctrl_sim
-- Project Name:   FPGA Pac-Man (simple version)
-- Target Devices: simulation only (GHDL --std=08 / Vivado simulator)
-- Tool versions:  Vivado 2026.1 (also checked with GHDL, --std=08)
-- Description:
--   Self-checking test bench for pacman_ctrl (L2, L10).  A tick
--   process makes a 1-clock tick every TICK_N clocks (stands in for
--   frame_tick).  Directed tests:
--     0. start position (9*32, 12*32) facing left
--     1. hold LEFT: STEP pixels per tick, stops at the wall (x = 32)
--     2. respawn_i returns Pac-Man to the start
--     3. pre-turn: UP requested while moving right, turn happens at
--        x = 352 (first tile with an open tile above), not at x = 320
--     4. 90 degree request mid-tile waits for alignment; exact
--        reverse mid-tile happens on the next tick
--     5. enable_i = '0' freezes Pac-Man
--     6. long pseudo-random button sequence (about 4000 ticks)
--     7. tunnel on row 10: x 0 -> 638 going left, 638 -> 0 going right
--   An always-on checker process verifies on every clock: the 32x32
--   box never covers a wall tile (all four corners), position only
--   changes on an enabled tick and by exactly STEP, a 90 degree turn
--   only happens when aligned, respawn loads the start position.
--   Any failed assert stops the simulation (severity failure).
-- Dependencies:   IEEE.std_logic_1164, IEEE.numeric_std, work.pacman_pkg
-- Revision:
-- Revision 0.02 - maze_i port, test 7: tunnel wrap both ways
-- Revision 0.01 - File Created
-- Additional Comments:
--   Run: see docs/player.md
--------------------------------------------------------------------------
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.pacman_pkg.all;

entity pacman_ctrl_sim is
end pacman_ctrl_sim;

architecture arch of pacman_ctrl_sim is
    constant PERIOD:  time    := 40 ns;
    constant TICK_N:  natural := 4;      -- clocks per tick
    constant STEP:    natural := 2;
    constant START_X: natural := PAC_START_COL*TILE_SIZE;   -- 288
    constant START_Y: natural := PAC_START_ROW*TILE_SIZE;   -- 384

    signal clock:   std_logic := '0';
    signal reset:   std_logic := '1';
    signal done:    std_logic := '0';
    signal tick:    std_logic := '0';
    signal enable:  std_logic := '0';  -- like READY state
    signal respawn: std_logic := '0';
    signal maze:    std_logic_vector(1 downto 0) := "00";
    signal up:      std_logic := '0';
    signal down:    std_logic := '0';
    signal left:    std_logic := '0';
    signal right:   std_logic := '0';
    signal pac_x:   std_logic_vector(9 downto 0);
    signal pac_y:   std_logic_vector(9 downto 0);
    signal pac_dir: std_logic_vector(1 downto 0);

    signal tick_cnt:  natural range 0 to TICK_N-1 := 0;
    signal moved_px:  natural := 0;   -- total distance moved
    signal turns:     natural := 0;   -- number of 90 degree turns
    signal reverses:  natural := 0;   -- number of reversals

    -- integer versions of the outputs, easier to compare
    signal xi: natural;
    signal yi: natural;
begin

    dut: pacman_ctrl
        generic map(STEP => STEP)
        port map(clock_i => clock, reset_i => reset, tick_i => tick,
                 enable_i => enable, respawn_i => respawn, maze_i => maze,
                 up_i => up, down_i => down, left_i => left,
                 right_i => right, pac_x_o => pac_x, pac_y_o => pac_y,
                 pac_dir_o => pac_dir);

    xi <= to_integer(unsigned(pac_x));
    yi <= to_integer(unsigned(pac_y));

    -- Clock process
    process
    begin
        if (done = '1') then
            wait;
        end if;
        clock <= '0';
        wait for PERIOD/2;
        clock <= '1';
        wait for PERIOD/2;
    end process;

    -- Reset process: release between clock edges
    process
    begin
        reset <= '1';
        wait for 2.5*PERIOD;
        reset <= '0';
        wait;
    end process;

    -- Tick: one clock pulse every TICK_N clocks (like frame_tick)
    process(clock)
    begin
        if rising_edge(clock) then
            if (tick_cnt = TICK_N-1) then
                tick_cnt <= 0;
                tick     <= '1';
            else
                tick_cnt <= tick_cnt+1;
                tick     <= '0';
            end if;
        end if;
    end process;

    ----------------------------------------------------------------------
    -- Always-on checker.  At each rising edge the outputs still show
    -- the values loaded at the previous edge, so "p_" variables hold
    -- what the DUT saw at the previous edge and "x/y/d" what it made.
    ----------------------------------------------------------------------
    process(clock)
        variable x, y:       unsigned(9 downto 0);
        variable x2, y2:     unsigned(9 downto 0);  -- far corner
        variable d:          std_logic_vector(1 downto 0);
        variable p_x, p_y:   unsigned(9 downto 0);
        variable p_d:        std_logic_vector(1 downto 0);
        variable p_go:       std_logic := '0';  -- enabled tick
        variable p_respawn:  std_logic := '0';
        variable p_valid:    boolean   := false;
        variable dist:       natural;
        variable p_aligned:  boolean;
    begin
        if rising_edge(clock) then
            x := unsigned(pac_x);
            y := unsigned(pac_y);
            d := pac_dir;
            if (reset = '0') then
                -- Invariant: no corner of the 32x32 box is on a wall
                x2 := x+31;
                y2 := y+31;
                assert tile_is_wall(x(9 downto 5),  y(9 downto 5))  = '0'
                   and tile_is_wall(x2(9 downto 5), y(9 downto 5))  = '0'
                   and tile_is_wall(x(9 downto 5),  y2(9 downto 5)) = '0'
                   and tile_is_wall(x2(9 downto 5), y2(9 downto 5)) = '0'
                    report "Pac-Man overlaps a wall tile" severity failure;

                if p_valid then
                    -- x distance the short way round (tunnel)
                    dist := abs(to_integer(x)-to_integer(p_x));
                    if (dist > SCREEN_W/2) then
                        dist := SCREEN_W - dist;
                    end if;
                    dist := dist + abs(to_integer(y)-to_integer(p_y));
                    p_aligned := (p_x(4 downto 0) = "00000") and
                                 (p_y(4 downto 0) = "00000");
                    if (p_respawn = '1') then
                        assert to_integer(x) = START_X and
                               to_integer(y) = START_Y and d = DIR_LEFT
                            report "respawn did not load start"
                            severity failure;
                    elsif (p_go = '0') then
                        assert x = p_x and y = p_y and d = p_d
                            report "changed without an enabled tick"
                            severity failure;
                    else
                        assert dist = 0 or dist = STEP
                            report "moved by more than STEP"
                            severity failure;
                        -- a stand still is only allowed when aligned
                        assert dist = STEP or p_aligned
                            report "stopped between tiles"
                            severity failure;
                        if (d /= p_d) then
                            if (d = (p_d(1) & (not p_d(0)))) then
                                reverses <= reverses+1;
                            else
                                assert p_aligned
                                    report "90 degree turn off-tile"
                                    severity failure;
                                turns <= turns+1;
                            end if;
                        end if;
                        moved_px <= moved_px+dist;
                    end if;
                end if;
                p_valid := true;
            end if;
            p_x       := x;
            p_y       := y;
            p_d       := d;
            p_go      := tick and enable and (not respawn);
            p_respawn := respawn;
        end if;
    end process;

    ----------------------------------------------------------------------
    -- Stimulus and directed checks
    ----------------------------------------------------------------------
    process
        -- Wait for n ticks, then a quarter period so outputs are settled
        -- (inputs therefore never change on a clock edge)
        procedure wait_ticks(n: natural) is
        begin
            for k in 1 to n loop
                wait until rising_edge(clock) and tick = '1';
            end loop;
            wait for PERIOD/4;
        end procedure;

        procedure buttons(u, dn, l, r: std_logic) is
        begin
            up    <= u;
            down  <= dn;
            left  <= l;
            right <= r;
        end procedure;

        procedure do_respawn is
        begin
            respawn <= '1';
            wait for 3*PERIOD;
            assert xi = START_X and yi = START_Y and pac_dir = DIR_LEFT
                report "respawn: not at start" severity failure;
            respawn <= '0';
        end procedure;

        variable seed:   natural := 12345;
        variable hold:   natural;
        variable fx, fy: natural;
        variable seen:   boolean;
    begin
        wait for 10*PERIOD + PERIOD/4;

        -- 0. Start position
        assert xi = START_X and yi = START_Y and pac_dir = DIR_LEFT
            report "wrong start position" severity failure;
        assert START_X = 288 and START_Y = 384
            report "unexpected P tile in maze" severity failure;
        report "0. start (288,384) facing left  ok";
        enable <= '1';

        -- 1. Hold LEFT, run into the wall at column 0
        buttons('0', '0', '1', '0');
        wait_ticks(1);
        assert xi = START_X-STEP and yi = START_Y
            report "LEFT: first step wrong" severity failure;
        wait_ticks(127);                    -- 8 tiles = 256 px = 128
        assert xi = 32 and yi = START_Y
            report "LEFT: did not reach x=32" severity failure;
        wait_ticks(50);
        assert xi = 32 and yi = START_Y and pac_dir = DIR_LEFT
            report "LEFT: did not stop at the wall" severity failure;
        buttons('0', '0', '0', '0');
        report "1. LEFT moves STEP per tick, stops at x=32  ok";

        -- 2. Respawn
        do_respawn;
        report "2. respawn returns to start  ok";

        -- 3. Pre-turn: start right, then request UP and hold it
        buttons('0', '0', '0', '1');
        wait_ticks(1);
        assert xi = START_X+STEP and pac_dir = DIR_RIGHT
            report "RIGHT: first step wrong" severity failure;
        buttons('1', '0', '0', '0');
        seen := false;
        for k in 1 to 60 loop
            wait_ticks(1);
            if (pac_dir = DIR_UP) and (not seen) then
                seen := true;
                assert xi = 352 and yi = START_Y-STEP
                    report "pre-turn at wrong place" severity failure;
            end if;
            if (not seen) then
                assert pac_dir = DIR_RIGHT and yi = START_Y
                    report "left the corridor early" severity failure;
            end if;
        end loop;
        assert seen report "pre-turn never happened" severity failure;
        wait_ticks(40);
        assert xi = 352 and yi = 320 and pac_dir = DIR_UP
            report "UP: did not stop below wall at y=320"
            severity failure;
        buttons('0', '0', '0', '0');
        report "3. pre-turn at x=352 (not 320), stop at y=320  ok";

        -- 4a. 90 degree request mid-tile waits for alignment
        buttons('0', '1', '0', '0');        -- DOWN (aligned, open)
        wait_ticks(3);
        assert xi = 352 and yi = 326 and pac_dir = DIR_DOWN
            report "DOWN: wrong" severity failure;
        buttons('0', '0', '1', '0');        -- LEFT while mid-tile
        for k in 1 to 29 loop               -- y 328 .. 384
            wait_ticks(1);
            assert pac_dir = DIR_DOWN and xi = 352
                report "turned mid-tile" severity failure;
        end loop;
        assert yi = 384 report "not at row 12" severity failure;
        wait_ticks(1);                      -- aligned at (352,384)
        assert pac_dir = DIR_LEFT and xi = 350 and yi = 384
            report "LEFT turn at row 12 failed" severity failure;
        -- 4b. Exact reverse mid-tile: next tick
        buttons('0', '0', '0', '1');        -- RIGHT = reverse of LEFT
        wait_ticks(1);
        assert pac_dir = DIR_RIGHT and xi = 352
            report "mid-tile reverse failed" severity failure;
        buttons('0', '0', '0', '0');
        report "4. mid-tile: 90 degree waits, reverse is immediate  ok";

        -- 5. enable_i = '0' freezes everything
        buttons('1', '0', '0', '0');
        wait_ticks(3);
        fx := xi;
        fy := yi;
        enable <= '0';
        buttons('0', '1', '0', '0');
        wait_ticks(20);
        assert xi = fx and yi = fy
            report "moved while enable_i = 0" severity failure;
        enable <= '1';
        buttons('0', '0', '0', '0');
        report "5. enable_i = '0' freezes Pac-Man  ok";

        -- 6. Long pseudo-random run with the invariant checker on
        do_respawn;
        for seg in 1 to 60 loop
            seed := (seed*75 + 74) mod 65537;  -- small LCG
            case seed mod 5 is
                when 0      => buttons('1', '0', '0', '0');
                when 1      => buttons('0', '1', '0', '0');
                when 2      => buttons('0', '0', '1', '0');
                when 3      => buttons('0', '0', '0', '1');
                when others => buttons('0', '0', '0', '0');
            end case;
            seed := (seed*75 + 74) mod 65537;
            hold := 10 + (seed mod 120);
            wait_ticks(hold);
            if (seg = 30) then              -- one respawn in the middle
                do_respawn;
            end if;
        end loop;
        buttons('0', '0', '0', '0');
        report "6. random run: moved " & integer'image(moved_px) &
               " px, " & integer'image(turns) & " turns, " &
               integer'image(reverses) & " reverses, no wall hit  ok";
        assert moved_px > 3000 and turns > 10
            report "random run did not exercise enough" severity failure;

        -- 7. Tunnel on row 10 of maze 0
        do_respawn;
        buttons('1', '0', '0', '0');        -- UP latched: left, then up
        wait_ticks(60);                     -- at col 8 it turns up
        assert xi = 256 and yi = 320 and pac_dir = DIR_UP
            report "tunnel: did not reach (8,10)" severity failure;
        buttons('0', '0', '1', '0');        -- LEFT along row 10
        wait_ticks(128);                    -- 256 px
        assert xi = 0 and yi = 320
            report "tunnel: not at x=0" severity failure;
        wait_ticks(1);
        assert xi = SCREEN_W-STEP and yi = 320 and pac_dir = DIR_LEFT
            report "tunnel: no wrap 0 -> 638" severity failure;
        wait_ticks(31);
        assert xi = 576 and yi = 320
            report "tunnel: did not keep going left" severity failure;
        buttons('0', '0', '0', '1');        -- reverse: RIGHT
        wait_ticks(32);
        assert xi = 0 and yi = 320 and pac_dir = DIR_RIGHT
            report "tunnel: no wrap 638 -> 0" severity failure;
        buttons('0', '0', '0', '0');
        report "7. tunnel wraps both ways  ok";

        report "pacman_ctrl_sim: PASS (all 8 checks + invariants)";
        done <= '1';
        wait;
    end process;

end arch;
