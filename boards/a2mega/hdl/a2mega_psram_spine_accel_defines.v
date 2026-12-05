// a2mega full core on the PSRAM spine with the S7 ACCELERATOR on the DDR3
// (1.0a5, GW5AST-138B): listed FIRST in a2mega_138B_1_0a5_psram_accel.gprj.
//   A2MEGA_PSRAM_SPINE  slot side (framebuffer, shadow, DOC) on the PSRAM
//   A2MEGA_GS_ACCEL     gs_accel (the fast 65C816, broker, near memory,
//                       expansion banks + Mega II RAM copy on the DDR3)
//                       in place of the S6 gs_socket_ctl; 105 MHz
//   F65C816_MCODE_ROM   the fast core's microcode in a ROM (accel_only)
// The DDR3 IP, its sequencer and the board PLL are built (no
// A2MEGA_NO_DDR3); the DDR3's only client is the accelerator.
`define A2MEGA_PSRAM_SPINE
`define A2MEGA_GS_ACCEL
`define F65C816_MCODE_ROM
