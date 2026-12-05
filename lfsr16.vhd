--------------------------------------------------------------------------
-- Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
-- Engineer:       Person C (Ghosts)
-- Create Date:    2026-12-04
-- Design Name:    pacman
-- Module Name:    lfsr16
-- Project Name:   FPGA Pac-Man (simple version)
-- Target Devices: Digilent Cmod A7-35T (xc7a35tcpg236-1)
-- Tool versions:  Vivado 2026.1 (also checked with GHDL, --std=08)
-- Description:
--   16-bit Fibonacci linear feedback shift register with XOR feedback
--   (Lecture 9).  Taps 16,15,13,4 from the lecture's maximal-length
--   table, so the sequence visits all 65535 nonzero values before it
--   repeats.  Tap n is register bit n-1.  The register shifts left by
--   one and the XOR of the taps enters at bit 0, the same style as
--   the lecture's 18-bit example: lfsr(16 downto 0)&(lfsr(17) xor ..).
--   It advances one step on each clock edge with enable_i='1'.
-- Dependencies:   IEEE.std_logic_1164, IEEE.numeric_std
-- Revision:
-- Revision 0.01 - File Created
-- Additional Comments:
--   SEED must not be zero: with XOR feedback the all-zeros state
--   locks up (Lecture 9: "Don't start with all zeros!").
--------------------------------------------------------------------------
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

entity lfsr16 is
    generic(
        SEED: std_logic_vector(15 downto 0) := x"ACE1" -- not zero!
    );
    port(
        clock_i:  in  std_logic;                      -- system clock
        reset_i:  in  std_logic;                      -- async, loads SEED
        enable_i: in  std_logic;                      -- '1' = step
        value_o:  out std_logic_vector(15 downto 0)   -- register value
    );
end lfsr16;

architecture arch of lfsr16 is
    signal lfsr:     unsigned(15 downto 0)   -- the shift register
                     := unsigned(SEED);      -- power-on value (L3)
    signal feedback: std_logic;              -- XOR of the four taps
begin

    -- Taps 16,15,13,4 -> bits 15,14,12,3
    feedback <= lfsr(15) xor lfsr(14) xor lfsr(12) xor lfsr(3);

    process(clock_i, reset_i)
    begin
        if (reset_i = '1') then
            lfsr <= unsigned(SEED);
        elsif rising_edge(clock_i) then
            if (enable_i = '1') then
                lfsr <= lfsr(14 downto 0) & feedback;
            end if;
        end if;
    end process;

    value_o <= std_logic_vector(lfsr);

end arch;
