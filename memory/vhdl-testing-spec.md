---
name: vhdl-testing-spec
description: Full VHDL testing specification for this project — GHDL simulator, VUnit test runner, OSVVM verification library. Read before writing any testbench, run.py, or BUILD rule for simulation.
metadata:
  type: project
---

# VHDL Testing Specification

## Goals

- GHDL is the only simulator; no ModelSim/Questa dependency.
- OSVVM is the primary verification library: all logging, alerting, randomisation,
  and scoreboarding go through OSVVM primitives.
- VUnit is the test runner: test discovery, parallel execution, and pass/fail
  reporting are VUnit's job. OSVVM handles what happens *inside* the testbench.
- Bazel `ghdl_analyze` targets remain the fast syntax/semantic check used in CI;
  VUnit simulation runs are the full regression suite.

**Why:** User explicitly chose this split: VUnit for runner infrastructure,
OSVVM for all in-testbench verification. Do not use VUnit's `check_*` or `log`
calls — route everything through OSVVM AlertLog.

---

## Tool Stack

| Tool    | Version / Source                        | Role                        |
|---------|-----------------------------------------|-----------------------------|
| GHDL    | system PATH (MSYS2 ucrt64)              | Compiler + simulator backend|
| VUnit   | pip `vunit-hdl`                         | Test runner, discovery      |
| OSVVM   | submodule at `fpga/lib/OsvvmLibraries`  | Verification library + VCs  |

### OSVVM library hierarchy

Three VHDL libraries must be compiled in dependency order:

```
osvvm          fpga/lib/OsvvmLibraries/osvvm/          core packages
osvvm_common   fpga/lib/OsvvmLibraries/Common/src/     transaction records
osvvm_spi      fpga/lib/OsvvmLibraries/SPI_GuyEschemann/src/   SPI VC
```

`osvvm_common` depends on `osvvm`; `osvvm_spi` depends on both.

---

## Directory Layout

```
fpga/
  src/<Module>/          RTL sources (*.vhd)
  test/<Module>/         Testbenches (tb_<module>.vhd)
run.py                   VUnit entry point (project root)
```

One testbench file per DUT module. Test file name: `tb_<module>.vhd`.
Testbench entity name: `tb_<module>`.

---

## `run.py` Setup

Do **not** use `vu.add_osvvm()` — it compiles VUnit's own bundled OSVVM copy.
Instead compile from the submodule so sources and VCs stay in sync.

```python
from pathlib import Path
from vunit import VUnit

OSVVM_ROOT = Path("fpga/lib/OsvvmLibraries")

vu = VUnit.from_argv(simulator_name="ghdl")
vu.add_vhdl_builtins()

# osvvm core — exclude FileLinePathPkg.vhd (VHDL-2019); use stub instead
osvvm_lib = vu.add_library("osvvm")
osvvm_core_files = [
    str(f) for f in (OSVVM_ROOT / "osvvm").glob("*.vhd")
    if f.name != "FileLinePathPkg.vhd"
]
osvvm_lib.add_source_files(osvvm_core_files, vhdl_standard="2008")
osvvm_lib.add_source_files(
    "fpga/lib/FileLinePathPkg_stub.vhd", vhdl_standard="2008"
)

# osvvm_common — stream/address-bus transaction records (depends on osvvm)
osvvm_common_lib = vu.add_library("osvvm_common")
osvvm_common_lib.add_source_files(
    str(OSVVM_ROOT / "Common/src/*.vhd"), vhdl_standard="2008"
)

# osvvm_spi — SPI VC: SpiController (master) + SpiPeripheral (slave)
#             (depends on osvvm + osvvm_common)
osvvm_spi_lib = vu.add_library("osvvm_spi")
osvvm_spi_lib.add_source_files(
    str(OSVVM_ROOT / "SPI_GuyEschemann/src/*.vhd"), vhdl_standard="2008"
)

# project sources
work = vu.add_library("work")
work.add_source_files("fpga/src/**/*.vhd")
work.add_source_files("fpga/test/**/*.vhd")

vu.set_sim_option("ghdl.elab_flags", ["-frelaxed-rules"])
vu.set_sim_option("ghdl.sim_flags", ["--ieee-asserts=disable-at-0"])

vu.main()
```

Running tests:

```bash
# All tests
python run.py

# Single test suite
python run.py lib.tb_spi

# Single test case
python run.py "lib.tb_spi.send_byte_cpha0"

# With waveform dump (GTKWave)
python run.py --gtkwave-fmt ghw lib.tb_spi
```

