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
`define A2MEGA_PSRAM_SPINE
`define A2MEGA_GS_ACCEL
`define A2MEGA_GS_ACCEL_ROM_BRAM
`define F65C816_MCODE_ROM
`define A2MEGA_HR_CK_SINGLE_CLOCK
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

// ESP32 menu/console text by the overlay renderer (osd_text_overlay, Apple II text page 1
// layout, the same page the video-bank path reads), not the video-bank path: the rb core
// with the video-bank OSD did not close timing (6 rolls, 0 clean, 12-05: d96d2dfa). The
// firmware is the same for both. Remove this define once the video-bank rb core closes.
`define A2MEGA_OSD_OVERLAY
