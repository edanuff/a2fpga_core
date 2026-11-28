// a2mega PSRAM test, Tang Mega 138K SOM (GW5AST-138B), CASCADE experiment
// (2026-11-28): the full core's clock plan on this die needs the PSRAM PLL
// referenced by the board PLL's FRACTIONAL 54 MHz (675 MHz VCO / 12.5, the
// only 54 this die can make from the 50 MHz crystal). Nobody has measured
// whether that reference's period wobble (alternating 12/13 VCO cycles at
// 13.5 MHz) survives the second PLL's loop filter as PSRAM capture jitter.
// This build keeps the proven CK 90 / logic 45 rates but takes them from a
// second PLL locked to the fractional 54 (VCO 1080 = 54 x 20, /24 = 45,
// /12 = 90, 90 deg = 3 VCO cycles), so the BIST error count and the
// calibration eye width compare directly with the crystal-fed CK 90 run
// (plan section 6: 0 errors / 121 M words, clean taps 192-248 and 0-8).
`define PSRAM_TEST_138B
`define PSRAM_TEST_138B_CASC
`define PT_PROTOCOL 2
`define PT_CK_MHZ 90
`define PT_IDIV   1
`define PT_MDIV   20
`define PT_OD_LOG 24
`define PT_OD_MEM 12
`define PT_PE_C   3
`define PT_PE_F   0
