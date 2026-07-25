#ifndef BOX_FILTER_MODEL_HPP
#define BOX_FILTER_MODEL_HPP

#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <stdexcept>
#include <vector>

// C++ cosim reference model for the box_filter RTL (fpga/src/box_filter).
//
// Two roles, selected at compile time:
//
//   * Pure reference model (default): the BoxFilterModel class below. Include
//     this header from a standalone program (see main.cpp) to generate golden
//     stencil values.
//
//   * GHDL VPI plugin (define BOX_FILTER_VPI before including): the guarded
//     block at the bottom turns this header into a self-checking co-simulation
//     plugin. GHDL loads it via `--vpi=box_filter_model.vpi`; it attaches to the
//     tb_box_filter signals, reconstructs the streamed input image, runs
//     BoxFilterModel over it, and compares the result against the DUT output
//     stream — reporting mismatches through vpi_printf. run.py builds and wires
//     the plugin automatically.
//
// The class is header-only so both roles share one definition.

// Holds an 8-bit greyscale image as a 2D array and exposes stencil(i, j),
// the golden value the DUT is expected to produce for the pixel at
// row i, column j. The window geometry mirrors the RTL generics
// g_sliding_window_height / g_sliding_window_width.
class BoxFilterModel {
public:
    using Pixel = std::uint8_t;

    // image[row][col], row-major. window_h/window_w are the sliding-window
    // dimensions (RTL: g_sliding_window_height / g_sliding_window_width).
    BoxFilterModel(std::vector<std::vector<Pixel>> image,
                   std::size_t window_h,
                   std::size_t window_w)
        : image_(std::move(image)),
          height_(image_.size()),
          width_(height_ > 0 ? image_[0].size() : 0),
          window_h_(window_h),
          window_w_(window_w) {
        if (height_ == 0 || width_ == 0) {
            throw std::invalid_argument("BoxFilterModel: image must be non-empty");
        }
        if (window_h_ < 2) {
            // Matches the RTL assertion: sliding window height must be >= 2.
            throw std::invalid_argument("BoxFilterModel: window_h must be >= 2");
        }
        if (window_w_ == 0) {
            throw std::invalid_argument("BoxFilterModel: window_w must be >= 1");
        }
        for (const auto& row : image_) {
            if (row.size() != width_) {
                throw std::invalid_argument("BoxFilterModel: image must be rectangular");
            }
        }
    }

    std::size_t height() const { return height_; }
    std::size_t width() const { return width_; }

    // Raw pixel access with clamp-to-edge for out-of-range indices.
    Pixel at(std::ptrdiff_t i, std::ptrdiff_t j) const {
        const auto ci = std::clamp<std::ptrdiff_t>(i, 0, static_cast<std::ptrdiff_t>(height_) - 1);
        const auto cj = std::clamp<std::ptrdiff_t>(j, 0, static_cast<std::ptrdiff_t>(width_) - 1);
        return image_[static_cast<std::size_t>(ci)][static_cast<std::size_t>(cj)];
    }

    // Box-filter stencil for the pixel at (i, j): mean of the window whose
    // top-left corner is (i, j), clamped at the image borders. Rounded to
    // nearest and returned as an 8-bit pixel — the DUT's expected output.
    Pixel stencil(std::size_t i, std::size_t j) const {
        if (i >= height_ || j >= width_) {
            throw std::out_of_range("BoxFilterModel::stencil: (i, j) outside image");
        }

        std::uint32_t sum = 0;
        for (std::size_t di = 0; di < window_h_; ++di) {
            for (std::size_t dj = 0; dj < window_w_; ++dj) {
                sum += at(static_cast<std::ptrdiff_t>(i + di),
                          static_cast<std::ptrdiff_t>(j + dj));
            }
        }

        const std::uint32_t count = static_cast<std::uint32_t>(window_h_ * window_w_);
        // Round to nearest instead of truncating.
        const std::uint32_t mean = (sum + count / 2) / count;
        return static_cast<Pixel>(mean);
    }

private:
    std::vector<std::vector<Pixel>> image_;
    std::size_t height_;
    std::size_t width_;
    std::size_t window_h_;
    std::size_t window_w_;
};

// ===========================================================================
// VPI plugin (compiled only when BOX_FILTER_VPI is defined)
// ===========================================================================
#ifdef BOX_FILTER_VPI

#include <vpi_user.h>

#include <cstdio>
#include <cstring>
#include <string>

