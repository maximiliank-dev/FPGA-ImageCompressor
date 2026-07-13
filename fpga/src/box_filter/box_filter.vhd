library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity box_filter is
    generic (
        DATA_BYTES : positive := 8;  -- n
        DEST_BYTES : positive := 1;  -- d
        USER_BYTES : positive := 1;   -- u
        g_sliding_window_height : Natural := 2;
        g_sliding_window_width: Natural := 2
    );
    port (        
        -- registers
        i_image_width : std_logic_vector(15 downto 0);
        i_image_height : std_logic_vector(15 downto 0);
        
        -- AXI Stream
        ACLK    : in  std_logic;
        ARESETn : in  std_logic;
        TVALID  : in  std_logic;
        TREADY  : out std_logic;
        TDATA   : in  std_logic_vector(8*DATA_BYTES-1 downto 0);
        TLAST   : in  std_logic;
        TID     : in  std_logic_vector(8*DATA_BYTES-1 downto 0);
        TUSER   : in  std_logic_vector(8*USER_BYTES-1 downto 0)
    );
end entity box_filter;

architecture rtl of box_filter is

    constant stencil_size : Natural := 3;

    subtype st_element is std_logic_vector(8*DATA_BYTES-1 downto 0);
    type t_ram_window is array (Natural range <>, Natural range <>) of st_element;

    subtype st_stencil_index is unsigned(7 downto 0);

    signal s_ram : t_ram_window(0 to g_sliding_window_width-1, 0 to g_sliding_window_height-1);

    signal s_window_ready : std_logic;
    
    
    signal s_compute_result : st_element;


    function stecil1(i : in st_stencil_index; j : in st_stencil_index;
        s_ram : in t_ram_window(0 to g_sliding_window_width-1, 0 to g_sliding_window_height-1)) return st_element is
    begin 
        return s_ram(to_integer(i), to_integer(j));
    end function;

begin

    assert g_sliding_window_height > 2 report "Error: sliding window must be larger than 2";


    TREADY <= '1';

    b_axi_client : block
        signal s_img_cnt_width : unsigned(15 downto 0);
        signal s_img_cnt_height : unsigned(15 downto 0);

    begin
        p_s_ram : PROCESS(ACLK, ARESETn) IS 
        BEGIN
            if ARESETn = '0' then
                s_img_cnt_width <= to_unsigned(0, s_img_cnt_width'length);
                s_img_cnt_height <= to_unsigned(0, s_img_cnt_height'length);

            elsif rising_edge(ACLK) then
                if TVALID = '1' THEN
                    s_ram(to_integer(s_img_cnt_width), to_integer(s_img_cnt_height)) <= TDATA;

                    -- if all image row pixels were received
                    if (s_img_cnt_width+1) = unsigned(i_image_width) then
                        s_img_cnt_width <= to_unsigned(1, s_img_cnt_width'length);
                        s_img_cnt_height <= s_img_cnt_height + 1;
                    end if;

                    -- if all image line pixels were received
                    if (s_img_cnt_height+1) = unsigned(s_img_cnt_height) then
                        s_img_cnt_height <= to_unsigned(0, s_img_cnt_height'length);

                    end if;

                end if;
            end if;
        END PROCESS;

        p_set_height : process(ACLK, ARESETn) is
        begin
            if ARESETn = '0' then
                s_window_ready <= '0';
            elsif rising_edge(ACLK) then
                if (s_img_cnt_height+1) = 2 then
                    s_window_ready <= '1';
                elsif (s_img_cnt_height+1) = unsigned(s_img_cnt_height) then
                    s_window_ready <= '0';
                end if;
            end if;
        end process;



    end block;

    b_compute : block
    begin
        p_compute_filter : process(ACLK, ARESETn) is
        begin 
            if ARESETn = '0' then
                s_compute_result <= (others => '0');
            elsif rising_edge(ACLK) then

            end if;
        end process;
    end block;
    

end architecture;