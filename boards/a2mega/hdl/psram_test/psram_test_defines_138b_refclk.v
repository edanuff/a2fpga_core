// a2mega PSRAM test, Tang Mega 138K SOM (GW5AST-138B), SERDES-REFERENCE
// experiment (2026-11-28): the HyperRAM PLL referenced by the board's 135 MHz
// DSC1103 LVDS oscillator, which reaches the fabric through the DP quad
// (GTR12_QUAD port FABRIC_CMU_CK_REF_O, exported by the IP wrapper as
// dp_phy_q0_ln2_refclk_o). 135 / 2 = 67.5 MHz PFD, x16 = VCO 1080 MHz,
// /10 = CK 108, /20 = logic 54: INTEGER dividers end to end, the a2p25's
// rates, no fractional reference anywhere. The 50 MHz crystal only clocks
// PLL_INIT and the refclk frequency counter (register 0x28, counts per ms,
// expect 135000 = 0x20F58).
`define PSRAM_TEST_138B
`define PSRAM_TEST_138B_REFCLK
`define PT_PROTOCOL 2
`define PT_HS_RETIME 1
`define PT_CK_MHZ 108
`define PT_IDIV   2
`define PT_MDIV   16
`define PT_OD_LOG 20
`define PT_OD_MEM 10
`define PT_PE_C   2
`define PT_PE_F   4