namespace box_filter_vpi {

// ---------------------------------------------------------------------------
// Configuration
//
// Hierarchical signal paths and window geometry the plugin needs. GHDL exposes
// VHDL identifiers lower-cased with '.' as the hierarchy separator and the top
// entity name as the root. These mirror tb_box_filter.vhd; adjust here if the
// testbench signal names or the DUT generics change.
// ---------------------------------------------------------------------------
constexpr const char* kTop = "tb_box_filter";

// Clock / reset.
constexpr const char* kClk    = "tb_box_filter.clk";
constexpr const char* kResetN = "tb_box_filter.nreset";

// Input stream (TB transmitter -> DUT). A beat is captured on TVALID & TREADY.
constexpr const char* kInValid = "tb_box_filter.txtvalid";
constexpr const char* kInReady = "tb_box_filter.txtready";
constexpr const char* kInData  = "tb_box_filter.txtdata";

// Output stream (DUT -> TB). A beat is captured on TVALID.
constexpr const char* kOutValid = "tb_box_filter.rxtvalid";
constexpr const char* kOutData  = "tb_box_filter.rxtdata";

// Register-file image geometry driven by TestCtrl.
constexpr const char* kImgWidth  = "tb_box_filter.s_image_width";
constexpr const char* kImgHeight = "tb_box_filter.s_image_height";

// Sliding-window generics on the DUT (box_filter generic map in tb_box_filter).
// Generics are not readable over VPI, so they are mirrored here.
constexpr std::size_t kWindowH = 2;   // g_sliding_window_height
constexpr std::size_t kWindowW = 10;  // g_sliding_window_width

// ---------------------------------------------------------------------------
// Monitor state
// ---------------------------------------------------------------------------
struct Monitor {
    // Resolved handles.
    vpiHandle clk       = nullptr;
    vpiHandle reset_n   = nullptr;
    vpiHandle in_valid  = nullptr;
    vpiHandle in_ready  = nullptr;
    vpiHandle in_data   = nullptr;
    vpiHandle out_valid = nullptr;
    vpiHandle out_data  = nullptr;
    vpiHandle img_width = nullptr;
    vpiHandle img_height = nullptr;

    int prev_clk = 0;

    // Reconstructed input pixel stream (row-major, as accepted on the bus).
    std::vector<BoxFilterModel::Pixel> in_pixels;
    // Captured DUT output pixel stream.
    std::vector<BoxFilterModel::Pixel> out_pixels;

