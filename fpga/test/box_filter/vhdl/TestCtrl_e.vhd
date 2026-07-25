
library ieee;
use ieee.std_logic_1164.all;

library osvvm_common;
context osvvm_common.OsvvmCommonContext;



entity TestCtrl_e is
  generic (
    nested_runner_cfg : string := ""
  );
  port (
    rst_n           : in    std_logic;
    StreamTxRec     : InOut StreamRecType;
    image_width     : out   std_logic_vector(15 downto 0);
    image_height    : out   std_logic_vector(15 downto 0)

  );
end entity;


