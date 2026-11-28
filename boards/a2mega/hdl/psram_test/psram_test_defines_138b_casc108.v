// a2mega PSRAM test, Tang Mega 138K SOM (GW5AST-138B), CASCADE experiment
// (2026-11-28): the full core's clock plan on this die needs the PSRAM PLL
// referenced by the board PLL's FRACTIONAL 54 MHz (675 MHz VCO / 12.5, the
// only 54 this die can make from the 50 MHz crystal). Nobody has measured
// whether that reference's period wobble (alternating 12/13 VCO cycles at
// 13.5 MHz) survives the second PLL's loop filter as PSRAM capture jitter.
// This build is the full-core target: CK 108 / logic 54 from the second PLL
// (VCO 1080 = 54 x 20, /20 = 54, /10 = 108, 90 deg = 2.5 VCO cycles) with the
// controller's retimed done handshake (HS_RETIME), the a2p25's rates on the
// 138B die. Compare with the CK 90 cascade build (psram_test_defines_138b_casc.v).
`define PSRAM_TEST_138B
`define PSRAM_TEST_138B_CASC
`define PT_PROTOCOL 2
`define PT_HS_RETIME 1
`define PT_CK_MHZ 108
`define PT_IDIV   1
`define PT_MDIV   20
`define PT_OD_LOG 20
`define PT_OD_MEM 10
`define PT_PE_C   2
`define PT_PE_F   4