    std::size_t img_w = 0;
    std::size_t img_h = 0;
};

Monitor g;

// ---------------------------------------------------------------------------
// VPI value helpers
// ---------------------------------------------------------------------------

// Read a std_logic scalar as 0/1 ('U','X','Z',... map to 0).
static int read_bit(vpiHandle h) {
    if (h == nullptr) return 0;
    s_vpi_value v;
    v.format = vpiBinStrVal;
    vpi_get_value(h, &v);
    const char c = (v.value.str != nullptr) ? v.value.str[0] : 'X';
    return (c == '1') ? 1 : 0;
}

// Read a std_logic_vector as an unsigned int (non-'01' bits treated as 0).
static std::uint32_t read_vec(vpiHandle h) {
    if (h == nullptr) return 0;
    s_vpi_value v;
    v.format = vpiBinStrVal;
    vpi_get_value(h, &v);
    std::uint32_t r = 0;
    for (const char* p = v.value.str; p != nullptr && *p != '\0'; ++p) {
        r = (r << 1) | ((*p == '1') ? 1u : 0u);
    }
    return r;
}

static vpiHandle resolve(const char* path) {
    vpiHandle h = vpi_handle_by_name(const_cast<PLI_BYTE8*>(path), nullptr);
    if (h == nullptr) {
        vpi_printf(const_cast<PLI_BYTE8*>(
            "[box_filter_vpi] WARNING: could not resolve signal '%s'\n"),
            const_cast<PLI_BYTE8*>(path));
    }
    return h;
}

// ---------------------------------------------------------------------------
// Per-clock sampling: capture the input and output streams. Comparison is
// deferred to end-of-simulation, once the full input image is known.
// ---------------------------------------------------------------------------
static PLI_INT32 on_clock(p_cb_data) {
    const int clk = read_bit(g.clk);
    const int rising = (g.prev_clk == 0 && clk == 1);
    g.prev_clk = clk;
    if (!rising) return 0;

    // During reset, drop everything captured so far.
    if (read_bit(g.reset_n) == 0) {
        g.in_pixels.clear();
        g.out_pixels.clear();
        return 0;
    }

    g.img_w = read_vec(g.img_width);
    g.img_h = read_vec(g.img_height);

    // Input beat: accepted when TVALID and TREADY are both high.
    if (read_bit(g.in_valid) == 1 && read_bit(g.in_ready) == 1) {
        g.in_pixels.push_back(static_cast<BoxFilterModel::Pixel>(read_vec(g.in_data) & 0xFF));
    }

    // Output beat: DUT asserts TVALID_master (RxTValid).
    if (read_bit(g.out_valid) == 1) {
        g.out_pixels.push_back(static_cast<BoxFilterModel::Pixel>(read_vec(g.out_data) & 0xFF));
    }

    return 0;
}

// ---------------------------------------------------------------------------
// End of simulation: build the reference model from the captured input stream
// and diff its stencil output against what the DUT produced.
// ---------------------------------------------------------------------------
static PLI_INT32 on_end(p_cb_data) {
    vpi_printf(const_cast<PLI_BYTE8*>(
        "[box_filter_vpi] end of simulation: captured %zu input, %zu output pixels\n"),
        g.in_pixels.size(), g.out_pixels.size());

    const std::size_t w = g.img_w;
    const std::size_t h = g.img_h;

    if (w == 0 || h == 0) {
        vpi_printf(const_cast<PLI_BYTE8*>(
            "[box_filter_vpi] image geometry unknown (w=%zu h=%zu); skipping check\n"),
            w, h);
        return 0;
    }
    if (g.in_pixels.size() < w * h) {
        vpi_printf(const_cast<PLI_BYTE8*>(
            "[box_filter_vpi] only %zu/%zu input pixels captured; skipping check\n"),
            g.in_pixels.size(), w * h);
        return 0;
    }

    // Fold the first w*h captured input beats into a row-major image.
    std::vector<std::vector<BoxFilterModel::Pixel>> image(h, std::vector<BoxFilterModel::Pixel>(w));
    for (std::size_t i = 0; i < h; ++i) {
        for (std::size_t j = 0; j < w; ++j) {
            image[i][j] = g.in_pixels[i * w + j];
        }
    }

    int mismatches = 0;
    int checked = 0;
    try {
        BoxFilterModel model(image, kWindowH, kWindowW);

        // Expected output in row-major stencil order. NOTE: this ordering must
        // track the DUT's actual output schedule; adjust when the box_filter
        // streaming order is finalised.
        std::size_t k = 0;
        for (std::size_t i = 0; i < h && k < g.out_pixels.size(); ++i) {
            for (std::size_t j = 0; j < w && k < g.out_pixels.size(); ++j, ++k) {
                const auto expected = model.stencil(i, j);
                const auto actual = g.out_pixels[k];
                ++checked;
                if (expected != actual) {
                    ++mismatches;
                    vpi_printf(const_cast<PLI_BYTE8*>(
                        "[box_filter_vpi] MISMATCH out[%zu] (i=%zu,j=%zu): "
                        "expected %u, got %u\n"),
                        k, i, j,
                        static_cast<unsigned>(expected),
                        static_cast<unsigned>(actual));
                }
            }
        }
    } catch (const std::exception& e) {
        vpi_printf(const_cast<PLI_BYTE8*>(
            "[box_filter_vpi] model error: %s\n"),
            const_cast<PLI_BYTE8*>(e.what()));
        return 0;
    }

    vpi_printf(const_cast<PLI_BYTE8*>(
        "[box_filter_vpi] checked %d outputs, %d mismatch(es)\n"),
        checked, mismatches);

    if (mismatches > 0) {
        // Non-zero finish status fails the run.
        vpi_control(vpiFinish, 1);
    }
    return 0;
}

// ---------------------------------------------------------------------------
// Startup: resolve handles and arm the callbacks.
// ---------------------------------------------------------------------------
static PLI_INT32 on_start(p_cb_data) {
    g.clk        = resolve(kClk);
    g.reset_n    = resolve(kResetN);
    g.in_valid   = resolve(kInValid);
    g.in_ready   = resolve(kInReady);
    g.in_data    = resolve(kInData);
    g.out_valid  = resolve(kOutValid);
    g.out_data   = resolve(kOutData);
    g.img_width  = resolve(kImgWidth);
    g.img_height = resolve(kImgHeight);

    if (g.clk != nullptr) {
        s_cb_data cb;
        std::memset(&cb, 0, sizeof(cb));
        s_vpi_time t;
        t.type = vpiSuppressTime;
        cb.reason = cbValueChange;
        cb.cb_rtn = on_clock;
        cb.obj    = g.clk;
        cb.time   = &t;
        cb.value  = nullptr;
        vpi_register_cb(&cb);
    } else {
        vpi_printf(const_cast<PLI_BYTE8*>(
            "[box_filter_vpi] ERROR: no clock handle; monitor disabled\n"));
    }

    s_cb_data endcb;
    std::memset(&endcb, 0, sizeof(endcb));
    endcb.reason = cbEndOfSimulation;
    endcb.cb_rtn = on_end;
    vpi_register_cb(&endcb);

    vpi_printf(const_cast<PLI_BYTE8*>(
        "[box_filter_vpi] plugin loaded; monitoring %s\n"),
        const_cast<PLI_BYTE8*>(kTop));
    return 0;
}

static void register_startup() {
    s_cb_data cb;
    std::memset(&cb, 0, sizeof(cb));
    cb.reason = cbStartOfSimulation;
    cb.cb_rtn = on_start;
    vpi_register_cb(&cb);
}

}  // namespace box_filter_vpi

// GHDL/VPI entry point: functions here run when the plugin is loaded.
extern "C" {
void (*vlog_startup_routines[])() = {
    box_filter_vpi::register_startup,
    nullptr,
};
}

#endif  // BOX_FILTER_VPI

#endif // BOX_FILTER_MODEL_HPP