---

## Testbench Structure

Every testbench follows this skeleton. Do not instantiate the DUT directly at
the architecture level — wrap it in a component and connect via signals so
OSVVM transaction records can sit between the VC and the DUT.

```vhdl
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library osvvm;
context osvvm.OsvvmContext;

library vunit_lib;
context vunit_lib.vunit_context;   -- provides runner_setup, test_runner_watchdog

entity tb_<module> is
  generic (
    runner_cfg : string := ""    -- VUnit injects test selection here.
                                 -- MUST be named exactly `runner_cfg`; VUnit's
                                 -- scanner detects a testbench only by this
                                 -- generic name (vunit/test/bench_list.py).
  );
end entity;

architecture sim of tb_<module> is

  -- *** Clocks & resets ***
  signal clk   : std_logic := '0';
  signal rst_n : std_logic := '0';

  -- *** DUT ports ***
  ...

begin

  -- Clock: 100 MHz
  clk <= not clk after 5 ns;

  -- Reset: deassert after 10 cycles
  rst_n <= '1' after 105 ns;

  -- VUnit watchdog: kills the simulation if the test hangs
  test_runner_watchdog(runner, 10 us);

  p_main : process is
  begin
    test_runner_setup(runner, runner_cfg);     -- VUnit: parse test selection

    -- OSVVM: set alert thresholds (test fails on any error)
    SetAlertStopCount(ERROR, 1);
    SetLogEnable(INFO, TRUE);

    while test_suite loop

      if run("send_byte_cpha0") then
        -- ... stimulus and checks ...
        AffirmIfEqual(actual, expected, "byte received");

      elsif run("send_byte_cpha1") then
        ...
      end if;

    end loop;

    ReportAlerts;                -- OSVVM: print summary; non-zero errors fail test
    test_runner_cleanup(runner); -- VUnit: signal pass/fail to runner
  end process;

  -- DUT instantiation
  dut : entity work.<module>
    port map (...);

end architecture;
```

### Mandatory rules

- `test_runner_setup` / `test_runner_cleanup` are mandatory VUnit calls.
- Every test case lives inside a `run("<name>")` branch.
- `ReportAlerts` before `test_runner_cleanup` so OSVVM failures propagate to VUnit.
- `test_runner_watchdog` is mandatory; set to 2–3× the expected run time.

### Split testbench / TestCtrl pattern (OSVVM-style)

When the structural top level (`tb_<module>`) only wires DUT + VCs and the
`run("...")` test cases live in a separate `TestCtrl` unit, VUnit will **not**
find the cases automatically — they are in another file. Wire it up like this
(see `fpga/test/SPI_Client/`):

1. Top `tb_<module>` carries the `runner_cfg` generic (the name VUnit detects).
2. The nested `TestCtrl_e` carries a generic named **`nested_runner_cfg`** — the
   `nested_` prefix stops VUnit's scanner from treating it as a second
   testbench. The top passes its value down:
   `generic map (nested_runner_cfg => runner_cfg)`.
3. Inside the TestCtrl architecture: `test_runner_setup(runner, nested_runner_cfg);`
4. In `run.py`, register the cases against the top tb:

   ```python
   tb = lib.test_bench("tb_<module>")
   tb.scan_tests_from_file(str(ROOT / "vhdl" / "TestCtrl.vhd"))
   ```

Any signal the TestCtrl process needs (e.g. `rst_n`) must be an explicit port of
`TestCtrl_e` and wired in the top's instantiation — the architecture only sees
its own ports, not the top-level signals.

---

## Logging and Assertions

Use **OSVVM only**. Do not use VUnit's `check_*` procedures or `log` calls.

| Need                         | OSVVM call                                      |
|------------------------------|-------------------------------------------------|
| Pass/fail on equality        | `AffirmIfEqual(actual, expected, "message")`    |
| Unconditional fail           | `Alert(ERROR, "message")`                       |
| Conditional assertion        | `AffirmIf(condition, "message")`                |
| Informational log            | `Log("message", INFO)`                          |
| Debug log (off by default)   | `Log("message", DEBUG)`                         |
| Enable debug for one test    | `SetLogEnable(DEBUG, TRUE)` at test entry       |
| Summary at end               | `ReportAlerts`                                  |

Alert levels in severity order: `DEBUG < INFO < WARNING < ERROR < FAILURE`.
Default stop count is `ERROR = 0`; override to `1` in most testbenches so the
first error stops simulation immediately.

---

## Scoreboards

