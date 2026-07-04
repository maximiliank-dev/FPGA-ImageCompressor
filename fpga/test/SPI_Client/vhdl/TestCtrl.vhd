library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library osvvm;
context osvvm.OsvvmContext;
use osvvm.ScoreboardPkg_slv.all;  -- not in OsvvmContext; must be explicit

library osvvm_common;
context osvvm_common.OsvvmCommonContext;

library osvvm_spi;
context osvvm_spi.SpiContext;

library vunit_lib;
context vunit_lib.vunit_context;

-- Hybrid TestCtrl architecture:
--   VUnit runner provides test discovery and pass/fail reporting.
--   OSVVM handles all in-testbench logging, assertions, scoreboards, coverage.
--   A concurrent monitor process feeds every DUT o_data byte into SB_RX,
--   decoupling the check from the Send() call timing.
architecture sim of TestCtrl_e is

  -- Scoreboard ID: tracks expected vs. actual bytes on the DUT RX path.
  -- Initialised by p_init at t=0; safe to read from p_monitor because
  -- o_data_valid cannot fire before reset deasserts (~105 ns).
  signal SB_RX_ID : ScoreboardIDType;

begin

  -- VUnit watchdog: kills the simulation if any test hangs.
  -- Worst case: random_burst_coverage with 8-byte groups, ~50 iterations
  -- at 1 MHz SCLK ≈ ~3.5 ms. 50 ms is a safe ceiling.
  test_runner_watchdog(runner, 50 ms);

  -- Initialise scoreboard once at t=0 before any SPI activity.
  p_init : process is
  begin
    SB_RX_ID <= NewID("SB_RX");
    wait;
  end process;

  -- Concurrent RX monitor: captures every o_data_valid pulse and checks
  -- against the next expected value in SB_RX.
  -- p_main always pushes the expected byte to SB_RX BEFORE calling
  -- Send/SendAsync so the scoreboard is ready when the monitor fires.
  p_monitor : process is
  begin
    wait until rising_edge(clk) and o_data_valid = '1';
    Check(SB_RX_ID, o_data);
  end process;

  p_main : process is
    variable received  : std_logic_vector(7 downto 0);
    variable tx_byte   : std_logic_vector(7 downto 0);
    variable group_len : integer;
    variable CovID     : CoverageIDType;
    variable RV        : RandomPType;
  begin
    test_runner_setup(runner, nested_runner_cfg);
    SetAlertStopCount(ERROR, 1);
    SetLogEnable(INFO, TRUE);

    -- Wait for reset to deassert and the DUT synchroniser to settle.
    wait until rst_n = '1';
    wait for 200 ns;

    i_data       <= (others => '0');
    i_data_valid <= '0';

    -- Align SPI VC internal clock phase once before any test case.
    SetSpiMode(SpiRec, 1);
    WaitForClock(SpiRec, 2);

    while test_suite loop

      -- ----------------------------------------------------------------
      -- send_single_byte
      -- Verifies basic MOSI → o_data reception for a single byte.
      -- Uses SendAsync so the inline wait catches the o_data_valid pulse.
      -- ----------------------------------------------------------------
      if run("send_single_byte") then
        osvvm.AlertLogPkg.log("TC: send_single_byte", INFO);
        Push(SB_RX_ID, X"A5");
        SendAsync(SpiRec, X"A5");
        wait until rising_edge(clk) and o_data_valid = '1' for 50 us;
        AffirmIf(o_data_valid = '1', "o_data_valid did not assert within 50 us");
        AffirmIfEqual(o_data, X"A5", "RX byte");
        WaitForTransaction(SpiRec);

      -- ----------------------------------------------------------------
      -- send_boundary_bytes
      -- Exercises all-ones, LSB-only, alternating-0 and alternating-1
      -- patterns. Scoreboard monitor checks each byte asynchronously.
      -- 0x00 is intentionally excluded: the SpiController RxHandler
      -- does not push X"00" to its ReceiveFifo, so a Get() call after
      -- sending 0x00 via i_data would block indefinitely.
      -- ----------------------------------------------------------------
      elsif run("send_boundary_bytes") then
        osvvm.AlertLogPkg.log("TC: send_boundary_bytes", INFO);
        Push(SB_RX_ID, X"FF"); Send(SpiRec, X"FF");
        Push(SB_RX_ID, X"01"); Send(SpiRec, X"01");
        Push(SB_RX_ID, X"55"); Send(SpiRec, X"55");
        Push(SB_RX_ID, X"AA"); Send(SpiRec, X"AA");
        wait for 1 us;   -- let last o_data_valid pulse reach the monitor

      -- ----------------------------------------------------------------
      -- receive_single_byte
      -- Verifies the DUT MISO (TX shift-out) path carries i_data verbatim,
      -- and that o_data carries the MOSI byte received on the same transfer.
      -- i_data is loaded into s_shift_register_out while CS is idle, then a
      -- dummy MOSI byte is sent so the controller clocks out and captures
      -- the DUT MISO bits.
      --   - o_data (RX): checked by p_monitor against SB_RX (0xFF below).
      --   - i_data (TX): the controller capture must equal i_data exactly.
      --
      -- KNOWN ISSUE (CPHA=1): the DUT pre-loads MISO = i_data(7) and then
      -- shifts on the FIRST leading SCLK edge, so the controller samples
      -- i_data(6 downto 0) & '1' instead of i_data — the MSB is lost and a
      -- '1' is stuffed into the LSB (e.g. 0x5A is captured as 0xB5). The
      -- AffirmIfEqual below therefore FAILS until spi_client p_shift_out is
      -- corrected for CPHA=1.
      -- ----------------------------------------------------------------
      elsif run("receive_single_byte") then
        osvvm.AlertLogPkg.log("TC: receive_single_byte", INFO);
        tx_byte := X"5A";
        Push(SB_RX_ID, X"FF");   -- DUT simultaneously receives MOSI = 0xFF
        i_data       <= tx_byte;
        i_data_valid <= '1';
        wait until rising_edge(clk);
        i_data_valid <= '0';
        wait for 20 ns;          -- ensure DUT latches i_data before CS asserts
        Send(SpiRec, X"FF");
        Get(SpiRec, received);
        osvvm.AlertLogPkg.log("MISO capture: 0x" & to_hxstring(received) &
                              " (expected 0x" & to_hxstring(tx_byte) & ")", INFO);
        AffirmIfEqual(received, tx_byte,
                      "MISO/TX byte: controller capture vs i_data");
        wait for 1 us;

      -- ----------------------------------------------------------------
      -- random_burst_coverage
      -- Sends groups of 1–8 random bytes (each group has its own CS
      -- assertion cycle, no true SPI burst). Coverage model tracks which
      -- group-length bins have been exercised; the loop self-terminates
      -- once all four bins are hit.
      --
      -- Bytes are queued with SendAsync (all but last) + Send (last),
      -- which pipelines queuing while the controller serialises. The DUT
      -- processes each byte independently (CS cycles between bytes), so
      -- SendAsync does NOT produce a true CS-held burst; it just allows
      -- the test process to queue ahead of the controller's serialisation.
      --
      -- Scoreboard SB_RX checks every received byte. Coverage YAML is
      -- written to cov_spi_group.yaml in the working directory.
      -- ----------------------------------------------------------------
      elsif run("random_burst_coverage") then
        osvvm.AlertLogPkg.log("TC: random_burst_coverage", INFO);
        RV.InitSeed(RV'instance_name);

        CovID := NewID("GroupLength");
        AddBins(CovID, "single", GenBin(1));
        AddBins(CovID, "short",  GenBin(2, 3));
        AddBins(CovID, "medium", GenBin(4, 6));
        AddBins(CovID, "long",   GenBin(7, 8));

        while not IsCovered(CovID) loop
          group_len := GetRandPoint(CovID);

          for b in 1 to group_len loop
            -- RandInt(1,255): avoids 0x00 (SpiController RxHandler skips it)
            tx_byte := std_logic_vector(to_unsigned(RV.RandInt(1, 255), 8));
            Push(SB_RX_ID, tx_byte);
            if b < group_len then
              SendAsync(SpiRec, tx_byte);
            else
              Send(SpiRec, tx_byte);  -- last byte: blocks until all done
            end if;
          end loop;

          ICover(CovID, group_len);
        end loop;

        wait for 1 us;  -- let last o_data_valid pulse reach the monitor
        WriteCovYaml(CovID, "cov_spi_group.yaml");
        AffirmIf(GetCheckCount(SB_RX_ID) > 0,
                 "at least one scoreboard check passed");

      end if;

    end loop;

    WriteScoreboardYaml("sb_spi.yaml");
    ReportAlerts;
    test_runner_cleanup(runner);
  end process;

end architecture;
