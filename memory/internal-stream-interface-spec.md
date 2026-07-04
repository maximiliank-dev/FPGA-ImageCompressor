---
name: internal-stream-interface-spec
description: Internal FPGA module-to-module interface spec. Lightweight AXI4-Stream subset for pixel data + memory-mapped register file for control. Read before designing any inter-module dataflow or RTL ports.
metadata:
  type: project
---

# Internal Module Interface Spec (FPGA Image Compressor)

Decided 2026-06-28. Governs how modules inside the FPGA (SPI Client, ISP,
Compressor, Memory) exchange data. Two separate transport types — keep them on
separate paths, never mix.

See also [[vhdl-testing-spec]] for how to verify these interfaces (OSVVM
AxiStream VC drives/checks the pixel stream).

## 1. Pixel data path — lightweight AXI4-Stream subset

Used for all bulk one-way pixel flow: SPI Client → ISP → Compressor → Memory →
SPI Client (return). Every pixel-path connection uses the **same** 5-signal bus
so FIFOs/adapters can be inserted anywhere.

Master (producer) → Slave (consumer) signals:

| Signal   | Dir (M→S) | Width        | Meaning |
|----------|-----------|--------------|---------|
| `tdata`  | →         | 8 bits (widenable to 16/32/64) | one pixel/byte |
| `tvalid` | →         | 1            | producer asserts: `tdata` is valid this cycle |
| `tready` | ←         | 1            | consumer asserts: can accept a transfer this cycle |
| `tlast`  | →         | 1            | **end-of-frame** marker (asserted on last pixel) |
| `tuser`  | →         | 1            | **start-of-frame** marker (asserted on first pixel) |

### Handshake rule (the only rule that matters)
A transfer occurs on a rising clock edge **iff `tvalid='1' AND tready='1'`**.
- Gives automatic backpressure: a busy consumer drops `tready`, producer stalls,
  no pixel is lost or duplicated.
- Producer must NOT wait for `tready` before asserting `tvalid` (no deadlock):
  once `tvalid` is high it stays high with stable `tdata` until the transfer
  completes.

### In-band framing (chosen over header-preamble framing)
- `tuser = '1'` on the **first** pixel of a frame (start-of-frame, SOF).
- `tlast = '1'` on the **last** pixel of a frame (end-of-frame, EOF).
- Single-pixel frame would assert both on the same beat (not expected here).
- Optionally reuse `tlast` semantics per-line later; for now `tlast` = frame end.
- Image dimensions/mode travel out-of-band via the register file (§2), latched
  before the stream starts. The stream itself stays self-delimiting via
  `tuser`/`tlast`.

### Width adaptation
SPI delivers 8 bits/beat. A width-adapter right after the SPI Client may widen
`tdata` to 16/32/64 so the internal pipeline runs wider-but-slower and outruns
the SPI link. Adapter is a normal stream-in / stream-out block.

## 2. Control & status path — memory-mapped register file

Low-rate random access, NOT carried in the pixel stream. SPI Client decodes host
command packets `[CMD][ADDR][DATA...]` into register read/writes. Other modules
read these registers as plain signals.

| Addr | Reg     | Notes |
|------|---------|-------|
| 0x00 | CTRL    | bit0 start, bit1 abort |
| 0x04 | STATUS  | bit0 busy, bit1 done, bit2 error |
| 0x08 | WIDTH   | frame width in pixels |
| 0x0C | HEIGHT  | frame height in pixels |
| 0x10 | MODE    | compression params |
| 0x14 | IN_LEN  | input byte count |
| 0x18 | OUT_LEN | output byte count |

(Register map is a starting point — extend as the compressor matures. Full
AXI4-Lite not required unless vendor IP interop is wanted.)

## 3. Dataflow topology

```
        SPI bytes          tdata/tvalid/tready/tlast/tuser
Nucleo ──► SPI Client ──► (width adapt) ──► ISP ──► Compressor ──► Memory
  ▲            │  ▲                                                   │
  │ result     │  │ register r/w (CTRL/STATUS/WIDTH/...)              │
  └────────────┘  └──────────► Register File ◄──────────────────────┘
   stream back                       ▲
                                     └── Updater / Logger / Controller
```

- SPI Client = bridge: demuxes SPI frame into (a) register accesses and
  (b) pixel stream; muxes processed stream back out.
- Memory = stream sink + stream source (frame buffer) to decouple
  receive / process / send-back when the compressor isn't purely streaming.

## 4. Open decisions (revisit when implementing compressor)
- Streaming vs. store-and-forward: line-based algos (DPCM/RLE/block-DCT) can
  process as pixels arrive with only line buffers; full-frame algos buffer in
  Memory first. Default to full-frame buffering until the algorithm is fixed.
- Final internal `tdata` width.
