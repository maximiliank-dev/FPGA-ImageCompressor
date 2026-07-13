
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
    StreamTxRec     : InOut StreamRecType
  );
end entity;


