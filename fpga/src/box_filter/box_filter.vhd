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
        TUSER   : in  std_logic_vector(8*USER_BYTES-1 downto 0);
        
        -- AXI Stream out
        TVALID_master  : out  std_logic;
        TREADY_master  : in   std_logic;
        TDATA_master   : out  std_logic_vector(8*DATA_BYTES-1 downto 0);
        TLAST_master   : out  std_logic;
        TID_master     : out  std_logic_vector(8*DATA_BYTES-1 downto 0);
        TUSER_master   : out  std_logic_vector(8*USER_BYTES-1 downto 0)
    );
end entity box_filter;

architecture rtl of box_filter is

    constant stencil_size : Natural := 3;
    constant c_cnt_length : Natural := 8;

    subtype st_element is std_logic_vector(8*DATA_BYTES-1 downto 0);
    type t_ram_window is array (Natural range <>, Natural range <>) of st_element;

    subtype st_stencil_index is unsigned(c_cnt_length-1 downto 0);

    signal s_ram : t_ram_window(0 to g_sliding_window_width-1, 0 to g_sliding_window_height-1);

    signal s_window_ready : std_logic;
    signal s_axi_sof : std_logic;
    signal s_axi_eol : std_logic;
    
    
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
        signal s_row_cnt : st_stencil_index;
        signal s_col_cnt : st_stencil_index;

        signal s_result_valid : STD_LOGIC;
        signal eol : STD_LOGIC;
    begin
        p_compute_filter : process(ACLK, ARESETn) is
        begin 
            if ARESETn = '0' then
                s_compute_result <= (others => '0');
                s_result_valid <= '0';
                eol <= '0';

                s_row_cnt <= TO_UNSIGNED(0, s_row_cnt'length);
                s_col_cnt <= TO_UNSIGNED(0, s_col_cnt'length);
            elsif rising_edge(ACLK) then
                if s_window_ready = '1' then
                    s_col_cnt <= s_col_cnt + 1;

                    s_compute_result <= stecil1(s_row_cnt, s_col_cnt, s_ram);
                    s_result_valid <= '1';

                    if (s_col_cnt+1) = NATURAL(g_sliding_window_width) then
                        s_col_cnt <= to_unsigned(1, s_col_cnt'length);
                        s_row_cnt <= s_row_cnt + 1;
                        eol <= '1';
                    else
                        eol <= '0';
                    end if;

                    if (s_row_cnt+1) = NATURAL(g_sliding_window_height) then
                        s_row_cnt <= to_unsigned(0, s_row_cnt'length);

                    end if;
                else
                    s_result_valid <= '0';
                end if;
            end if;
        end process;

        p_axi_stream_out : process(ACLK, ARESETn) is
        begin 
            if ARESETn = '0' then

            elsif rising_edge(ACLK) then
                TVALID_master <= s_result_valid;
                TDATA_master <= s_compute_result;
                TID_master <= STD_LOGIC_VECTOR(to_unsigned(1, TID_master'LENGTH));
                TLAST_master <= eol;
            end if;
        end process;
    
    end block;




end architecture;