library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

entity vga_sync is
    port(
        clock_i:      in  std_logic;
        reset_i:      in  std_logic;
        hsync_o:      out std_logic;
        vsync_o:      out std_logic;
        video_on_o:   out std_logic;
        pixel_x_o:    out std_logic_vector(9 downto 0);
        pixel_y_o:    out std_logic_vector(9 downto 0);
        frame_tick_o: out std_logic
    );
end vga_sync;

architecture arch of vga_sync is

    constant H_VISIBLE: natural := 640;
    constant H_FRONT:   natural := 16;
    constant H_SYNC:    natural := 96;
    constant H_BACK:    natural := 48;
    constant H_TOTAL:   natural := H_VISIBLE+H_FRONT+H_SYNC+H_BACK;
    constant HS_BEGIN:  natural := H_VISIBLE+H_FRONT;
    constant HS_END:    natural := HS_BEGIN+H_SYNC-1;

    constant V_VISIBLE: natural := 480;
    constant V_FRONT:   natural := 10;
    constant V_SYNC:    natural := 2;
    constant V_BACK:    natural := 33;
    constant V_TOTAL:   natural := V_VISIBLE+V_FRONT+V_SYNC+V_BACK;
    constant VS_BEGIN:  natural := V_VISIBLE+V_FRONT;
    constant VS_END:    natural := VS_BEGIN+V_SYNC-1;

    signal h_count:      unsigned(9 downto 0) := (others => '0');
    signal v_count:      unsigned(9 downto 0) := (others => '0');
    signal h_next:       unsigned(9 downto 0);
    signal v_next:       unsigned(9 downto 0);

    signal hsync_reg:    std_logic;
    signal vsync_reg:    std_logic;
    signal video_on_reg: std_logic;
    signal tick_reg:     std_logic;

begin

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

    process(clock_i, reset_i)
    begin
        if (reset_i = '1') then
            h_count      <= (others => '0');
            v_count      <= (others => '0');
            hsync_reg    <= '1';
            vsync_reg    <= '1';
            video_on_reg <= '1';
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

    pixel_x_o    <= std_logic_vector(h_count);
    pixel_y_o    <= std_logic_vector(v_count);
    hsync_o      <= hsync_reg;
    vsync_o      <= vsync_reg;
    video_on_o   <= video_on_reg;
    frame_tick_o <= tick_reg;

end arch;