Use `ScoreboardPkg_slv` for `std_logic_vector` data paths.

```vhdl
library osvvm;
use osvvm.ScoreboardPkg_slv.all;

shared variable SB : ScoreboardPType;

-- Push expected value when stimulus is driven
SB.Push(expected_slv);

-- Check when DUT output arrives
SB.Check(actual_slv);

-- At end of test
SB.WriteScoreboardYaml("tb_spi_sb.yaml");
AffirmIf(SB.PassedCount > 0, "at least one scoreboard check passed");
```

---

## Clocks and Resets

Use plain `after` clauses for single-clock testbenches (as shown in the skeleton
above). For multi-clock or gated-clock scenarios use OSVVM `CreateClock` /
`CreateReset` from `ClockResetPkg`:

```vhdl
CreateClock(clk, 10 ns);
CreateReset(rst_n, '0', clk, 10 ns, 2 ns);  -- async assert, sync deassert
```

---

## Randomisation

Use OSVVM `RandomPkg` for all random stimulus. Do not use `math_real` random.

```vhdl
use osvvm.RandomPkg.all;

variable RV : RandomPType;

RV.InitSeed(RV'instance_name);    -- reproducible seed from entity path
data <= RV.RandSlv(8);            -- random 8-bit value
delay := RV.RandInt(1, 100);      -- random integer in range
```

---

## OSVVM Verification Components

Prefer a VC over hand-written stimulus whenever one exists in the submodule.
VCs communicate via OSVVM transaction records; drive them from the test process
via `Send` / `Get` calls.

### Available VCs (submodule `fpga/lib/OsvvmLibraries`)

| Interface | Library      | VC entities                      | Context to use              |
|-----------|--------------|----------------------------------|-----------------------------|
| SPI       | `osvvm_spi`  | `SpiController`, `SpiPeripheral` | `osvvm_spi.SpiContext`      |
| AXI4      | `osvvm_axi4` | Manager, Subordinate, Memory     | see `AXI4/` subdirectory    |
| UART      | `osvvm_uart` | UartTx, UartRx                   | see `UART/` subdirectory    |

`SpiContext` pulls in `OsvvmCommonContext` (stream/address-bus transaction
records) plus `SpiTbPkg` and `SpiComponentPkg` in one `context` clause.

### SPI VC usage (testing `spi_client.vhd`)

`spi_client` is a peripheral (slave). Use `SpiController` as the master VC.

```vhdl
library osvvm_spi;
context osvvm_spi.SpiContext;

-- In architecture declarative region:
signal SpiRec : SpiRecType;   -- transaction record between test process and VC

-- In architecture concurrent region:
controller : entity osvvm_spi.SpiController
  port map (
    TransRec => SpiRec,
    SCLK     => sclk,
    MOSI     => mosi,
    MISO     => miso,
    CS       => cs
  );

-- In test process:
Send(SpiRec, X"A5");          -- transmit one byte, captures MISO
Get (SpiRec, received_byte);  -- retrieve byte shifted in from DUT MISO
```

If no matching VC exists, write a local BFM using `TbUtilPkg` primitives
(`WaitForClock`, `WaitForTransaction`) and log transactions through `AlertLogPkg`.

---

## GHDL-Specific Flags

Set globally in `run.py` via `set_sim_option`:

| Flag                          | Reason                                        |
|-------------------------------|-----------------------------------------------|
| `--std=08`                    | VHDL-2008 everywhere                          |
| `-frelaxed-rules`             | allow some non-standard OSVVM idioms          |
| `--ieee-asserts=disable-at-0` | suppress IEEE assertion noise at t=0          |
| `--wave=<name>.ghw`           | waveform; enabled by `--gtkwave-fmt ghw`      |

---

## CI Integration

Bazel `ghdl_analyze` targets run on every push as a fast syntax gate.
VUnit simulation runs as a separate job:

```bash
pip install vunit-hdl
python run.py --xunit-xml results.xml
```

Parse `results.xml` with the JUnit reporter of the CI system.

---

## Known Caveats

- **`FileLinePathPkg.vhd` exclusion**: the submodule's copy is VHDL-2019 and
  must be excluded from the glob; `fpga/lib/FileLinePathPkg_stub.vhd` (VHDL-2008
  compatible) is compiled in its place. The `run.py` above handles this.
- **Additional VCs** (AXI4, UART, etc.): each lives in its own subdirectory and
  needs its own `vu.add_library()` + `add_source_files()` block added to `run.py`
  before it can be used in a testbench.
