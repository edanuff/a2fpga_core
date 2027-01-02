// a2p25_profile.vh — build profile for boards/a2p25 (included by top.sv).
//
// ONE place for the switches that decide what this board's core carries:
// features (slot cards, audio, video options) and instrumentation (overlays,
// event logs, telemetry). The top's parameter defaults and instrument
// instances read these macros; nothing else should set them. Values below are
// the "dev" profile — exactly what this board built before this file existed.
//
// Release profile (planned): define A2_PROFILE_RELEASE (a *_defines.v listed
// first in a release .gprj, or a build.sh PROFILE=release switch once it can
// inject one) and fill the `ifdef A2_PROFILE_RELEASE block below with what
// release drops. Until then that block is empty on purpose. See
// docs/build_profiles.md for the conventions and the per-module cost table.
`ifndef A2P25_PROFILE_VH
`define A2P25_PROFILE_VH

// ---- features (GW5A-25: 96% CLS, 72% logic, 50/56 BSRAM with the two cards
// below in, 2026-11-15 — see boards/a2p25/docs/RESOURCE_AUDIT.md §8 before
// turning anything else on) ----
`define A2_FEATURE_SUPERSPRITE    0   // deferred on the GW5A-25 (resource budget); slot ID stays reserved
`define A2_FEATURE_MOCKINGBOARD   1   // back in after the 2026-11-15 BSRAM/logic pass (RESOURCE_AUDIT §8); was off for the first fit (97% CLS, placement failed)
`define A2_FEATURE_SUPERSERIAL    0   // off for logic (the device is ~97% full); displayport2 has the UART pins (G1/G2)
`define A2_FEATURE_DISK_II        1
`define A2_FEATURE_UTHERNET2      1   // W5100 buffers = 9 BSRAM; back in after the 2026-11-15 BSRAM pass (RESOURCE_AUDIT §8)
`define A2_FEATURE_HDD            1
`define A2_FEATURE_ENSONIQ        1
`define A2_FEATURE_Z80_SOFTCARD   0   // Microsoft Z80 SoftCard (T80), a DMA bus master: off until timing closes with it and it is proven on the bench (bring-up list in docs/peripheral-cards.md)
`define A2_FEATURE_SHR            1   // IIgs Super Hi-Res (vgc_gen + its framebuffer writer)
`define A2_FEATURE_VIDEX          0   // Videx VideoTerm 80-column (slot 3, Apple ][+): II variant only
`define A2_FEATURE_VIDEX_PSRAM    0   // Videx 2 KB VRAM in the HyperRAM instead of block RAM: saves 2 BSRAM for ~830 LUT and a tight CPU read-back; off (the Uthernet move made the room)
`define A2_FEATURE_U2_BUF_PSRAM   1   // Uthernet II 16 KB packet buffers in the HyperRAM instead of 8 BSRAM (both variants)

// ---- DisplayPort raster (RBR x 2 lanes, RGB 6 bpc on the wire) ----
// Horizontal total of the 1920x1080 raster; the vertical total is 1111
// (CVT-RB). The symbol clock fixes which pixel clocks are exact:
//   2080 = 135.000 MHz (81 MHz x 5/3),  58.42 Hz, 160-px blank, 93.75 % of
//          the link. Verified on dp_test 2026-12-27 (three sinks, audio).
//   2088 = 138.857 MHz (81 MHz x 12/7), 59.86 Hz, 168-px blank, 96.4 % of
//          the link. Next to the Apple's ~59.92 Hz, so the single-buffered
//          scan-out tears about as rarely as the old 60.00 Hz mode did.
//          On the card (flash) since 2026-12-27.
//   2112 = 138.857 MHz, 59.18 Hz, 192-px blank, 96.4 % of the link.
//          Blanking-margin experiment (2026-12-30); not verified on dp_test.
// The horizontal blank must stay >= 160 px: 105 px gave chirping audio
// behind HDMI converters.
// Treat 2080 as a bench mode. At 58.42 Hz the production core lost sync
// twice within about a minute of starting, on every monitor behind an HDMI
// matrix fed from the 2-lane hub, with the DisplayPort link still locked
// and its teardown counters at zero (2026-12-27). 2088 then ran for two
// hours over several restarts with no drop. Not a controlled comparison,
// but it matches the earlier experience that HDMI scalers lose sync when
// the refresh rate is pulled well below 59.94 Hz.
`define A2_DP_H_TOTAL             2088

// ---- slot clock recovery ----
// 1 = PHI1/Q3/7M through cdc_denoise (three equal samples), 0 = plain cdc.
// An Apple II+ has multi-crossing PHI1 edges; plain cdc turned them into
// extra phi0 edges and the Disk II read head, which counts 32 of them per
// nibble, ran fast: the boot ROM never found sector 0 (12-21, josh's II+).
// Denoise delays the recovered clocks ~55 ns. The IIgs has clean edges and
// samples the ~140 ns M2B0 pulse a fixed count after PHI1, so it stays 0.
`define A2_BUS_DENOISE            0
// 1 = apple_timer (hdl/bus/apple_timer.sv): an NCO locked to 7M regenerates
// PHI0/PHI1 instead of sampling them, with a 2-of-3 vote and an accept
// window on PHI1. Replaces both paths above once locked; before lock, and
// after a sustained loss, the outputs are the plain cdc path. Status at reg
// 0x79: bit0 locked, bits 7:1 lock drops since configuration (01 = healthy).
// PHASE_Q8 delays the regenerated edges in 1/256 logic ticks: 640 = 2.5
// ticks = where plain cdc put them, which this board's bus sample counts
// (ADDR/DATA/M2B0) were tuned against. 0 = true pad alignment.
`define A2_BUS_CLOCK_SYNC          0
`define A2_BUS_CLOCK_SYNC_PHASE_Q8 640

