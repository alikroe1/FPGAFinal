
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

entity btn_debounce is
    generic(
        NBTN:     natural   := 4;      
        ACTIVE:   std_logic := '0';    
        PRESCALE: natural   := 25200   --clock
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
   -- button not pressed is not ACTIVE
    constant IDLE: std_logic := not ACTIVE;

    -- One 3-bit synchronizer and one 4-bit counter per button 
    type sync_array_t is array (0 to NBTN-1)
        of std_logic_vector(2 downto 0);
    type cnt_array_t  is array (0 to NBTN-1) of unsigned(3 downto 0);

    -- initial values = power-on state 
    signal sync:      sync_array_t := (others => (others => IDLE));
    signal cnt:       cnt_array_t  := (others => (others => '0'));
    signal state:     std_logic_vector(NBTN-1 downto 0)
                      := (others => '0');                -- debounced
    signal state_d1:  std_logic_vector(NBTN-1 downto 0)
                      := (others => '0');                -- delayed
    signal rise:      std_logic_vector(NBTN-1 downto 0)
                      := (others => '0');                -- edge pulse

    -- prescaler signals
    signal pre_cnt:      natural range 0 to PRESCALE-1 := 0;
    signal pre_cnt_next: natural range 0 to PRESCALE-1;
    signal sample:       std_logic;  
begin

   

  
    --prescale logic split into two processs
    process(clock_i, reset_i)
    begin
    if (reset_i = '1') then 
        pre_cnt<=0;
    elsif rising_edge(clock_i) then
        pre_cnt<=pre_cnt_next;
    end if;
    end process;
    
    
    process(pre_cnt)
    begin
        if pre_cnt=PRESCALE-1 then
            sample<='1';
            pre_cnt_next<=0;
        else
            sample<='0';
            pre_cnt_next<=pre_cnt+1;
        end if;
   end process;
    

    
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
                -- metastability shift register 
                sync(i) <= sync(i)(1 downto 0) & buttons_i(i);

                -- saturation counter with hysteresis 
                if (sample = '1') then
                    if (sync(i)(2) /= ACTIVE) then   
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

                -- Edge detection 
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
