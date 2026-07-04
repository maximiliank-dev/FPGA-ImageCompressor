# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

FPGA image compressor project. VHDL RTL design and simulation, built with Bazel + GHDL on Windows. Current implementation has an SPI client module with a testbench; the image compression pipeline is under development.

## Build & Simulation Commands

**Prerequisites:** `ghdl.exe` must be on PATH (e.g. via MSYS2/ucrt64: `C:\msys64\ucrt64\bin`).

```
# Syntax/semantic check a design unit (fails on any VHDL error)
bazel build //fpga/src/SPI:check

# Run a simulation (generates waveforms in waves/)
bazel run //fpga/test/SPI:spi_tb

# Build everything
bazel build //...
```

Waveform output (`.ghw` files) lands in `waves/` at the workspace root. View with GTKWave.

## Architecture

```
fpga/
  src/SPI/    — RTL sources (VHDL-2008)
  test/SPI/   — Testbenches using OSVVM
  lib/        — Build support: osvvm.BUILD (OSVVM filegroup), FileLinePathPkg_stub.vhd
tools/
  ghdl.bzl    — Two Bazel rules: ghdl_analyze (syntax check) and ghdl_sim (elaboration + run)
```

### Bazel rules (`tools/ghdl.bzl`)

- **`ghdl_analyze`** — runs `ghdl -a` as a build action; caches via a stamp file. Used for CI-style checks without simulation.
- **`ghdl_sim`** — generates a `.bat` launcher. `bazel run` invokes it: compiles OSVVM into a temp work dir, analyzes design + tb, elaborates, runs simulation with `--stop-time` and optional `--wave` flags.

### OSVVM integration

OSVVM is fetched from GitHub at `tag = 2025.02` (declared in `MODULE.bazel`). The `//fpga/lib:osvvm.BUILD` filegroup lists its packages in dependency order. `fpga/lib/FileLinePathPkg_stub.vhd` is a VHDL-2008 stub that replaces the VHDL-2019-only `FileLinePathPkg` from OSVVM.

### LSP / IDE

`vhdl_ls.toml` maps `fpga/src/**/*.vhd` and `fpga/test/**/*.vhd` into the `work` library and `fpga/lib/FileLinePathPkg_stub.vhd` into `osvvm`. The `vhdl_ls` binary lives in `tools/vhdl_ls/`. MCP server config in `.mcp.json` wires `vhdl_ls.exe` as the VHDL LSP.

## VHDL Conventions

- Standard: **VHDL-2008** (`--std=08`) throughout.
- Active-low reset: `rst_n` (async, active low).
- Synchronizer pattern: 3-stage shift register (`signal_sync(2 downto 0)`) for external async inputs (SCLK, CS). Use `signal_sync(1)` and `signal_sync(2)` for edge detection to avoid metastability.
- Signal prefix: `s_` for internal signals, `c_` for constants.
