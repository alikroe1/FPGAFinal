--------------------------------------------------------------------------
-- Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
-- Engineer:       Pac-Man team, Person B (Player)
-- Create Date:    2026-12-04
-- Design Name:    pacman
-- Module Name:    btn_debounce
-- Project Name:   FPGA Pac-Man (simple version)
-- Target Devices: Digilent Cmod A7-35T (xc7a35tcpg236-1)
-- Tool versions:  Vivado 2026.1 (also checked with GHDL, --std=08)
-- Description:
--   Debounces NBTN push buttons (Lecture 3 + Lecture 7).  Per button:
--     1. 3-stage metastability shift register (L3).  Its flip-flops
--        power up and reset to the NOT-pressed level (not ACTIVE), so
--        there is no power-on glitch (L3 "Power-on glitch").
--     2. 4-bit saturation counter with hysteresis (L7 "Switch
--        Debounce Saturation Counter").  It only moves on a sample
--        enable pulse.  The debounced state goes to pressed only when
--        the counter is already at 1111, and to released only when it
--        is already at 0000.
--     3. Rising edge detector on the debounced state (L7 "Switch
--        Debounce Edge Detection", first method): one clock pulse.
--   A single prescaler (two-segment counter, L4) makes a one-clock
--   sample enable every PRESCALE clocks, shared by all buttons
--   (clock enable, not a derived clock: L3 "Starting and Stopping").
--   pressed_o is '1' when pressed, whatever the pin polarity ACTIVE.
-- Dependencies:   IEEE.std_logic_1164, IEEE.numeric_std
-- Revision:
-- Revision 0.01 - File Created
-- Additional Comments:
--   Debounce delay = 16 sample periods (counter 0 -> 15 takes 15
--   samples, the 16th sets the state) plus 3 clocks of synchronizer.
--   With PRESCALE = 25200 at 25.2 MHz: 1 kHz sampling, about 16 ms.
--------------------------------------------------------------------------
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

entity btn_debounce is
    generic(
        NBTN:     natural   := 4;      -- number of buttons
        ACTIVE:   std_logic := '0';    -- level when pressed
        PRESCALE: natural   := 25200   -- clocks per sample (1 kHz)
    );
    port(
        clock_i:   in  std_logic;
        reset_i:   in  std_logic;
        buttons_i: in  std_logic_vector(NBTN-1 downto 0); -- raw pins
        pressed_o: out std_logic_vector(NBTN-1 downto 0); -- '1'=down
        rising_o:  out std_logic_vector(NBTN-1 downto 0)  -- 1 pulse
    );
end btn_debounce;

architecture arch of btn_debounce is
    -- Level of a button that is NOT pressed (idle level of the pin)
    constant IDLE: std_logic := not ACTIVE;

    -- One 3-bit synchronizer and one 4-bit counter per button (L7 array
    -- of std_logic_vector / unsigned)
    type sync_array_t is array (0 to NBTN-1)
        of std_logic_vector(2 downto 0);
    type cnt_array_t  is array (0 to NBTN-1) of unsigned(3 downto 0);

    -- Initial values = power-on state (L3): synchronizer at idle level
    signal sync:      sync_array_t := (others => (others => IDLE));
    signal cnt:       cnt_array_t  := (others => (others => '0'));
    signal state:     std_logic_vector(NBTN-1 downto 0)
                      := (others => '0');                -- debounced
    signal state_d1:  std_logic_vector(NBTN-1 downto 0)
                      := (others => '0');                -- delayed
    signal rise:      std_logic_vector(NBTN-1 downto 0)
                      := (others => '0');                -- edge pulse

    -- Prescaler (two-segment counter, L4)
    signal pre_cnt:      natural range 0 to PRESCALE-1 := 0;
    signal pre_cnt_next: natural range 0 to PRESCALE-1;
    signal sample:       std_logic;  -- 1-clock sample enable
begin

    ----------------------------------------------------------------------
    -- Prescaler: combinational segment
    ----------------------------------------------------------------------
    process(pre_cnt)
    begin
        if (pre_cnt = PRESCALE-1) then
            pre_cnt_next <= 0;
            sample       <= '1';
        else
            pre_cnt_next <= pre_cnt+1;
            sample       <= '0';
        end if;
    end process;

    -- Prescaler: clocked segment
    process(clock_i, reset_i)
    begin
        if (reset_i = '1') then
            pre_cnt <= 0;
        elsif rising_edge(clock_i) then
            pre_cnt <= pre_cnt_next;
        end if;
    end process;

    ----------------------------------------------------------------------
    -- One synchronizer + saturation counter + edge detector per button
    ----------------------------------------------------------------------
    btn: for i in 0 to NBTN-1 generate
        process(clock_i, reset_i)
        begin
            if (reset_i = '1') then
                sync(i)     <= (others => IDLE);
                cnt(i)      <= (others => '0');
                state(i)    <= '0';
                state_d1(i) <= '0';
                rise(i)     <= '0';
            elsif rising_edge(clock_i) then
                -- Metastability shift register (L3), no logic between
                -- the stages
                sync(i) <= sync(i)(1 downto 0) & buttons_i(i);

                -- Saturation counter with hysteresis (L7), clocked by
                -- the sample enable
                if (sample = '1') then
                    if (sync(i)(2) /= ACTIVE) then   -- released level
                        if (cnt(i) /= b"0000") then
                            cnt(i) <= cnt(i)-1;
                        else
                            state(i) <= '0';         -- hysteresis
                        end if;
                    else                             -- pressed level
                        if (cnt(i) /= b"1111") then
                            cnt(i) <= cnt(i)+1;
                        else
                            state(i) <= '1';         -- hysteresis
                        end if;
                    end if;
                end if;

                -- Edge detection (L7, first method)
                state_d1(i) <= state(i);
                if (state(i) = '1') and (state_d1(i) = '0') then
                    rise(i) <= '1';
                else
                    rise(i) <= '0';
                end if;
            end if;
        end process;
    end generate;

    pressed_o <= state;
    rising_o  <= rise;

end arch;
