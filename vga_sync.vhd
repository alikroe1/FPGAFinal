--------------------------------------------------------------------------
-- Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
-- Engineer:       Person A (Video)
-- Create Date:    2026-12-04
-- Design Name:    pacman
-- Module Name:    vga_sync
-- Project Name:   FPGA Pac-Man (simple version)
-- Target Devices: Digilent Cmod A7-35T (xc7a35tcpg236-1)
-- Tool versions:  Vivado 2026.1 (also checked with GHDL, --std=08)
-- Description:
--   VGA 640x480 at 60 Hz timing generator for a 25.2 MHz pixel clock.
--   Two nested counters (Lecture 5): the horizontal counter runs
--   0..799 and, each time it wraps, the vertical counter steps 0..524.
--     horizontal: 640 visible, 16 front porch, 96 sync, 48 back porch
--     vertical:   480 visible, 10 front porch,  2 sync, 33 back porch
--   Both sync pulses are active low.
--   ALIGNMENT: every output is a flip-flop.  The "next" counter values
--   are computed first (two-segment style, Lecture 4) and the sync,
--   video_on and frame_tick flip-flops are loaded from those same
--   next values.  So in any clock cycle pixel_x_o/pixel_y_o, hsync_o,
--   vsync_o, video_on_o and frame_tick_o all describe the SAME pixel.
-- Dependencies:   IEEE.std_logic_1164, IEEE.numeric_std
-- Revision:
-- Revision 0.01 - File Created
-- Additional Comments:
--   frame_tick_o is a one-clock pulse at (x,y) = (0,480), the first
--   clock of vertical blanking.
--------------------------------------------------------------------------
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

entity vga_sync is
    port(
        clock_i:      in  std_logic;  -- 25.2 MHz pixel clock
        reset_i:      in  std_logic;  -- asynchronous, active high
        hsync_o:      out std_logic;  -- active low
        vsync_o:      out std_logic;  -- active low
        video_on_o:   out std_logic;  -- '1' inside 640x480
        pixel_x_o:    out std_logic_vector(9 downto 0); -- 0..799
        pixel_y_o:    out std_logic_vector(9 downto 0); -- 0..524
        frame_tick_o: out std_logic   -- 1 clock pulse at (0,480)
    );
end vga_sync;

architecture arch of vga_sync is

    -- Horizontal timing (pixels)
    constant H_VISIBLE: natural := 640;
    constant H_FRONT:   natural := 16;
    constant H_SYNC:    natural := 96;
    constant H_BACK:    natural := 48;
    constant H_TOTAL:   natural := H_VISIBLE+H_FRONT+H_SYNC+H_BACK; -- 800
    constant HS_BEGIN:  natural := H_VISIBLE+H_FRONT;               -- 656
    constant HS_END:    natural := HS_BEGIN+H_SYNC-1;               -- 751

    -- Vertical timing (lines)
    constant V_VISIBLE: natural := 480;
    constant V_FRONT:   natural := 10;
    constant V_SYNC:    natural := 2;
    constant V_BACK:    natural := 33;
    constant V_TOTAL:   natural := V_VISIBLE+V_FRONT+V_SYNC+V_BACK; -- 525
    constant VS_BEGIN:  natural := V_VISIBLE+V_FRONT;               -- 490
    constant VS_END:    natural := VS_BEGIN+V_SYNC-1;               -- 491

    -- Counters (flip-flops) and their next values
    signal h_count:      unsigned(9 downto 0) := (others => '0');
    signal v_count:      unsigned(9 downto 0) := (others => '0');
    signal h_next:       unsigned(9 downto 0);
    signal v_next:       unsigned(9 downto 0);

    -- Registered outputs
    signal hsync_reg:    std_logic;
    signal vsync_reg:    std_logic;
    signal video_on_reg: std_logic;
    signal tick_reg:     std_logic;

begin

    -- Combinational segment: nested counters, next values
    process(h_count, v_count)
    begin
        if (h_count = H_TOTAL-1) then
            h_next <= (others => '0');
            if (v_count = V_TOTAL-1) then
                v_next <= (others => '0');
            else
                v_next <= v_count+1;
            end if;
        else
            h_next <= h_count+1;
            v_next <= v_count;
        end if;
    end process;

    -- Clocked segment: counters and outputs, all loaded from the
    -- same next values so they stay aligned.
    process(clock_i, reset_i)
    begin
        if (reset_i = '1') then
            h_count      <= (others => '0');
            v_count      <= (others => '0');
            hsync_reg    <= '1';
            vsync_reg    <= '1';
            video_on_reg <= '1';     -- (0,0) is a visible pixel
            tick_reg     <= '0';
        elsif rising_edge(clock_i) then
            h_count <= h_next;
            v_count <= v_next;

            if (h_next >= HS_BEGIN) and (h_next <= HS_END) then
                hsync_reg <= '0';
            else
                hsync_reg <= '1';
            end if;

            if (v_next >= VS_BEGIN) and (v_next <= VS_END) then
                vsync_reg <= '0';
            else
                vsync_reg <= '1';
            end if;

            if (h_next < H_VISIBLE) and (v_next < V_VISIBLE) then
                video_on_reg <= '1';
            else
                video_on_reg <= '0';
            end if;

            if (h_next = 0) and (v_next = V_VISIBLE) then
                tick_reg <= '1';
            else
                tick_reg <= '0';
            end if;
        end if;
    end process;

    -- Output ports
    pixel_x_o    <= std_logic_vector(h_count);
    pixel_y_o    <= std_logic_vector(v_count);
    hsync_o      <= hsync_reg;
    vsync_o      <= vsync_reg;
    video_on_o   <= video_on_reg;
    frame_tick_o <= tick_reg;

end arch;
