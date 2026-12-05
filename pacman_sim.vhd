--------------------------------------------------------------------------
-- Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
-- Engineer:       Person D (game logic and integration)
-- Create Date:    2026-12-04
-- Design Name:    pacman
-- Module Name:    pacman_sim
-- Project Name:   FPGA Pac-Man (simple version)
-- Target Devices: simulation only
-- Tool versions:  Vivado 2026.1 simulator, GHDL 4.1 (--std=08)
-- Description:
--   Test bench for pacman_top (Lecture 10 "project_sim").  It:
--     * makes the 25.2 MHz pixel clock and the reset,
--     * presses start, then holds LEFT, UP, RIGHT, DOWN in turn,
--     * writes the frames listed in DUMP_FRAMES as P3 PPM pictures
--       (frame_NNN.ppm, 640x480, maxval 15) in the working directory,
--     * reports every change of the two LEDs.
--   Pixel coordinates are rebuilt from the renderer's OUTPUT syncs, so
--   the pictures are right whatever the renderer's pipeline delay is:
--     x = clocks since hsync went high - 48    (horizontal back porch)
--     y = hsync rising edges since vsync went high - 33
--                                              (vertical back porch)
--   A frame is counted at each rising edge of the output vsync that
--   follows a low pulse of at least one line (so a short glitch on the
--   renderer outputs just after reset is not taken as a new frame).
-- Dependencies:   pacman_top (and everything below it), pacman_pkg
-- Revision:
-- Revision 0.01 - File Created
-- Additional Comments:
--   PERIOD is 39.683 ns (25.2 MHz).  One frame is 800 x 525 clocks
--   = 16.67 ms, so SIM_FRAMES = 100 is about 42 million clocks; this
--   takes about 3 hours in GHDL (about 105 s per frame).  Lower
--   SIM_FRAMES and DUMP_FRAMES for a quick run.
--   The run is ended with "severity failure" (Lecture 10: "simulation
--   stops"); that message is expected and is not an error.
--   DEBOUNCE_PRESCALE = 8 so a button press passes the debouncer in a
--   few hundred clocks instead of tens of milliseconds.
--------------------------------------------------------------------------
library IEEE;
use std.textio.all;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.pacman_pkg.all;

entity pacman_sim is
end pacman_sim;

architecture arch of pacman_sim is

    constant PERIOD:     time    := 39.683 ns;  -- 25.2 MHz
    constant SIM_FRAMES: natural := 100;        -- length of the run
    type frame_list_t is array (natural range <>) of natural;
    constant DUMP_FRAMES: frame_list_t := (1, 30, 90);

    -- VGA 640x480 timing (counted from the end of the sync pulses)
    constant H_BACK:    natural := 48;    -- clocks after hsync rises
    constant V_BACK:    natural := 33;    -- lines after vsync rises
    constant H_TOTAL:   natural := 800;
    constant V_TOTAL:   natural := 525;
    constant FRAME_TIME: time    := H_TOTAL*V_TOTAL*PERIOD;

    signal clock:   std_logic := '1';
    signal reset:   std_logic := '1';
    signal dir_btn: std_logic_vector(3 downto 0) := "1111"; -- released
    signal start:   std_logic := '0';
    signal red:     std_logic_vector(3 downto 0);
    signal green:   std_logic_vector(3 downto 0);
    signal blue:    std_logic_vector(3 downto 0);
    signal hsync:   std_logic;
    signal vsync:   std_logic;
    signal led:     std_logic_vector(1 downto 0);

    signal frame:   natural := 0;   -- number of vsync rising edges

    -- dir_btn bit numbers (active low)
    constant B_UP:    natural := 3;
    constant B_DOWN:  natural := 2;
    constant B_LEFT:  natural := 1;
    constant B_RIGHT: natural := 0;

begin

    dut: pacman_top
        generic map(
            DEBOUNCE_PRESCALE => 8
        )
        port map(
            clock_i   => clock,
            reset_i   => reset,
            dir_btn_i => dir_btn,
            start_i   => start,
            red_o     => red,
            green_o   => green,
            blue_o    => blue,
            hsync_o   => hsync,
            vsync_o   => vsync,
            led_o     => led
        );

    -- Clock
    process
    begin
        clock <= '1';
        wait for PERIOD/2;
        clock <= '0';
        wait for PERIOD/2;
    end process;

    -- Reset: released between clock edges (not on an edge)
    process
    begin
        reset <= '1';
        wait for 10.3*PERIOD;
        reset <= '0';
        wait;
    end process;

    -- Buttons
    process
    begin
        wait for 2*FRAME_TIME;
        report "Pressing START";
        start <= '1';
        wait for 2000*PERIOD;
        start <= '0';

        wait for 3*FRAME_TIME;
        report "Holding LEFT";
        dir_btn(B_LEFT) <= '0';
        wait for 25*FRAME_TIME;
        dir_btn(B_LEFT) <= '1';

        report "Holding UP";
        dir_btn(B_UP) <= '0';
        wait for 20*FRAME_TIME;
        dir_btn(B_UP) <= '1';

        report "Holding RIGHT";
        dir_btn(B_RIGHT) <= '0';
        wait for 20*FRAME_TIME;
        dir_btn(B_RIGHT) <= '1';

        report "Holding DOWN";
        dir_btn(B_DOWN) <= '0';
        wait for 20*FRAME_TIME;
        dir_btn(B_DOWN) <= '1';
        wait;
    end process;

    -- End of the run (severity failure stops the simulator, L10)
    process
    begin
        wait for SIM_FRAMES*FRAME_TIME;
        report "pacman_sim: done after " & integer'image(frame) &
               " frames";
        assert false
            report "End of simulation (expected, not an error)"
            severity failure;
        wait;
    end process;

    -- LED monitor
    process(led)
    begin
        report "LEDs = " & to_string(led) & " (led0 = PLAYING, " &
               "led1 = GAME OVER or WIN) at frame " &
               integer'image(frame);
    end process;

    -- Frame dump: rebuild (x,y) from the output syncs, write PPM files
    process(clock)
        file     ofile:     text;
        variable oline:     line;
        variable hsync_d:   std_logic := '0';
        variable vsync_d:   std_logic := '0';
        variable hcount:    natural := 0;  -- clocks since hsync rose
        variable vcount:    natural := 0;  -- hsync rises since vsync rose
        variable vlow:      natural := 0;  -- clocks vsync has been low
        variable frame_n:   natural := 0;
        variable dumping:   boolean := false;
        variable x, y:      integer;

        function is_dump(n: natural) return boolean is
        begin
            for i in DUMP_FRAMES'range loop
                if (DUMP_FRAMES(i) = n) then
                    return true;
                end if;
            end loop;
            return false;
        end function;

        function val(v: std_logic_vector) return natural is
        begin
            return to_integer(unsigned(to_01(v)));  -- X/U -> 0
        end function;

        function name3(n: natural) return string is
        begin
            if (n < 10) then
                return "00" & integer'image(n);
            elsif (n < 100) then
                return "0" & integer'image(n);
            else
                return integer'image(n);
            end if;
        end function;
    begin
        if rising_edge(clock) and (reset = '0') then
            -- vsync rising edge after a real sync pulse: new frame
            if (vsync = '0') then
                vlow := vlow + 1;
            end if;
            if (vsync = '1') and (vsync_d = '0') and (vlow >= H_TOTAL) then
                if dumping then
                    file_close(ofile);   -- picture was not complete
                    dumping := false;
                end if;
                frame_n := frame_n + 1;
                frame   <= frame_n;
                vcount  := 0;
                if is_dump(frame_n) then
                    file_open(ofile, "frame_" & name3(frame_n) & ".ppm",
                              write_mode);
                    write(oline, string'("P3"));
                    writeline(ofile, oline);
                    write(oline, string'("640 480"));
                    writeline(ofile, oline);
                    write(oline, string'("15"));
                    writeline(ofile, oline);
                    dumping := true;
                    report "Writing frame_" & name3(frame_n) & ".ppm";
                end if;
            end if;

            -- hsync rising edge: next line
            if (hsync = '1') and (hsync_d = '0') then
                hcount := 0;
                vcount := vcount + 1;
            else
                hcount := hcount + 1;
            end if;

            x := hcount - H_BACK;
            y := vcount - V_BACK;
            if dumping and (x >= 0) and (x < SCREEN_W) and
               (y >= 0) and (y < SCREEN_H) then
                write(oline, val(red));
                write(oline, ' ');
                write(oline, val(green));
                write(oline, ' ');
                write(oline, val(blue));
                if (x = SCREEN_W-1) then
                    writeline(ofile, oline);    -- one text line per row
                    if (y = SCREEN_H-1) then
                        file_close(ofile);
                        dumping := false;
                    end if;
                else
                    write(oline, ' ');
                end if;
            end if;

            if (vsync = '1') then
                vlow := 0;
            end if;
            hsync_d := hsync;
            vsync_d := vsync;
        end if;
    end process;

end arch;
