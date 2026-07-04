library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;


-- Example entity
-- Created for test purposes
entity example is
generic (
    CPHA : std_logic := '1'
);
port(
    clk             : in std_logic;
    rst_n           : in std_logic;

    i_data          : in std_logic_vector(7 downto 0);
    i_data_valid    : in std_logic;
    o_data          : out std_logic_vector(7 downto 0);
    o_data_valid    : out std_logic
);
end entity;

architecture rtl of example is

    type fsm is (IDLE, S1, S2);

    signal s_s1       : std_logic; -- test signal
    signal s_sig_cnt  : unsinged(7 downto 0); -- example counter
    signal s_fsm      : fsm;

begin

    -- syncronous, rising_edge
    -- Process to increment the counter
    p_test : process(clk, rst_n) is
        variable v_var : unsigned(7 downto 0);
    begin
        if rst_n = '0' then
            s_sig_cnt   <= (others => '0');
            s_s1        <= '0';
        elsif rising_edge(clk) then
            v_var := s_sig_cnt;
            v_var := v_var + to_unsigned(1, v_var'length);

            s_sig_cnt <= v_var;
        end if;
    end process;

end architecture;