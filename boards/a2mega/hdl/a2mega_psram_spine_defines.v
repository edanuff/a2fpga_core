// a2mega full core on the PSRAM spine (1.0a5, GW5AST-138B): listed FIRST
// in a2mega_138B_1_0a5_psram.gprj. Two independent switches in hdl/top.sv:
//
//   A2MEGA_PSRAM_SPINE  memory spine (framebuffer, shadow memory, DOC) on
//                       hyperram_ctrl + hyperram_ports_if (the a2p25
//                       arrangement, a2p25 port priorities, baseline DOC
//                       through doc_fetch_cache); every core clock from the
//                       HyperRAM PLL referenced by the DP quad's 135 MHz
//                       oscillator (integer 54 MHz clk_logic, 108 MHz CK).
//   A2MEGA_NO_DDR3      omit the DDR3 IP, the board PLL, the USB and DDR3
//                       PLLs; DDR3 pins tied idle (same .cst balls).
//
// This first build sets both. The accelerator build (65816 + DDR3 as its
// own memory, docs/a2mega_hyperram_transwarp_plan) sets only
// A2MEGA_PSRAM_SPINE: the DDR3 IP, its reset sequencer and the board PLL
// stay built, with the IP's command side idle until the 65816 client lands.
`define A2MEGA_PSRAM_SPINE
`define A2MEGA_NO_DDR3
