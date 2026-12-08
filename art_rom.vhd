--------------------------------------------------------------------------
-- Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
-- Engineer:       Pac-Man team, Person A (Video)
-- Create Date:    2026-12-08
-- Design Name:    pacman
-- Module Name:    art_rom
-- Project Name:   FPGA Pac-Man
-- Target Devices: Digilent Cmod A7-35T (xc7a35tcpg236-1)
-- Tool versions:  Vivado 2025.1
-- Description:
--   One full-screen picture from art_pkg as a ROM of 2-bit words
--   (Lecture 7: array of std_logic_vector; Lecture 11 templates).
--   USE_BRAM = false: distributed ROM, unregistered read into LUTs,
--   then a pipeline register.  rom_style "distributed" keeps Vivado
--   from moving that register into the ROM and making it block RAM
--   (Lecture 11: "a registered output turns distributed RAM into
--   block RAM").
--   USE_BRAM = true: block ROM with a synchronous (registered) read
--   (Lecture 6 / 11 block RAM template).
--   Either way data_o is the word at addr_i one clock later.
-- Dependencies:   art_pkg
-- Revision:
-- Revision 0.01 - File Created
-- Additional Comments:
--   addr_i = row*ART_W+col and must be below ART_W*ART_H.  The ROM
--   process only reads ROM(addr); address arithmetic is done outside
--   (Lecture 11 pitfall).
--------------------------------------------------------------------------
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.art_pkg.all;

entity art_rom is
    generic(
        IMAGE:    natural := 0;      -- 0 title, 1 win, 2 game over
        USE_BRAM: boolean := false   -- true = block RAM
    );
    port(
        clock_i: in  std_logic;
        addr_i:  in  std_logic_vector(16 downto 0);
        data_o:  out std_logic_vector(1 downto 0)
    );
end art_rom;

architecture arch of art_rom is
    type rom_t is array (0 to ART_W*ART_H-1)
        of std_logic_vector(1 downto 0);

    function unpack(rows: art_rows_t) return rom_t is
        variable ret: rom_t;
    begin
        for r in 0 to ART_H-1 loop
            for c in 0 to ART_W-1 loop
                ret(r*ART_W+c) := rows(r)(2*c+1 downto 2*c);
            end loop;
        end loop;
        return ret;
    end unpack;

    constant ROM: rom_t := unpack(ART_ROWS(IMAGE));
begin

    g_bram: if USE_BRAM generate
        signal q: std_logic_vector(1 downto 0) := "00";
        attribute rom_style: string;
        attribute rom_style of q: signal is "block";
    begin
        process(clock_i)
        begin
            if rising_edge(clock_i) then
                q <= ROM(to_integer(unsigned(addr_i)));
            end if;
        end process;
        data_o <= q;
    end generate;

    g_lut: if not USE_BRAM generate
        signal rd: std_logic_vector(1 downto 0);
        signal q:  std_logic_vector(1 downto 0) := "00";
        attribute rom_style: string;
        attribute rom_style of rd: signal is "distributed";
    begin
        rd <= ROM(to_integer(unsigned(addr_i)));   -- unregistered read
        process(clock_i)
        begin
            if rising_edge(clock_i) then
                q <= rd;
            end if;
        end process;
        data_o <= q;
    end generate;

end arch;
