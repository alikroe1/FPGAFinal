--------------------------------------------------------------------------
-- Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
-- Engineer:       Person A (Video)
-- Create Date:    2026-12-04
-- Design Name:    pacman
-- Module Name:    vga_sync_sim
-- Project Name:   FPGA Pac-Man (simple version)
-- Target Devices: simulation only
-- Tool versions:  GHDL 4.1 (--std=08), Vivado 2026.1 simulator
-- Description:
--   Test bench for vga_sync.  Runs a little more than two frames and
--   checks with assertions:
--     * pixel_x/pixel_y follow a reference model (0..799, 0..524),
--     * every line is 800 clocks and every frame is 525 lines,
--     * hsync is low exactly for x = 656..751 (96 clocks),
--     * vsync is low exactly for lines 490..491,
--     * video_on is '1' exactly for x < 640 and y < 480,
--     * frame_tick is '1' once per frame, at (0,480).
--   All outputs are sampled on the falling clock edge, half a period
--   after they change, so they must describe the same pixel.
-- Dependencies:   vga_sync
-- Revision:
-- Revision 0.01 - File Created
-- Additional Comments:
--   Prints "vga_sync_sim: PASS" at the end if no assertion failed.
--------------------------------------------------------------------------
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.pacman_pkg.all;

entity vga_sync_sim is
end vga_sync_sim;

architecture arch of vga_sync_sim is

    constant PERIOD:   time    := 39.683 ns;  -- 25.2 MHz
    constant N_FRAMES: natural := 2;

    signal clock:      std_logic := '0';
    signal reset:      std_logic := '1';
    signal hsync:      std_logic;
    signal vsync:      std_logic;
    signal video_on:   std_logic;
    signal pixel_x:    std_logic_vector(9 downto 0);
    signal pixel_y:    std_logic_vector(9 downto 0);
    signal frame_tick: std_logic;
    signal done:       boolean := false;

begin

    uut: vga_sync
        port map(
            clock_i      => clock,
            reset_i      => reset,
            hsync_o      => hsync,
            vsync_o      => vsync,
            video_on_o   => video_on,
            pixel_x_o    => pixel_x,
            pixel_y_o    => pixel_y,
            frame_tick_o => frame_tick
        );

    -- Clock process (stops when the check is done)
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

    -- Checker
    process
        variable ex, ey:        natural := 0;  -- reference beam position
        variable x, y:          natural;
        variable clocks_line:   natural := 0;  -- clocks since x=0
        variable lines_frame:   natural := 0;  -- lines since y=0
        variable hs_low:        natural := 0;  -- length of hsync pulse
        variable vs_low_lines:  natural := 0;  -- lines with vsync low
        variable ticks:         natural := 0;
        variable lines_total:   natural := 0;
        variable errors:        natural := 0;
        variable exp_vid:       std_logic;
    begin
        wait until reset = '0';
        -- First falling edge after reset: beam must be at (0,0)
        wait until clock = '0';
        loop
            x := to_integer(unsigned(pixel_x));
            y := to_integer(unsigned(pixel_y));

            -- position follows the reference model
            if (x /= ex) or (y /= ey) then
                errors := errors+1;
                report "position (" & integer'image(x) & ","
                    & integer'image(y) & ") expected ("
                    & integer'image(ex) & "," & integer'image(ey) & ")"
                    severity error;
            end if;

            -- hsync low exactly for 656..751
            if ((ex >= 656 and ex <= 751) and hsync /= '0') or
               ((ex < 656 or ex > 751) and hsync /= '1') then
                errors := errors+1;
                report "hsync wrong at x=" & integer'image(ex)
                    severity error;
            end if;

            -- vsync low exactly for lines 490..491
            if ((ey = 490 or ey = 491) and vsync /= '0') or
               ((ey /= 490 and ey /= 491) and vsync /= '1') then
                errors := errors+1;
                report "vsync wrong at y=" & integer'image(ey)
                    severity error;
            end if;

            -- video_on
            if (ex < 640) and (ey < 480) then
                exp_vid := '1';
            else
                exp_vid := '0';
            end if;
            if (video_on /= exp_vid) then
                errors := errors+1;
                report "video_on wrong at (" & integer'image(ex) & ","
                    & integer'image(ey) & ")" severity error;
            end if;

            -- frame_tick only at (0,480)
            if (frame_tick = '1') then
                ticks := ticks+1;
                if (ex /= 0) or (ey /= 480) then
                    errors := errors+1;
                    report "frame_tick at wrong place" severity error;
                end if;
            elsif (ex = 0) and (ey = 480) then
                errors := errors+1;
                report "frame_tick missing at (0,480)" severity error;
            end if;

            -- hsync pulse width, measured independently
            if (hsync = '0') then
                hs_low := hs_low+1;
            elsif (hs_low /= 0) then
                assert hs_low = 96
                    report "hsync pulse was " & integer'image(hs_low)
                        & " clocks" severity error;
                if (hs_low /= 96) then
                    errors := errors+1;
                end if;
                hs_low := 0;
            end if;

            -- line length and lines per frame, measured on x wrap
            clocks_line := clocks_line+1;
            if (ex = 799) then
                assert clocks_line = 800
                    report "line was " & integer'image(clocks_line)
                        & " clocks" severity error;
                if (clocks_line /= 800) then
                    errors := errors+1;
                end if;
                clocks_line := 0;
                lines_frame := lines_frame+1;
                lines_total := lines_total+1;
                if (vsync = '0') then
                    vs_low_lines := vs_low_lines+1;
                end if;
                if (ey = 524) then
                    assert lines_frame = 525
                        report "frame was " & integer'image(lines_frame)
                            & " lines" severity error;
                    assert vs_low_lines = 2
                        report "vsync low for "
                            & integer'image(vs_low_lines) & " lines"
                        severity error;
                    if (lines_frame /= 525) or (vs_low_lines /= 2) then
                        errors := errors+1;
                    end if;
                    lines_frame := 0;
                    vs_low_lines := 0;
                end if;
            end if;

            -- advance the reference model (nested counters)
            if (ex = 799) then
                ex := 0;
                if (ey = 524) then
                    ey := 0;
                else
                    ey := ey+1;
                end if;
            else
                ex := ex+1;
            end if;

            -- stop after N_FRAMES full frames plus a few lines
            exit when lines_total = N_FRAMES*525+5;
            wait until clock = '0';
        end loop;

        assert ticks = N_FRAMES
            report "frame_tick count " & integer'image(ticks)
            severity error;
        if (ticks /= N_FRAMES) then
            errors := errors+1;
        end if;

        if (errors = 0) then
            report "vga_sync_sim: PASS (" & integer'image(lines_total)
                & " lines, " & integer'image(ticks) & " frame ticks)"
                severity note;
        else
            report "vga_sync_sim: FAIL, " & integer'image(errors)
                & " errors" severity failure;
        end if;
        done <= true;
        wait;
    end process;

end arch;
