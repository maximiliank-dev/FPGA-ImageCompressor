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

os.environ["VUNIT_SIMULATOR"] = "ghdl"

# Anchor all paths to this file so the script is location-independent.
ROOT      = Path(__file__).resolve().parent          # fpga/test/SPI_Client
REPO_ROOT = ROOT.parent.parent.parent                # project root
LIB_ROOT  = REPO_ROOT / "fpga" / "lib"
OSVVM_ROOT = LIB_ROOT / "OsvvmLibraries"

vu = VUnit.from_argv()
vu.add_vhdl_builtins()

# ------------------------------------------------------------------
# osvvm core
# The naive glob would pull in files that osvvm.pro selects conditionally.
# Two groups must be excluded under GHDL + --std=08:
#
# 1. VHDL-2019-only packages — under --std=08 osvvm.pro takes the
#    `VhdlVersion < 2019` branch for each and analyzes a deprecated/*_c.vhd
#    fallback instead of the 2019 top-level file:
#      FileLinePathPkg.vhd            -> fpga/lib/FileLinePathPkg_stub.vhd (local shim)
#      LanguageSupport2019Pkg.vhd     -> deprecated/LanguageSupport2019Pkg_c.vhd
#      AssertApiPkg.vhd               -> deprecated/AssertApiPkg_c.vhd
#      DynamicVectorGenericPkg.vhd  \
#      DynamicVectorPkg_instances.vhd } -> deprecated/DynamicVectorPkg_{IntV,slv}_c.vhd
#      RandomPkg2019.vhd              -> deprecated/RandomPkg2019_c.vhd
#
# 2. Simulator-specific CoverageVendorApiPkg variants — osvvm.pro compiles
#    exactly one (CoverageVendorApiPkg_default.vhd for GHDL); the _Aldec and
#    _NVC variants reference vendor libraries GHDL does not have.
#
# The generic-package files (ScoreboardPkg_*, MemoryPkg, etc.) are kept:
# GHDL supports generic packages, so osvvm.pro uses the top-level versions.
# ------------------------------------------------------------------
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
osvvm_spi_lib = vu.add_library("osvvm_spi")
osvvm_spi_lib.add_source_files(
    str(OSVVM_ROOT / "SPI_GuyEschemann" / "src" / "*.vhd"),
    vhdl_standard="2008",
)

# ------------------------------------------------------------------
# lib — DUT sources + this testbench
# (cannot be named "work"; that is a reserved alias for the current
#  compile library in VHDL. Inside the sources, `work` resolves here.)
# ------------------------------------------------------------------
lib = vu.add_library("lib")
lib.add_source_files(
    str(REPO_ROOT / "fpga" / "src" / "SPI" / "*.vhd"),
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
tb = lib.test_bench("tb_spi_client")
tb.scan_tests_from_file(str(ROOT / "vhdl" / "TestCtrl.vhd"))

# ------------------------------------------------------------------
# GHDL flags (applied to every simulation in this run)
# ------------------------------------------------------------------
vu.set_sim_option("ghdl.elab_flags", ["-frelaxed-rules"])
vu.set_sim_option("ghdl.sim_flags",  ["--ieee-asserts=disable-at-0"])

vu.main()
