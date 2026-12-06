// a2mega full core on the PSRAM spine with the S7 ACCELERATOR on the DDR3,
// the ROM IMAGE IN BLOCK RAM (1.0a5, GW5AST-138B): listed FIRST in
// a2mega_138B_1_0a5_psram_accel_rb.gprj.  As a2mega_psram_spine_accel_defines.v
// (A2MEGA_PSRAM_SPINE + A2MEGA_GS_ACCEL + F65C816_MCODE_ROM), plus:
//   A2MEGA_GS_ACCEL_ROM_BRAM  gs_accel ROM_BRAM: the ROM 01 image stays in its
//                             64 block RAMs (a ROM line miss = two clks), banks
//                             00/01 and the rest of the card memory on the DDR3
//                             (FAR_DDR).  The DDR3 round trip on ROM line misses
//                             cost the benchmark's two SANE tests 10-14 %
//                             (2026-11-29); the full core has 220 blocks free.
//   A2MEGA_HR_CK_SINGLE_CLOCK PSRAM CK from clk_mem + a static output delay of
//                             A2MEGA_HR_CK_DLY taps (hyperram_phy_gw5a CK_MODE 1):
//                             CK and data on one clock tree, so the write-pin
//                             timing no longer depends on where placement puts
//                             the controller (two-quadrant clk_mem, 2026-11-29).
//                             Gate: tools/hr_pin_check.py (run by build.sh).
//   A2MEGA_SLOTCAP            the slot-capture instrument (slot_capture_check, the
//                             slot-cycle counters in apple_bus / apple_memory, the
//                             fault records, OSPI window 58-60): the desktop-dashes
//                             scoreboard of 2026-12-03..05. OFF by default since
//                             12-05 (Ed: gate it out; ~2,600 LUT / 1,600 REG cost the
//                             merged cores their timing, rb 0/3 and fb 0/3). Uncomment
//                             the define below for an instrument build of this core.
`define A2MEGA_PSRAM_SPINE
`define A2MEGA_GS_ACCEL
`define A2MEGA_GS_ACCEL_ROM_BRAM
`define F65C816_MCODE_ROM
`define A2MEGA_HR_CK_SINGLE_CLOCK
// `define A2MEGA_SLOTCAP
// 164 taps: the 2026-12-04 build measured 184 taps as 3.120 ns (slow) /
// 2.080 ns (fast); 164 centres the CK-to-data offset in tDS..T/2-tDH
// (1.1..3.53 ns) at both corners, about 0.75 ns each side.
`define A2MEGA_HR_CK_DLY 164

// Slot-capture scoreboard (window 58/59/60, slot_capture_check; the 2026-11-29..12-05
// desktop-dashes instrument). Off: the dashes were the socket's issue point, fixed by the
// issue-delay-0 default, and with the video-bank OSD the instrumented core no longer closes
// timing (farm f394a4f1: 30/72/50 violations). Define it again only to rebuild the
// instrument; the PSRAM read-eye bytes in window 58 stay without it.
// `define A2MEGA_SLOTCAP

// DP 8b/10b lanes in precompute form (lane_encoder_8b10b PRECOMP): both disparity
// versions of each word are registered a stage early, so the clk_sym disparity loop
// is one 2:1 mux (sym_q -> tx_code missed by up to 0.58 ns on some rb rolls). Same
// code stream, one more symbol clock of latency on every lane.
`define DP_ENC_PRECOMP
