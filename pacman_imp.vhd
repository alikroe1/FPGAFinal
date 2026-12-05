--------------------------------------------------------------------------
-- Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
-- Engineer:       Person D (game logic and integration)
-- Create Date:    2026-12-04
-- Design Name:    pacman
-- Module Name:    pacman_imp
-- Project Name:   FPGA Pac-Man (simple version)
-- Target Devices: Digilent Cmod A7-35T (xc7a35tcpg236-1)
-- Tool versions:  Vivado 2026.1
-- Description:
--   Board-level top (Lecture 10 "project_imp").  Only synthesized,
--   never simulated.  It contains:
--     * MMCME2_BASE: 12 MHz -> 25.2 MHz pixel clock
--         Fvco = 12 MHz * 63.0 / 1 = 756 MHz  (600..1200 MHz, OK)
--         Fout = 756 MHz / 30.0     = 25.2 MHz (VGA 25.175 MHz +0.1%)
--       CLKFBOUT is wired to CLKFBIN (Lecture 6).
--     * BUFG on CLKOUT0 so the pixel clock uses a global clock net.
--     * Reset synchronizer (Lecture 3, "clever way"): three flip-flops
--       on the pixel clock, set asynchronously while BTN0 is pressed
--       or the MMCM is not locked, released synchronously.
--     * pacman_top (all game logic).
--     * The course VGA Pmod has a 2-bit DAC per color (VGA mini-lab
--       handout), so only the top 2 bits of each 4-bit color from the
--       renderer go to the pins.
-- Dependencies:   UNISIM (MMCME2_BASE, BUFG), pacman_pkg, pacman_top
-- Revision:
-- Revision 0.02 - 2-bit color outputs for the course VGA Pmod
-- Revision 0.01 - File Created
-- Additional Comments:
--   Pins: see pacman.xdc.  btn_i(0) = BTN0 = reset, btn_i(1) = BTN1 =
--   start (both active high, on the board).  dir_btn_i = external
--   buttons to GND with pull-ups: 3 = up, 2 = down, 1 = left, 0 = right.
--------------------------------------------------------------------------
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
library UNISIM;
use UNISIM.vcomponents.all;
use work.pacman_pkg.all;

entity pacman_imp is
    port(
        sysclk_i:    in  std_logic;                     -- 12 MHz, L17
        btn_i:       in  std_logic_vector(1 downto 0);  -- 0 reset,
                                                        -- 1 start
        dir_btn_i:   in  std_logic_vector(3 downto 0);  -- U,D,L,R
                                                        -- active low
        vga_red_o:   out std_logic_vector(1 downto 0);
        vga_green_o: out std_logic_vector(1 downto 0);
        vga_blue_o:  out std_logic_vector(1 downto 0);
        vga_hsync_o: out std_logic;
        vga_vsync_o: out std_logic;
        led_o:       out std_logic_vector(1 downto 0)
    );
end pacman_imp;

architecture arch of pacman_imp is

    signal clkfb:       std_logic;  -- MMCM feedback
    signal clk_mmcm:    std_logic;  -- MMCM CLKOUT0 (before BUFG)
    signal pixel_clock: std_logic;  -- 25.2 MHz, global clock net
    signal locked:      std_logic;

    signal reset_ext:   std_logic;  -- asynchronous reset request
    signal reset_d1:    std_logic := '1';
    signal reset_d2:    std_logic := '1';
    signal reset_d3:    std_logic := '1';  -- synchronized reset

    signal red4:        std_logic_vector(3 downto 0);  -- renderer colors
    signal green4:      std_logic_vector(3 downto 0);
    signal blue4:       std_logic_vector(3 downto 0);

begin

    ----------------------------------------------------------------------
    -- Clock: 12 MHz -> 25.2 MHz (Lecture 6, MMCME2_BASE)
    ----------------------------------------------------------------------
    u_mmcm: MMCME2_BASE
        generic map(
            CLKIN1_PERIOD    => 83.333,  -- 12 MHz input, in ns
            DIVCLK_DIVIDE    => 1,       -- D
            CLKFBOUT_MULT_F  => 63.0,    -- M  -> Fvco = 756 MHz
            CLKOUT0_DIVIDE_F => 30.0     -- O  -> 25.2 MHz
        )
        port map(
            CLKIN1    => sysclk_i,
            CLKFBIN   => clkfb,
            CLKFBOUT  => clkfb,
            CLKFBOUTB => open,
            CLKOUT0   => clk_mmcm,
            CLKOUT0B  => open,
            CLKOUT1   => open,
            CLKOUT1B  => open,
            CLKOUT2   => open,
            CLKOUT2B  => open,
            CLKOUT3   => open,
            CLKOUT3B  => open,
            CLKOUT4   => open,
            CLKOUT5   => open,
            CLKOUT6   => open,
            LOCKED    => locked,
            PWRDWN    => '0',
            RST       => '0'
        );

    u_bufg: BUFG
        port map(
            I => clk_mmcm,
            O => pixel_clock
        );

    ----------------------------------------------------------------------
    -- Reset synchronizer (Lecture 3): asynchronous assertion,
    -- synchronous de-assertion.  '0' is shifted in after the request
    -- goes away, so the reset ends 3 pixel clocks later, on a clock edge.
    ----------------------------------------------------------------------
    reset_ext <= '1' when (btn_i(0) = '1') or (locked = '0') else '0';

    process(pixel_clock, reset_ext)
    begin
        if (reset_ext = '1') then
            reset_d1 <= '1';
            reset_d2 <= '1';
            reset_d3 <= '1';
        elsif rising_edge(pixel_clock) then
            reset_d1 <= '0';
            reset_d2 <= reset_d1;
            reset_d3 <= reset_d2;
        end if;
    end process;

    ----------------------------------------------------------------------
    -- The game
    ----------------------------------------------------------------------
    u_top: pacman_top
        generic map(
            DEBOUNCE_PRESCALE => 25200   -- 1 kHz button sampling
        )
        port map(
            clock_i   => pixel_clock,
            reset_i   => reset_d3,
            dir_btn_i => dir_btn_i,
            start_i   => btn_i(1),
            red_o     => red4,
            green_o   => green4,
            blue_o    => blue4,
            hsync_o   => vga_hsync_o,
            vsync_o   => vga_vsync_o,
            led_o     => led_o
        );

    -- 2-bit DAC on the course VGA Pmod: keep the 2 most significant bits
    vga_red_o   <= red4(3 downto 2);
    vga_green_o <= green4(3 downto 2);
    vga_blue_o  <= blue4(3 downto 2);

end arch;
