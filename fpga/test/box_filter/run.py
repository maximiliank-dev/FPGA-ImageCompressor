"""
VUnit run script for the spi_client testbench.

Run from any directory:
    python fpga/test/SPI_Client/run.py

Common flags:
    # All test cases
    python fpga/test/SPI_Client/run.py

    # Single test case
    python fpga/test/SPI_Client/run.py "lib.tb_spi_client.send_single_byte"

    # With waveforms (GTKWave)
    python fpga/test/SPI_Client/run.py --gtkwave-fmt ghw

    # Verbose GHDL output
    python fpga/test/SPI_Client/run.py -v
"""

from pathlib import Path
from vunit import VUnit
import os
import shutil
import subprocess
import sys

os.environ["VUNIT_SIMULATOR"] = "ghdl"

# Anchor all paths to this file so the script is location-independent.
ROOT      = Path(__file__).resolve().parent          # fpga/test/
REPO_ROOT = ROOT.parent.parent.parent                # project root
LIB_ROOT  = REPO_ROOT / "fpga" / "lib"
OSVVM_ROOT = LIB_ROOT / "OsvvmLibraries"

vu = VUnit.from_argv()
vu.add_vhdl_builtins()


osvvm_lib = vu.add_library("osvvm")
osvvm_exclude = {
    # VHDL-2019-only top-level files (replaced by deprecated/*_c.vhd below)
    "FileLinePathPkg.vhd",
    "LanguageSupport2019Pkg.vhd",
    "AssertApiPkg.vhd",
    "DynamicVectorGenericPkg.vhd",
    "DynamicVectorPkg_instances.vhd",
    "RandomPkg2019.vhd",
    # CoverageVendorApiPkg variants for other simulators
    "CoverageVendorApiPkg_Aldec.vhd",
    "CoverageVendorApiPkg_NVC.vhd",
}
osvvm_core_files = [
    str(f) for f in (OSVVM_ROOT / "osvvm").glob("*.vhd")
    if f.name not in osvvm_exclude
]
osvvm_lib.add_source_files(osvvm_core_files, vhdl_standard="2008")
osvvm_lib.add_source_files(
    str(LIB_ROOT / "FileLinePathPkg_stub.vhd"),
    vhdl_standard="2008",
)
_osvvm_deprecated = OSVVM_ROOT / "osvvm" / "deprecated"
osvvm_lib.add_source_files(
    [
        str(_osvvm_deprecated / "LanguageSupport2019Pkg_c.vhd"),
        str(_osvvm_deprecated / "AssertApiPkg_c.vhd"),
        str(_osvvm_deprecated / "DynamicVectorPkg_IntV_c.vhd"),
        str(_osvvm_deprecated / "DynamicVectorPkg_slv_c.vhd"),
        str(_osvvm_deprecated / "RandomPkg2019_c.vhd"),
    ],
    vhdl_standard="2008",
)

# ------------------------------------------------------------------
# osvvm_common — stream / address-bus transaction records
# Same VHDL-2019 gating as osvvm core (Common/src/build.pro): the
# stream/address-bus/interrupt transaction packages use VHDL-2019
# interfaces (incl. mode views), so under --std=08 the deprecated/*
# fallbacks are compiled instead of the 2019 top-level files.
# ------------------------------------------------------------------
osvvm_common_lib = vu.add_library("osvvm_common")
osvvm_common_2019_only = {
    "StreamTransactionPkg.vhd",
    "StreamTransactionArrayPkg.vhd",
    "StreamModeViewPkg.vhd",
    "AddressBusTransactionPkg.vhd",
    "AddressBusTransactionArrayPkg.vhd",
    "AddressBusResponderTransactionPkg.vhd",
    "AddressBusResponderTransactionArrayPkg.vhd",
    "AddressBusModeViewPkg.vhd",
    "InterruptHandler.vhd",
    "InterruptHandlerComponentPkg.vhd",
}
osvvm_common_files = [
    str(f) for f in (OSVVM_ROOT / "Common" / "src").glob("*.vhd")
    if f.name not in osvvm_common_2019_only
]
osvvm_common_lib.add_source_files(osvvm_common_files, vhdl_standard="2008")
_common_deprecated = OSVVM_ROOT / "Common" / "src" / "deprecated"
osvvm_common_lib.add_source_files(
    [
        str(_common_deprecated / "StreamTransactionPkg.vhd"),
        str(_common_deprecated / "StreamTransactionArrayPkg.vhd"),
        str(_common_deprecated / "AddressBusTransactionPkg.vhd"),
        str(_common_deprecated / "AddressBusTransactionArrayPkg.vhd"),
        str(_common_deprecated / "AddressBusResponderTransactionPkg.vhd"),
        str(_common_deprecated / "AddressBusResponderTransactionArrayPkg.vhd"),
        str(_common_deprecated / "InterruptHandler_c.vhd"),
        str(_common_deprecated / "InterruptHandlerComponentPkg_c.vhd"),
    ],
    vhdl_standard="2008",
)

