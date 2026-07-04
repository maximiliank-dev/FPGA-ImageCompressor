load("//tools:ghdl.bzl", "ghdl_analyze")

filegroup(
    name = "spi_srcs",
    srcs = glob(["*.vhd"], allow_empty = True),
    visibility = ["//visibility:public"],
)

# Syntax/semantic check only (ghdl -a). `bazel build` this target to verify
# the sources compile; it fails the build on any VHDL error.
ghdl_analyze(
    name = "check",
    srcs = glob(["*.vhd"], allow_empty = True),
    std = "08",
)