// ---- instrumentation ----
`define A2_INSTR_DEBUG_OVERLAY    0   // off since the first clean full-core fit (10-11)
`define A2_INSTR_EVENT_LOG        0   // no CPU socket; GW5A-25 failed to place with it
`define A2_INSTR_MEM_PEEK         0   // ESP32 HyperRAM read window (regs 0x34-0x3B) on its own arbiter port; ~150 FF + a 7th port (RESOURCE_AUDIT B6b). Firmware does not use it.
`define A2_INSTR_Z80_TRACE        0   // records 256 Apple cycles around the Z80 SoftCard's takeover (hdl/softcard/z80_bus_trace.sv), read with tools/z80_trace_read.py; 3 BSRAM; only with A2_FEATURE_Z80_SOFTCARD
`define A2_INSTR_TEST_MEM         0   // ESP32 SPACE 0 64-byte test memory, ~512 FF (RESOURCE_AUDIT 7.3). Firmware does not use it.
`define A2_INSTR_STATS            1   // health counters read over the ESP32 link (framebuffer, DOC, shadow, audio CDC step stats, DP symbol-error read). 0 = they read 0 and the logic behind them is not built. Off on the II variant for logic (87 % full, congested).
`define A2_INSTR_AUDIO_CDC_STATS  0   // audio CDC consumed-stream step counters (found the GW5A multiplier fault, 11-18). Off: their 16-bit compares sat in the 148.5 MHz domain and need a multicycle constraint Gowin rejects when the registers are absent, so one .sdc cannot serve both settings. Turn on only with that constraint added (see audio_sample_cdc.sv).
`define A2_DBG(x) ((`A2_INSTR_STATS != 0) ? (x) : '0)
// DIAGNOSTIC (diag/ branch, not for merge): sticky DisplayPort link and
// scan-out counters on the ESP32 link, in both variants, to tell a link fault
// from a pixel-FIFO underrun from a late framebuffer line. Read with
// `spireg` (all saturate, all cleared only by an FPGA reload):
//   0x3C / 0x3D  sink symbol errors, lane 0 / lane 1 (DPCD 0x210-0x213, summed)
//   0x3E         {start-up error burst seen, link establishes[3:0], wedge, video_live, link_established}
//                (symbol errors read in the first ~2.7 s after an establish set the flag, not the sums)
//   0x3F         pixel CDC FIFO underruns (dp_transmitter)
//   0x20         framebuffer lines not ready at scan-out
//   0x1C-0x1E    DPCD 0x202-0x204 as last read    0x1F training state
//   0x22         {locks[3:0], D-PHY symbol FIFO overflow, underflow, phy active, tx_clk alive}
//                (healthy F3; both FIFO flags are sticky)
//   last late line: 0x7C display line[7:0], 0x7D line the bank held[7:0],
//   0x21 {0000, not-first-line-of-frame, fetch running, held[8], display[8]}
// KEEP THIS INSTRUMENT. It is the only way to tell a DisplayPort link fault
// from a stream or readout fault on a card in the field, and it costs nothing
// at 0. A size pass may set it to 0; it must not delete the logic behind it
// (top.sv "A2_INSTR_DP_DIAG", framebuffer_1080p.sv dbg_nr_event_o).
// Default 0: the production builds carry none of it (measured 12-30 against
// main 53c4e65e: II variant +43 LUTs / -5 registers, IIgs variant -67 LUTs /
// -55 registers, i.e. synthesis noise). At 1 it costs about
// 380 LUTs and 340 registers on the II variant. See boards/a2p25/docs/DP_DIAG_COUNTERS.md.
`define A2_INSTR_DP_DIAG          0

// ---- variant: Apple II / II+ / //e (a2p25_ii.gprj lists hdl/a2p25_ii_defines.v
// first, which defines A2P25_VARIANT_II). The default above is the IIgs
// variant. The II variant trades the IIgs-only functions (Ensoniq DOC, SHR)
// for the cards a II/II+/IIe user wants. Same ESP32 firmware for both: the
// register map does not move, and REG_CAPABILITIES says what is present.
`ifdef A2P25_VARIANT_II
`undef  A2_FEATURE_ENSONIQ
`define A2_FEATURE_ENSONIQ        0
`undef  A2_FEATURE_SHR
`define A2_FEATURE_SHR            0
`undef  A2_INSTR_STATS
`define A2_INSTR_STATS            0
`undef  A2_BUS_DENOISE
`define A2_BUS_DENOISE            1
`undef  A2_BUS_CLOCK_SYNC
`define A2_BUS_CLOCK_SYNC          1   // 12-22: boots a //e and a II+ (Disk II, Videx, CP/M); denoise above is then unused
`ifndef A2P25_II_DROP_ONLY           // trial step A: removals only
`undef  A2_FEATURE_SUPERSPRITE
`define A2_FEATURE_SUPERSPRITE    1
`undef  A2_FEATURE_VIDEX
`define A2_FEATURE_VIDEX          1
`undef  A2_FEATURE_U2_BUF_PSRAM
`define A2_FEATURE_U2_BUF_PSRAM   1
`endif
`ifdef A2P25_II_TRIAL_NO_UTHERNET     // fit experiment only (BSRAM): not a shipping configuration
`undef  A2_FEATURE_UTHERNET2
`define A2_FEATURE_UTHERNET2      0
`endif
`endif

`ifdef A2_PROFILE_RELEASE
// Release overrides go here (undef + redefine). Empty: release == dev today.
`endif
`endif
