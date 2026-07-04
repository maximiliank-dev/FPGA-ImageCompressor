library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;



entity spi_client is
generic (
    CPHA : std_logic := '1'
);
port(
    clk : in std_logic;
    rst_n : in std_logic;
    sclk : in std_logic;
    mosi : in std_logic;
    miso : out std_logic;
    cs : in std_logic;

    i_data : in std_logic_vector(7 downto 0);
    i_data_valid : in std_logic;
    o_data : out std_logic_vector(7 downto 0);
    o_data_valid : out std_logic
);
end entity;


architecture rtl of spi_client is


    constant c_data_length : integer := 8;
    constant c_data_cnt_length : integer := integer(CEIL(LOG2(REAL(c_data_length))));

    signal s_shift_register_out : STD_LOGIC_VECTOR(c_data_length downto 0);
    signal s_shift_register : STD_LOGIC_VECTOR(c_data_length-1 downto 0);
    signal s_shift_data_cnt : UNSIGNED(c_data_cnt_length-1 downto 0);

    signal sclk_sync    : STD_LOGIC_VECTOR(2 downto 0);
    signal cs_sync    : STD_LOGIC_VECTOR(1 downto 0);


    -- use the 2nd and 3rd sync signal to avoid metastability
    impure function rising_sclk return boolean is
    begin
        return sclk_sync(1) = '1' and sclk_sync(2) = '0';
    end function;

    impure function falling_sclk return boolean is
    begin
        return sclk_sync(1) = '0' and sclk_sync(2) = '1';
    end function;

begin

    p_sync : process(rst_n, clk) is
    begin
        if rst_n = '0' then
            sclk_sync <= (others => '0');
            cs_sync <= (others => '0');
        elsif rising_edge(clk) then
            sclk_sync <= sclk_sync(1 downto 0) & sclk;
            cs_sync <= cs_sync(0) & cs; 
        end if;
    end process;


    p_shift_in : process(rst_n, clk) is 
    begin
        if rst_n = '0' then
            s_shift_register <= (OTHERS => '0');
            s_shift_data_cnt <= to_unsigned(0, s_shift_data_cnt'length);
            o_data_valid <= '0';
            o_data <= (others => '0');
        elsif rising_edge(clk) then
            o_data_valid <= '0';
            if cs_sync(1) = '0' and
                ((rising_sclk and CPHA = '0') or 
                (falling_sclk and CPHA = '1')) then
                s_shift_register <= s_shift_register(s_shift_register'HIGH-1 downto 0) & mosi;

                --data cnt
                s_shift_data_cnt <= s_shift_data_cnt + 1;
                if(s_shift_data_cnt = to_unsigned(c_data_length-1, s_shift_data_cnt'length))  then
                    s_shift_data_cnt <= to_unsigned(0, s_shift_data_cnt'length);
                    o_data <= s_shift_register(s_shift_register'HIGH-1 downto 0) & mosi;
                    o_data_valid <= '1';
                end if;
            end if;
        end if;
    end process;

    p_shift_out : process(rst_n, clk) is 
    begin
        if rst_n = '0' then
            s_shift_register_out <= (OTHERS => '0');
        elsif rising_edge(clk) then
            if i_data_valid = '1'  then
                s_shift_register_out <= i_data(i_data'high) & i_data;
            elsif cs_sync(1) = '0' and
                ((falling_sclk and CPHA = '0') or
                (rising_sclk and CPHA = '1')) then
                s_shift_register_out <= s_shift_register_out(s_shift_register_out'HIGH-1 downto 0) & '1';
            end if;
        end if;
    end process;

    miso <= s_shift_register_out(s_shift_register_out'HIGH);
    

end architecture;
