library ieee;
use ieee.std_logic_1164.all;

library osvvm_common;
context osvvm_common.OsvvmCommonContext;

library osvvm_spi;
context osvvm_spi.SpiContext;

-- Entity declaration only — one architecture per test file (or one combined
-- architecture for the hybrid approach used here).
-- Ports expose everything the test process needs: the SPI VC transaction
-- record, the DUT parallel-side outputs for observation, and the DUT
-- parallel-side inputs for pre-loading the TX shift register.
entity TestCtrl_e is
  generic (
    nested_runner_cfg : string := ""
  );
  port (
    clk          : in    std_logic;
    rst_n        : in    std_logic;
    SpiRec       : inout SpiRecType;
    o_data       : in    std_logic_vector(7 downto 0);
    o_data_valid : in    std_logic;
    i_data       : out   std_logic_vector(7 downto 0);
    i_data_valid : out   std_logic
  );
end entity;
