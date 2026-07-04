library ieee;
use ieee.std_logic_1164.all;

library osvvm;
context osvvm.OsvvmContext;

library osvvm_common;
context osvvm_common.OsvvmCommonContext;

library osvvm_spi;
context osvvm_spi.SpiContext;

library vunit_lib;
context vunit_lib.vunit_context;

-- Top-level structural testbench.
-- Wires DUT + SpiController VC + TestCtrl once; test logic lives in TestCtrl.vhd.
entity tb_spi_client is
  generic (
    runner_cfg : string := ""   -- VUnit injects test-case selection here
  );
end entity;

architecture sim of tb_spi_client is

  signal clk   : std_logic := '0';
  signal rst_n : std_logic := '0';

  -- SPI bus (JEDEC pin names used by SpiController VC)
  signal sclk : std_logic;
  signal cs   : std_logic;   -- CSEL — active low
  signal mosi : std_logic;   -- PICO: controller → DUT
  signal miso : std_logic;   -- POCI: DUT → controller

  -- DUT parallel-side interface
  signal i_data       : std_logic_vector(7 downto 0) := (others => '0');
  signal i_data_valid : std_logic := '0';
  signal o_data       : std_logic_vector(7 downto 0);
  signal o_data_valid : std_logic;

  -- OSVVM transaction record shared between SpiController VC and TestCtrl
  signal SpiRec : SpiRecType;

begin

  clk   <= not clk after 5 ns;     -- 100 MHz system clock
  rst_n <= '1' after 105 ns;       -- deassert after 10 clock cycles

  -- SPI Controller VC acting as SPI master.
  -- SPI Mode 1 (CPOL=0, CPHA=1) matches the DUT generic default CPHA=>'1'.
  u_controller : entity osvvm_spi.SpiController
    generic map (
      MODEL_ID_NAME => "SpiController",
      SPI_MODE      => 1,
      SCLK_PERIOD   => SPI_SCLK_PERIOD_1M
    )
    port map (
      TransRec => SpiRec,
      SCLK     => sclk,
      CSEL     => cs,
      PICO     => mosi,
      POCI     => miso
    );

  -- DUT under test
  u_dut : entity work.spi_client
    generic map (CPHA => '1')
    port map (
      clk          => clk,
      rst_n        => rst_n,
      sclk         => sclk,
      mosi         => mosi,
      miso         => miso,
      cs           => cs,
      i_data       => i_data,
      i_data_valid => i_data_valid,
      o_data       => o_data,
      o_data_valid => o_data_valid
    );

  -- TestCtrl: all stimulus and checking
  u_tc : entity work.TestCtrl_e
    generic map (nested_runner_cfg => runner_cfg)
    port map (
      clk          => clk,
      rst_n        => rst_n,
      SpiRec       => SpiRec,
      o_data       => o_data,
      o_data_valid => o_data_valid,
      i_data       => i_data,
      i_data_valid => i_data_valid
    );

end architecture;
