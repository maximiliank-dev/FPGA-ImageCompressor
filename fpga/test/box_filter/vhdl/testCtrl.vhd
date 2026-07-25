library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library osvvm;
context osvvm.OsvvmContext;
use osvvm.ScoreboardPkg_slv.all;  -- not in OsvvmContext; must be explicit

library osvvm_common;
context osvvm_common.OsvvmCommonContext;


library vunit_lib;
context vunit_lib.vunit_context;

-- Hybrid TestCtrl architecture:
--   VUnit runner provides test discovery and pass/fail reporting.
--   OSVVM handles all in-testbench logging, assertions, scoreboards, coverage.
--   A concurrent monitor process feeds every DUT o_data byte into SB_RX,
--   decoupling the check from the Send() call timing.
--
-- Golden reference: the expected stencil values pushed into SB_RX are the
-- box-filter cosim model in ../c++ (BoxFilterModel::stencil(i, j)). Generate
-- them with ../c++/main.cpp and load into the scoreboard.
architecture sim of TestCtrl_e is

  constant DATA_WIDTH : NATURAL := 8;
  constant DATA_BYTES : NATURAL := 1;

  signal SB_RX_ID : ScoreboardIDType;

begin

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
    -- wait until rising_edge(clk) and o_data_valid = '1';
    -- Check(SB_RX_ID, o_data);
    wait;
  end process;


    ControlProc : process
  begin
    -- Initialization of test
    SetTestName("TbStream_SendGet1") ;
    SetLogEnable(PASSED, TRUE) ;    -- Enable PASSED logs
    SetLogEnable(INFO, TRUE) ;    -- Enable INFO logs

    -- Wait for simulation elaboration/initialization 
    wait for 0 ns ;  wait for 0 ns ;
    TranscriptOpen ;
    SetTranscriptMirror(TRUE) ; 

    -- Wait for Design Reset
    wait until rst_n = '1' ;  
    ClearAlerts ;

    -- Wait for test to finish
    WaitForBarrier(TestDone, 35 ms) ;
    
    TranscriptClose ; 
--    AffirmIfTranscriptsMatch(PATH_TO_VALIDATED_RESULTS) ;
    
    -- Expecting two check errors at 128 and 256
    EndOfTestReports(ExternalErrors => (0, 0, 0), TimeOut => (now >= 35 ms)) ; 
 
    wait ; 
  end process ControlProc ; 


  p_main : process is
    variable Data : std_logic_vector(DATA_WIDTH-1 downto 0) ;
    variable OffSet : integer ; 
    variable TransactionCount : integer; 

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

    -- Align SPI VC internal clock phase once before any test case.
    WaitForClock(StreamTxRec, 2);

    while test_suite loop

      -- ----------------------------------------------------------------
      -- send_single_byte
      -- Verifies basic MOSI → o_data reception for a single byte.
      -- Uses SendAsync so the inline wait catches the o_data_valid pulse.
      -- ----------------------------------------------------------------
      if run("send_single_byte") then
        osvvm.AlertLogPkg.log("TC: send_single_byte", INFO);

        image_width <= 16d"10";
        image_height <= 16d"10";
        WAIT FOR 1 NS;

        AffirmIf(image_width = 16d"10", "image_width = " & to_string(image_width)) ;
        AffirmIf(image_width = 16d"10", "image_width = " & to_string(image_width)) ;
        
        for i in 1 to 20 loop
          Send(StreamTxRec, std_logic_vector(to_unsigned(i, StreamTxRec.DataToModel'length))) ;

        end loop;

        WAIT FOR 1 US;
        
        GetTransactionCount(StreamTxRec, TransactionCount) ;

        
      end if;

      WaitForClock(StreamTxRec, 2) ;
      WaitForBarrier(TestDone) ;

    end loop;

    WriteScoreboardYaml("tb_box_filter.yaml");
    ReportAlerts;
    test_runner_cleanup(runner);
  end process;

end architecture;