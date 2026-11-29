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
`define A2MEGA_PSRAM_SPINE
`define A2MEGA_GS_ACCEL
`define A2MEGA_GS_ACCEL_ROM_BRAM
`define F65C816_MCODE_ROM
