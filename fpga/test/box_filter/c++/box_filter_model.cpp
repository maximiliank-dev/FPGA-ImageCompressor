// GHDL VPI plugin translation unit for the box_filter co-simulation model.
//
// Defining BOX_FILTER_VPI turns box_filter_model.hpp into a self-checking VPI
// plugin (monitor callbacks + vlog_startup_routines). This file is the single
// compilation unit for that plugin; run.py builds it with GHDL's VPI wrappers:
//
//   ghdl --vpi-compile g++ -std=c++17 -c box_filter_model.cpp -o box_filter_model.o
//   ghdl --vpi-link    g++ box_filter_model.o -o box_filter_model.vpi
//
// The standalone golden-vector generator (main.cpp) does NOT define
// BOX_FILTER_VPI, so it sees only the pure BoxFilterModel class.
#define BOX_FILTER_VPI
#include "box_filter_model.hpp"
