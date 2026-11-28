// a2mega full core on the PSRAM spine WITH the DDR3 IP kept (1.0a5,
// GW5AST-138B): listed FIRST in a2mega_138B_1_0a5_psram_ddr3.gprj. The
// accelerator's configuration: A2MEGA_PSRAM_SPINE without A2MEGA_NO_DDR3,
// so the DDR3 IP, its reset sequencer and the board PLL stay built (the
// IP's command side idle until the 65816's expansion memory is its client).
`define A2MEGA_PSRAM_SPINE