# ------------------------------------------------------------------
# osvvm_spi — SpiController (master) + SpiPeripheral (slave) VCs
# ------------------------------------------------------------------
osvvm_AXI4_lib = vu.add_library("osvvm_AXI4")
osvvm_AXI4_lib.add_source_files(
    [ 
        str(OSVVM_ROOT / "AXI4" / "common" / "src" / "deprecated" / "Axi4OptionsPkg.vhd"),
        str(OSVVM_ROOT / "AXI4" / "common" / "src" / "deprecated" / "Axi4OptionsArrayPkg.vhd"),
        str(OSVVM_ROOT / "AXI4" / "common" / "src" / "Axi4CommonPkg.vhd"),
        str(OSVVM_ROOT / "AXI4" / "common" / "src" / "Axi4InterfaceCommonPkg.vhd"),
        str(OSVVM_ROOT / "AXI4" / "common" / "src" / "Axi4ModelPkg.vhd"),
        str(OSVVM_ROOT / "AXI4" / "common" / "src" / "Axi4VersionCompatibilityPkg.vhd"),
    ],
    vhdl_standard="2008",
)
osvvm_AXI4_lib.add_source_files(
    str(OSVVM_ROOT / "AXI4" / "AxiStream" / "src" / "*.vhd"),
    vhdl_standard="2008",
)

# ------------------------------------------------------------------
# lib — DUT sources + this testbench
# (cannot be named "work"; that is a reserved alias for the current
#  compile library in VHDL. Inside the sources, `work` resolves here.)
# ------------------------------------------------------------------
lib = vu.add_library("lib")
lib.add_source_files(
    str(REPO_ROOT / "fpga" / "src" / "box_filter" / "*.vhd"),
    vhdl_standard="2008",
)
lib.add_source_files(
    str(ROOT / "vhdl" / "*.vhd"),
    vhdl_standard="2008",
)

# ------------------------------------------------------------------
# Test discovery
# The run("...") test cases live in TestCtrl.vhd (the architecture of
# TestCtrl_e), not in the tb_spi_client top level. Point VUnit's test
# scanner at that file so each case is registered against the tb.
# Requires tb_spi_client to expose a `runner_cfg` generic and pass it
# down to TestCtrl_e's `nested_runner_cfg` generic.
# ------------------------------------------------------------------
tb = lib.test_bench("tb_box_filter")
tb.scan_tests_from_file(str(ROOT / "vhdl" / "TestCtrl.vhd"))

# ------------------------------------------------------------------
# C++ VPI co-simulation plugin
#
# fpga/test/box_filter/c++/box_filter_model.cpp compiles (with BOX_FILTER_VPI)
# into a GHDL VPI plugin that attaches to tb_box_filter, reconstructs the
# streamed input image, runs the BoxFilterModel reference, and self-checks the
# DUT output. GHDL loads it via `--vpi=<plugin>`.
#
# We build it here with GHDL's own VPI wrappers so the vpi_user.h include path
# and link flags match the installed GHDL. Requires `ghdl` and a C++ compiler
# (g++) on PATH. Set BOX_FILTER_NO_VPI=1 to skip (runs the tests without the
# co-sim check).
# ------------------------------------------------------------------
def add_ghdl_vpi_runtime_to_path(ghdl):
    """
    On Windows the plugin is linked against libghdlvpi.dll, which MSYS2 installs
    into <prefix>/lib -- a directory that is not on PATH (only <prefix>/bin is).
    LoadLibrary() does not search linker -L paths, so loading the plugin fails
    with ERROR_MOD_NOT_FOUND and GHDL reports the generic
    "cannot load VPI module". Prepend the -L dir from `ghdl --vpi-ldflags`.
    """
    if os.name != "nt":
        return
    try:
        ldflags = subprocess.run(
            [ghdl, "--vpi-ldflags"], check=True, capture_output=True, text=True
        ).stdout.split()
        print(ldflags)
    except (subprocess.CalledProcessError, OSError):
        return
    for flag in ldflags:
        if flag.startswith("-L") and (Path(flag[2:]) / "libghdlvpi.dll").is_file():
            os.environ["PATH"] = flag[2:] + os.pathsep + os.environ["PATH"]
            return


def build_vpi_plugin():
    cxx_dir = ROOT / "c++"
    src = cxx_dir / "box_filter_model.cpp"
    obj = cxx_dir / "box_filter_model.o"
    plugin = cxx_dir / "box_filter_model.vpi"

    ghdl = shutil.which("ghdl")
    cxx = shutil.which("g++") or shutil.which("c++")
    if ghdl is None or cxx is None:
        print(
            "[run.py] ghdl or g++ not found on PATH; skipping VPI plugin build "
            "(tests will run without the C++ co-sim check).",
            file=sys.stderr,
        )
        return None

    add_ghdl_vpi_runtime_to_path(ghdl)

    compile_cmd = [
        ghdl, "--vpi-compile", cxx, "-std=c++17", "-O2",
        "-c", str(src), "-o", str(obj),
    ]
    link_cmd = [
        ghdl, "--vpi-link", cxx, str(obj), "-o", str(plugin),
    ]
    try:
        print("[run.py] compiling VPI plugin:", " ".join(compile_cmd))
        result : subprocess.CompletedProcess = subprocess.run(compile_cmd, check=True, capture_output=True)
        print(result)
        print("[run.py] linking VPI plugin:", " ".join(link_cmd))
        subprocess.run(link_cmd, check=True)
    except subprocess.CalledProcessError as exc:
        print(f"[run.py] VPI plugin build failed: {exc}", file=sys.stderr)
        raise SystemExit(1)

    return plugin


sim_flags = ["--ieee-asserts=disable-at-0"]

if os.environ.get("BOX_FILTER_NO_VPI") != "1":
    _plugin = build_vpi_plugin()
    if _plugin is not None:
        sim_flags.append(f"--vpi={_plugin}")

# ------------------------------------------------------------------
# GHDL flags (applied to every simulation in this run)
# ------------------------------------------------------------------
vu.set_sim_option("ghdl.elab_flags", ["-frelaxed-rules"])
vu.set_sim_option("ghdl.sim_flags",  sim_flags)

vu.main()
