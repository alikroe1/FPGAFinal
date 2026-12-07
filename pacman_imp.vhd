library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
library UNISIM;
use UNISIM.vcomponents.all;
use work.pacman_pkg.all;

entity pacman_imp is
    port(
        sysclk_i:    in  std_logic;                     
        btn_i:       in  std_logic_vector(1 downto 0); 
                                                        
        dir_btn_i:   in  std_logic_vector(3 downto 0); 
                                                        
        vga_red_o:   out std_logic_vector(1 downto 0);
        vga_green_o: out std_logic_vector(1 downto 0);
        vga_blue_o:  out std_logic_vector(1 downto 0);
        vga_hsync_o: out std_logic;
        vga_vsync_o: out std_logic;
        led_o:       out std_logic_vector(1 downto 0)
    );
end pacman_imp;

architecture arch of pacman_imp is

    signal clkfb:       std_logic;  
    signal clk_mmcm:    std_logic;  
    signal pixel_clock: std_logic;  
    signal locked:      std_logic;

    signal reset_ext:   std_logic;  
    signal reset_d1:    std_logic := '1';
    signal reset_d2:    std_logic := '1';
    signal reset_d3:    std_logic := '1';  

    signal red4:        std_logic_vector(3 downto 0); 
    signal green4:      std_logic_vector(3 downto 0);
    signal blue4:       std_logic_vector(3 downto 0);

begin
    u_mmcm: MMCME2_BASE
        generic map(
            CLKIN1_PERIOD    => 83.333,  
            DIVCLK_DIVIDE    => 1,      
            CLKFBOUT_MULT_F  => 63.0,   
            CLKOUT0_DIVIDE_F => 30.0    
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

    u_top: pacman_top
        generic map(
            DEBOUNCE_PRESCALE => 25200    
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


    vga_red_o   <= red4(3 downto 2);
    vga_green_o <= green4(3 downto 2);
    vga_blue_o  <= blue4(3 downto 2);

end arch;
