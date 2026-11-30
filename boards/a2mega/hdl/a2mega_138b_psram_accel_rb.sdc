// Timing constraints — a2mega FULL CORE on the PSRAM SPINE, GW5AST-138B,
// 1.0a5 (a2mega_138B_1_0a5_psram_accel.gprj: the spine, the DDR3 IP as the S7 accelerator's memory). Derived from a2mega_138b.sdc:
// the board PLL (fractional 54 MHz clk_logic) and the DDR3 clocks are
// gone; clk_logic / clk_mem / clk_mem_90 come from the HyperRAM PLL
// (i_hr_pll) referenced by the DP quad's 135 MHz oscillator.

// Board crystal — 50 MHz (PLL_INIT calibration, DP mgmt PLL, GS PLL)
create_clock -name clk -period 20 -waveform {0 10} [get_ports {clk}]

// 135 MHz DP reference, exported by the GTR12 quad to the fabric
// (FABRIC_CMU_CK_REF_O -> dp_transmitter refclk_out -> i_hr_pll clkin)
create_clock -name refclk135 -period 7.407 -waveform {0 3.703} [get_pins {i_dp/i_transceiver_bank/i_dp_serdes/i_dp_serdes_138b/gtr12_quad_inst0/FABRIC_CMU_CK_REF_O}]

// HyperRAM PLL: VCO 1080 = 135/2 x 16; CLKOUT0 /20 = 54 MHz clk_logic
// (INTEGER — 18.519 ns, no 56.25 MHz fractional worst case any more),
// CLKOUT1 /10 = 108 MHz CK, CLKOUT2 = CK + 90 deg. One PLL, one group:
// the controller's clk_mem <-> clk paths are real synchronous paths.
create_clock -name clk_logic  -period 18.519 -waveform {0 9.259}     [get_pins {i_hr_pll/u_pll/PLL_inst/CLKOUT0}]
create_clock -name clk_mem    -period 9.259  -waveform {0 4.630}     [get_pins {i_hr_pll/u_pll/PLL_inst/CLKOUT1}]
create_clock -name clk_mem_90 -period 9.259  -waveform {2.315 6.944} [get_pins {i_hr_pll/u_pll/PLL_inst/CLKOUT2}]
// the PSRAM CK pin, forwarded from clk_mem_90 by ODDR u_ck (write-pin constraints at the end)
create_generated_clock -name hr_ck_pin -source [get_pins {i_hr_pll/u_pll/PLL_inst/CLKOUT2}] -master_clock clk_mem_90 -multiply_by 1 [get_ports {hr_ck}]

// DDR3 (kept beside the spine for the accelerator): 27 MHz board-PLL tap
// -> pll_ddr3 324 MHz -> the IP's 81 MHz app clock. The board PLL's
// fractional 54 MHz output drives nothing in this build.
create_generated_clock -name clk_pixel -source [get_ports {clk}] -master_clock clk -divide_by 50 -multiply_by 27 [get_pins {u_board_plls/clocks_pll/u_pll/PLL_inst/CLKOUT2}]
create_clock -name clk4x -period 3.086 -waveform {0 1.543} [get_pins {u_board_plls/pll_ddr3_inst/u_pll/PLL_inst/CLKOUT2}]
create_clock -name clk1x -period 12.346 -waveform {0 6.173} [get_pins {u_ddr3/gw3_top/u_ddr_phy_top/fclkdiv/CLKOUT}]

// Quasi-static IODELAY code (changes only during calibration, followed by
// a settle wait before any capture is used)
set_false_path -from [get_regs {i_hr_ctrl/dly_code*}]

// ---------------------------------------------------------------------
// DisplayPort clocks (unchanged from a2mega_138b.sdc)
// ---------------------------------------------------------------------
create_clock -name clk100 -period 10.000 -waveform {0 5.000} [get_pins {i_mgmt_pll/u_pll/PLL_inst/CLKOUT0}]
create_clock -name clk_sym -period 7.407 -waveform {0 3.703} [get_pins {i_dp/i_transceiver_bank/i_dp_serdes/i_dp_serdes_138b/gtr12_quad_inst0/LANE2_PCS_TX_O_FABRIC_CLK}]
create_clock -name clk_pix -period 6.734 -waveform {0 3.367} [get_pins {i_dp/i_pixel_pll/u_pll/PLL_inst/CLKOUT0}]
// cm_life: 60 MHz nominal RC clock, 66 MHz fast-corner guard (measured
// 2026-08-31, see a2mega_138b.sdc)
create_clock -name cm_life -period 15.0 [get_pins {i_dp/i_transceiver_bank/i_dp_serdes/i_dp_serdes_138b/gtr12_quad_inst0/FABRIC_CM_LIFE_CLK_O}]

// ---------------------------------------------------------------------
// Clock groups. Every cross-domain exchange goes through async FIFOs or
// 2FF synchronisers (framebuffer write clk_logic -> read clk_pix; DP
// pixel CDC clk_pix -> clk_sym; quasi-static debug/OSD CDC).
// ---------------------------------------------------------------------
set_clock_groups -asynchronous -group [get_clocks {clk}] -group [get_clocks {refclk135}] -group [get_clocks {clk_logic clk_mem clk_mem_90 hr_ck_pin}] -group [get_clocks {clk100}] -group [get_clocks {clk_pix}] -group [get_clocks {clk_sym}] -group [get_clocks {cm_life}] -group [get_clocks {clk_pixel}] -group [get_clocks {clk4x}] -group [get_clocks {clk1x}]

// UPAR arbiter multicycles — VENDOR-SANCTIONED: this exact exception set
// (same register names) appears in Gowin's own PCIe reference project SDC
// (via the gowin-serdes RE analysis, docs/gowin_serdes_re_findings.md
// section 3.2). Semantics: addr/wrdata/strb are latched at the end of
// JUDG_ADDR and held stable through the whole UPAR_EN handshake; wren/rden
// are registered — the *_s1 capture registers see multi-cycle-stable data
// by construction. This retires the cm_life wren->CE path family that
// dominated the 138B timing reports.
set_multicycle_path 2 -setup -from [get_pins {i_dp/i_transceiver_bank/i_dp_serdes/i_dp_serdes_138b/upar_arbiter_wrap_dp_serdes_inst/u_upar_arbiter/upar_wren_o_s1/Q}]
set_multicycle_path 1 -hold  -from [get_pins {i_dp/i_transceiver_bank/i_dp_serdes/i_dp_serdes_138b/upar_arbiter_wrap_dp_serdes_inst/u_upar_arbiter/upar_wren_o_s1/Q}]
set_multicycle_path 2 -setup -from [get_pins {i_dp/i_transceiver_bank/i_dp_serdes/i_dp_serdes_138b/upar_arbiter_wrap_dp_serdes_inst/u_upar_arbiter/upar_rden_o_s1/Q}]
set_multicycle_path 1 -hold  -from [get_pins {i_dp/i_transceiver_bank/i_dp_serdes/i_dp_serdes_138b/upar_arbiter_wrap_dp_serdes_inst/u_upar_arbiter/upar_rden_o_s1/Q}]
set_multicycle_path 2 -setup -from [get_pins {i_dp/i_transceiver_bank/i_dp_serdes/i_dp_serdes_138b/gtr12_upar_inst/UPAR_READY_S}]
set_multicycle_path 1 -hold  -from [get_pins {i_dp/i_transceiver_bank/i_dp_serdes/i_dp_serdes_138b/gtr12_upar_inst/UPAR_READY_S}]
set_multicycle_path 2 -setup -to [get_pins {i_dp/i_transceiver_bank/i_dp_serdes/i_dp_serdes_138b/upar_arbiter_wrap_dp_serdes_inst/u_upar_arbiter/upar_addr_o_*_s1/D}]
set_multicycle_path 1 -hold  -to [get_pins {i_dp/i_transceiver_bank/i_dp_serdes/i_dp_serdes_138b/upar_arbiter_wrap_dp_serdes_inst/u_upar_arbiter/upar_addr_o_*_s1/D}]
set_multicycle_path 2 -setup -to [get_pins {i_dp/i_transceiver_bank/i_dp_serdes/i_dp_serdes_138b/upar_arbiter_wrap_dp_serdes_inst/u_upar_arbiter/upar_strb_o_*_s1/D}]
set_multicycle_path 1 -hold  -to [get_pins {i_dp/i_transceiver_bank/i_dp_serdes/i_dp_serdes_138b/upar_arbiter_wrap_dp_serdes_inst/u_upar_arbiter/upar_strb_o_*_s1/D}]
set_multicycle_path 2 -setup -to [get_pins {i_dp/i_transceiver_bank/i_dp_serdes/i_dp_serdes_138b/upar_arbiter_wrap_dp_serdes_inst/u_upar_arbiter/upar_wrdata_o_*_s1/D}]
set_multicycle_path 1 -hold  -to [get_pins {i_dp/i_transceiver_bank/i_dp_serdes/i_dp_serdes_138b/upar_arbiter_wrap_dp_serdes_inst/u_upar_arbiter/upar_wrdata_o_*_s1/D}]

// ---------------------------------------------------------------------
// Durability margin (timing campaign round 2, 2026-09-05): 0.5 ns setup
// uncertainty on every fabric clock; reported slack is after it. Do not
// remove to "fix" a violation.
// ---------------------------------------------------------------------
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk100}]
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk_sym}]
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk_pix}]
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk_logic}]
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk_mem}]
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk_mem_90}]

// ---------------------------------------------------------------------
// IIgs CPU socket (hdl/twgs/gs_socket.sdc is the reference copy).
// gs_ph2 = the FPI's PHI2 at the socket: 2.86 MHz fast cycle, ~140 ns
// low / ~209 ns high; the 65C816 core is clocked by its inversion (active
// edge = the fall).  Period = the FAST cycle; sync/slow cycles only add
// slack.  AB17 is not a dedicated clock ball on 1.0a3 - PnR routes the
// clock generically, which is expected and harmless at 2.86 MHz.
// clk_gs = the socket's own ~110 MHz sequencer PLL (kept off clk100,
// whose AUX ladder is on the knife edge).  With it the 8 PRIMARY clock
// nets are all used and gs_ph2 takes a long-wire net - fine at 2.86 MHz.
// Both are asynchronous to everything else: the crossings are a two-flop
// toggle sync, quasi-static control/telemetry, and the core's quasi-static
// outputs sampled >= 2 clk_gs after the fall by design (gs_socket_phy
// OUT_DELAY; the core's longest path bounds its output settle at ~27 ns -
// keep OUT_DELAY >= 2).
// ---------------------------------------------------------------------
create_clock -name gs_ph2 -period 349.0 -waveform {209.4 349.0} [get_ports {gs_ph2}]
// 105 MHz accelerator clock (gowin_acc_pll): 110 did not hold with the DDR3
create_clock -name clk_gs -period 9.524 -waveform {0 4.762} [get_pins {i_gs_pll/u_pll/PLL_inst/CLKOUT0}]
set_clock_groups -asynchronous -group [get_clocks {gs_ph2}] -group [get_clocks {clk_gs}] -group [get_clocks {clk100}] -group [get_clocks {clk}] -group [get_clocks {clk_logic clk_mem clk_mem_90 hr_ck_pin}] -group [get_clocks {refclk135}] -group [get_clocks {clk_pix}] -group [get_clocks {clk_sym}] -group [get_clocks {cm_life}] -group [get_clocks {clk_pixel}] -group [get_clocks {clk4x}] -group [get_clocks {clk1x}]
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk_gs}]

// ---------------------------------------------------------------------
// S7 accelerator exceptions (hdl/accel_only/accel_only_138b.sdc, verbatim:
// the two-clk step, the near block memories, the broker's registers; the far-memory
// (mram/mrom, ram_sel/rom_sel) exceptions are gone with FAR_DDR: no such objects)
// ---------------------------------------------------------------------
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_cpu/* u_acc/u_cpu/MCode/* u_acc/u_cpu/AddrGen/*}] -to [get_regs {u_acc/u_cpu/* u_acc/u_cpu/MCode/* u_acc/u_cpu/AddrGen/*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_cpu/* u_acc/u_cpu/MCode/* u_acc/u_cpu/AddrGen/*}] -to [get_regs {u_acc/u_cpu/* u_acc/u_cpu/MCode/* u_acc/u_cpu/AddrGen/*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_cpu/* u_acc/u_cpu/MCode/* u_acc/u_cpu/AddrGen/*}] -to [get_pins {*nmem_*_s/ADB* *nmem/bram/ADB*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_cpu/* u_acc/u_cpu/MCode/* u_acc/u_cpu/AddrGen/*}] -to [get_pins {*nmem_*_s/ADB* *nmem/bram/ADB*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_cpu/* u_acc/u_cpu/MCode/* u_acc/u_cpu/AddrGen/*}] -to [get_regs {u_acc/u_brk/ea_r* u_acc/u_brk/pl_int* u_acc/u_brk/pl_we* u_acc/u_brk/pl_vp_n* u_acc/u_brk/pl_io_int* u_acc/u_brk/nl_idx* u_acc/u_brk/nl_ok* u_acc/u_brk/nl_tk* u_acc/g_line.nlo*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_cpu/* u_acc/u_cpu/MCode/* u_acc/u_cpu/AddrGen/*}] -to [get_regs {u_acc/u_brk/ea_r* u_acc/u_brk/pl_int* u_acc/u_brk/pl_we* u_acc/u_brk/pl_vp_n* u_acc/u_brk/pl_io_int* u_acc/u_brk/nl_idx* u_acc/u_brk/nl_ok* u_acc/u_brk/nl_tk* u_acc/g_line.nlo*}]
set_multicycle_path 2 -setup -end -from [get_pins {*nmem_*_s/CLKB *nmem/bram/CLKB}] -to [get_regs {u_acc/u_cpu/* u_acc/u_cpu/MCode/* u_acc/u_cpu/AddrGen/*}]
set_multicycle_path 1 -hold  -end -from [get_pins {*nmem_*_s/CLKB *nmem/bram/CLKB}] -to [get_regs {u_acc/u_cpu/* u_acc/u_cpu/MCode/* u_acc/u_cpu/AddrGen/*}]
set_multicycle_path 2 -setup -end -from [get_pins {*nmem_*_s/CLKB *nmem/bram/CLKB}] -to [get_pins {*nmem_*_s/ADB* *nmem/bram/ADB*}]
set_multicycle_path 1 -hold  -end -from [get_pins {*nmem_*_s/CLKB *nmem/bram/CLKB}] -to [get_pins {*nmem_*_s/ADB* *nmem/bram/ADB*}]
set_multicycle_path 2 -setup -end -from [get_pins {*nmem_*_s/CLKB *nmem/bram/CLKB}] -to [get_regs {u_acc/u_brk/ea_r* u_acc/u_brk/pl_int* u_acc/u_brk/pl_we* u_acc/u_brk/pl_vp_n* u_acc/u_brk/pl_io_int* u_acc/u_brk/nl_idx* u_acc/u_brk/nl_ok* u_acc/u_brk/nl_tk* u_acc/g_line.nlo*}]
set_multicycle_path 1 -hold  -end -from [get_pins {*nmem_*_s/CLKB *nmem/bram/CLKB}] -to [get_regs {u_acc/u_brk/ea_r* u_acc/u_brk/pl_int* u_acc/u_brk/pl_we* u_acc/u_brk/pl_vp_n* u_acc/u_brk/pl_io_int* u_acc/u_brk/nl_idx* u_acc/u_brk/nl_ok* u_acc/u_brk/nl_tk* u_acc/g_line.nlo*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_brk/near_r*}] -to [get_regs {u_acc/u_cpu/* u_acc/u_cpu/MCode/* u_acc/u_cpu/AddrGen/*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_brk/near_r*}] -to [get_regs {u_acc/u_cpu/* u_acc/u_cpu/MCode/* u_acc/u_cpu/AddrGen/*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_brk/near_r*}] -to [get_pins {*nmem_*_s/ADB* *nmem/bram/ADB*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_brk/near_r*}] -to [get_pins {*nmem_*_s/ADB* *nmem/bram/ADB*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_brk/near_r*}] -to [get_regs {u_acc/u_brk/ea_r* u_acc/u_brk/pl_int* u_acc/u_brk/pl_we* u_acc/u_brk/pl_vp_n* u_acc/u_brk/pl_io_int* u_acc/u_brk/nl_idx* u_acc/u_brk/nl_ok* u_acc/u_brk/nl_tk* u_acc/g_line.nlo*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_brk/near_r*}] -to [get_regs {u_acc/u_brk/ea_r* u_acc/u_brk/pl_int* u_acc/u_brk/pl_we* u_acc/u_brk/pl_vp_n* u_acc/u_brk/pl_io_int* u_acc/u_brk/nl_idx* u_acc/u_brk/nl_ok* u_acc/u_brk/nl_tk* u_acc/g_line.nlo*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_brk/alt_q*}] -to [get_regs {u_acc/u_cpu/* u_acc/u_cpu/MCode/* u_acc/u_cpu/AddrGen/*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_brk/alt_q*}] -to [get_regs {u_acc/u_cpu/* u_acc/u_cpu/MCode/* u_acc/u_cpu/AddrGen/*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_brk/alt_q*}] -to [get_pins {*nmem_*_s/ADB* *nmem/bram/ADB*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_brk/alt_q*}] -to [get_pins {*nmem_*_s/ADB* *nmem/bram/ADB*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_brk/alt_q*}] -to [get_regs {u_acc/u_brk/ea_r* u_acc/u_brk/pl_int* u_acc/u_brk/pl_we* u_acc/u_brk/pl_vp_n* u_acc/u_brk/pl_io_int* u_acc/u_brk/nl_idx* u_acc/u_brk/nl_ok* u_acc/u_brk/nl_tk* u_acc/g_line.nlo*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_brk/alt_q*}] -to [get_regs {u_acc/u_brk/ea_r* u_acc/u_brk/pl_int* u_acc/u_brk/pl_we* u_acc/u_brk/pl_vp_n* u_acc/u_brk/pl_io_int* u_acc/u_brk/nl_idx* u_acc/u_brk/nl_ok* u_acc/u_brk/nl_tk* u_acc/g_line.nlo*}]

// ---- the mode changes only when the core steps; it selects the interrupt lines the
// core sees, which reach its registers and (through its next status) the step registers
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_brk/mode_native* u_acc/u_brk/mode_bypass*}] -to [get_regs {u_acc/u_cpu/* u_acc/u_cpu/MCode/* u_acc/u_cpu/AddrGen/*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_brk/mode_native* u_acc/u_brk/mode_bypass*}] -to [get_regs {u_acc/u_cpu/* u_acc/u_cpu/MCode/* u_acc/u_cpu/AddrGen/*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_brk/mode_native* u_acc/u_brk/mode_bypass*}] -to [get_regs {u_acc/u_brk/ea_r* u_acc/u_brk/pl_int* u_acc/u_brk/pl_we* u_acc/u_brk/pl_vp_n* u_acc/u_brk/pl_io_int* u_acc/u_brk/nl_idx* u_acc/u_brk/nl_ok* u_acc/u_brk/nl_tk* u_acc/g_line.nlo*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_brk/mode_native* u_acc/u_brk/mode_bypass*}] -to [get_regs {u_acc/u_brk/ea_r* u_acc/u_brk/pl_int* u_acc/u_brk/pl_we* u_acc/u_brk/pl_vp_n* u_acc/u_brk/pl_io_int* u_acc/u_brk/nl_idx* u_acc/u_brk/nl_ok* u_acc/u_brk/nl_tk* u_acc/g_line.nlo*}]

// ---- the interrupt lines the core sees: in fast mode held from one core step to
// the next; in native mode the pads of the PHI2 fall, in a register from the
// second clk edge after it, two clks before the step
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_brk/irq_h* u_acc/u_brk/nmi_h* u_acc/u_brk/abort_h* u_acc/u_brk/irq_e* u_acc/u_brk/nmi_e* u_acc/u_brk/abort_e*}] -to [get_regs {u_acc/u_cpu/* u_acc/u_cpu/MCode/* u_acc/u_cpu/AddrGen/*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_brk/irq_h* u_acc/u_brk/nmi_h* u_acc/u_brk/abort_h* u_acc/u_brk/irq_e* u_acc/u_brk/nmi_e* u_acc/u_brk/abort_e*}] -to [get_regs {u_acc/u_cpu/* u_acc/u_cpu/MCode/* u_acc/u_cpu/AddrGen/*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_brk/irq_h* u_acc/u_brk/nmi_h* u_acc/u_brk/abort_h* u_acc/u_brk/irq_e* u_acc/u_brk/nmi_e* u_acc/u_brk/abort_e*}] -to [get_regs {u_acc/u_brk/ea_r* u_acc/u_brk/pl_int* u_acc/u_brk/pl_we* u_acc/u_brk/pl_vp_n* u_acc/u_brk/pl_io_int* u_acc/u_brk/nl_idx* u_acc/u_brk/nl_ok* u_acc/u_brk/nl_tk* u_acc/g_line.nlo*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_brk/irq_h* u_acc/u_brk/nmi_h* u_acc/u_brk/abort_h* u_acc/u_brk/irq_e* u_acc/u_brk/nmi_e* u_acc/u_brk/abort_e*}] -to [get_regs {u_acc/u_brk/ea_r* u_acc/u_brk/pl_int* u_acc/u_brk/pl_we* u_acc/u_brk/pl_vp_n* u_acc/u_brk/pl_io_int* u_acc/u_brk/nl_idx* u_acc/u_brk/nl_ok* u_acc/u_brk/nl_tk* u_acc/g_line.nlo*}]

// ---- (stated, not relaxed) the core's clock enable is one gate behind registers,
// and reaches the core in one clk
set_max_delay 9.524 -from [get_regs {u_acc/u_brk/ce_c* u_acc/u_brk/ce_r* u_acc/u_brk/fa_c* u_acc/u_brk/fb_c* u_acc/u_brk/fh_c* u_acc/u_brk/fx_c*}] -to [get_regs {u_acc/u_cpu/* u_acc/u_cpu/MCode/* u_acc/u_cpu/AddrGen/*}]

// ---- the full decode of a step: from the step registers (and the memory-map
// switches, which change three clks and more before it is used) to its registered
// copy and the tag compare made from it, used from the step's third clk
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_brk/ea_r* u_acc/u_brk/ea_k* u_acc/u_brk/pl_int* u_acc/u_brk/pl_we* u_acc/u_brk/pl_vp_n* u_acc/u_brk/pl_io_int*}] -to [get_regs {u_acc/u_brk/aq_* u_acc/u_brk/nh_dq*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_brk/ea_r* u_acc/u_brk/ea_k* u_acc/u_brk/pl_int* u_acc/u_brk/pl_we* u_acc/u_brk/pl_vp_n* u_acc/u_brk/pl_io_int*}] -to [get_regs {u_acc/u_brk/aq_* u_acc/u_brk/nh_dq*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_brk/nl_idx*}] -to [get_regs {u_acc/u_brk/nh_dq*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_brk/nl_idx*}] -to [get_regs {u_acc/u_brk/nh_dq*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_brk/u_replica/*}] -to [get_regs {u_acc/u_brk/aq_* u_acc/u_brk/nh_dq*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_brk/u_replica/*}] -to [get_regs {u_acc/u_brk/aq_* u_acc/u_brk/nh_dq*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/cxrom*}] -to [get_regs {u_acc/u_brk/aq_* u_acc/u_brk/nh_dq*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/cxrom*}] -to [get_regs {u_acc/u_brk/aq_* u_acc/u_brk/nh_dq*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_brk/slow_q*}] -to [get_regs {u_acc/u_brk/aq_* u_acc/u_brk/nh_dq*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_brk/slow_q*}] -to [get_regs {u_acc/u_brk/aq_* u_acc/u_brk/nh_dq*}]
set_multicycle_path 2 -setup -end -from [get_pins {*nmem_*_s/CLKB *nmem/bram/CLKB}] -to [get_regs {u_acc/u_brk/nh_dq*}]
set_multicycle_path 1 -hold  -end -from [get_pins {*nmem_*_s/CLKB *nmem/bram/CLKB}] -to [get_regs {u_acc/u_brk/nh_dq*}]

// ---- what a write is made with (its address, its near-memory index and tag, and
// whether the near memory has its line): registered in every clk and used the clk
// after the write is decided - the cheap view's in the step's second clk, any other
// no sooner than the full decode is good, in its third.  From the step registers
// they are two-clk paths (from the full decode's registered copy, and from the tag
// read at the launch, one)
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_brk/ea_r* u_acc/u_brk/ea_k* u_acc/u_brk/pl_int* u_acc/u_brk/pl_we* u_acc/u_brk/pl_vp_n* u_acc/u_brk/pl_io_int*}] -to [get_regs {u_acc/u_brk/wa_r* u_acc/u_brk/widx_r* u_acc/u_brk/whit_r* u_acc/u_brk/winv_r* u_acc/u_brk/wf_r*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_brk/ea_r* u_acc/u_brk/ea_k* u_acc/u_brk/pl_int* u_acc/u_brk/pl_we* u_acc/u_brk/pl_vp_n* u_acc/u_brk/pl_io_int*}] -to [get_regs {u_acc/u_brk/wa_r* u_acc/u_brk/widx_r* u_acc/u_brk/whit_r* u_acc/u_brk/winv_r* u_acc/u_brk/wf_r*}]

// ---- the core's outputs reach the broker's other registers no sooner than the
// step's second clk: write data (registered with the write, with a socket request,
// with a posted write) and the PHY's request (the idle address during reset)
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_cpu/* u_acc/u_cpu/MCode/* u_acc/u_cpu/AddrGen/*}] -to [get_regs {u_acc/u_brk/wd_r* u_acc/u_brk/sreq_data* u_acc/u_brk/pw_data* u_acc/u_phy/*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_cpu/* u_acc/u_cpu/MCode/* u_acc/u_cpu/AddrGen/*}] -to [get_regs {u_acc/u_brk/wd_r* u_acc/u_brk/sreq_data* u_acc/u_brk/pw_data* u_acc/u_phy/*}]

// ---- a far read: its registered address is presented to the memories for two
// clks and launched in the second

// ---- ... and (gs_accel: FAR_CLKS = 2) its data has two clks from the memories'
// read ports and their block selects to the broker's register

// ---- (gs_accel NEAR_LINE) the far memories' line: the byte of it the broker takes is
// picked by a register loaded at the launch; the line goes to a register of its own,
// two clks from the memories like the byte, and the near memory is filled from that.
// And the near memory's byte is picked from its line by a register loaded when the
// core steps
set_multicycle_path 2 -setup -end -from [get_pins {*nmem_*_s/CLKB *nmem/bram/CLKB}] -to [get_regs {u_acc/u_brk/vfy_d*}]
set_multicycle_path 1 -hold  -end -from [get_pins {*nmem_*_s/CLKB *nmem/bram/CLKB}] -to [get_regs {u_acc/u_brk/vfy_d*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/g_line.nlo*}] -to [get_regs {u_acc/u_brk/vfy_d*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/g_line.nlo*}] -to [get_regs {u_acc/u_brk/vfy_d*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/g_line.nlo*}] -to [get_regs {u_acc/u_cpu/* u_acc/u_cpu/MCode/* u_acc/u_cpu/AddrGen/*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/g_line.nlo*}] -to [get_regs {u_acc/u_cpu/* u_acc/u_cpu/MCode/* u_acc/u_cpu/AddrGen/*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/g_line.nlo*}] -to [get_pins {*nmem_*_s/ADB* *nmem/bram/ADB*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/g_line.nlo*}] -to [get_pins {*nmem_*_s/ADB* *nmem/bram/ADB*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/g_line.nlo*}] -to [get_regs {u_acc/u_brk/ea_r* u_acc/u_brk/pl_int* u_acc/u_brk/pl_we* u_acc/u_brk/pl_vp_n* u_acc/u_brk/pl_io_int* u_acc/u_brk/nl_idx* u_acc/u_brk/nl_ok* u_acc/u_brk/nl_tk* u_acc/g_line.nlo*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/g_line.nlo*}] -to [get_regs {u_acc/u_brk/ea_r* u_acc/u_brk/pl_int* u_acc/u_brk/pl_we* u_acc/u_brk/pl_vp_n* u_acc/u_brk/pl_io_int* u_acc/u_brk/nl_idx* u_acc/u_brk/nl_ok* u_acc/u_brk/nl_tk* u_acc/g_line.nlo*}]

// ---- the broker's view of the core's reset changes at a PHI2-fall event; the PHY
// takes a cycle at its issue point, never sooner than two clks after one
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_brk/run_c*}] -to [get_regs {u_acc/u_phy/*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_brk/run_c*}] -to [get_regs {u_acc/u_phy/*}]

// ---- the ROM copy (gs_accel_romcopy): a byte's address and data are registered
// two clks before its write enable, which lasts two clks; a near-memory index
// is flushed for two clks
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_copy/cs* u_acc/u_copy/f_*}] -to [get_pins {*nmem_*_s/ADA* *nmem_*_s/DI* *nmem_*_s/CEA}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_copy/cs* u_acc/u_copy/f_*}] -to [get_pins {*nmem_*_s/ADA* *nmem_*_s/DI* *nmem_*_s/CEA}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_brk/held_r*}] -to [get_pins {*nmem_*_s/ADA* *nmem_*_s/DI* *nmem_*_s/CEA}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_brk/held_r*}] -to [get_pins {*nmem_*_s/ADA* *nmem_*_s/DI* *nmem_*_s/CEA}]

// ---- the telemetry word's index: quasi-static (the firmware writes it, then reads)
set_false_path -from [get_regs {gs_ti_s1*}]

// ---- (report only) one path per endpoint, for a wider view of the step paths
// than the default table

// Sample more of the placement in the timing report (node LOCs per module)

# ---- (ROM_BRAM) the ROM image's block memories, back in the accelerator: the far
# read's two-clk paths, as accel_only_138b.sdc had them (scoped to u_acc)
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_brk/ml_sel_r* u_acc/u_brk/ml_phys* u_acc/u_brk/ml_rom*}] -to [get_pins {u_acc/*mrom_*_s/ADB* u_acc/*mrom/bram/ADB*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_brk/ml_sel_r* u_acc/u_brk/ml_phys* u_acc/u_brk/ml_rom*}] -to [get_pins {u_acc/*mrom_*_s/ADB* u_acc/*mrom/bram/ADB*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_brk/ml_sel_r* u_acc/u_brk/ml_phys* u_acc/u_brk/ml_rom*}] -to [get_regs {u_acc/*rom_sel_*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_brk/ml_sel_r* u_acc/u_brk/ml_phys* u_acc/u_brk/ml_rom*}] -to [get_regs {u_acc/*rom_sel_*}]
set_multicycle_path 2 -setup -end -from [get_pins {u_acc/*mrom_*_s/CLKB u_acc/*mrom/bram/CLKB}] -to [get_regs {u_acc/u_brk/alt_q*}]
set_multicycle_path 1 -hold  -end -from [get_pins {u_acc/*mrom_*_s/CLKB u_acc/*mrom/bram/CLKB}] -to [get_regs {u_acc/u_brk/alt_q*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/*rom_sel_*}] -to [get_regs {u_acc/u_brk/alt_q*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/*rom_sel_*}] -to [get_regs {u_acc/u_brk/alt_q*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/g_far16.far_lo*}] -to [get_regs {u_acc/u_brk/alt_q*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/g_far16.far_lo*}] -to [get_regs {u_acc/u_brk/alt_q*}]
set_multicycle_path 2 -setup -end -from [get_pins {u_acc/*mrom_*_s/CLKB u_acc/*mrom/bram/CLKB}] -to [get_regs {u_acc/g_far16.fline_q*}]
set_multicycle_path 1 -hold  -end -from [get_pins {u_acc/*mrom_*_s/CLKB u_acc/*mrom/bram/CLKB}] -to [get_regs {u_acc/g_far16.fline_q*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/*rom_sel_*}] -to [get_regs {u_acc/g_far16.fline_q*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/*rom_sel_*}] -to [get_regs {u_acc/g_far16.fline_q*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_copy/rom_wa_o* u_acc/u_copy/rom_wd_o* u_acc/u_copy/rom_we_o*}] -to [get_pins {u_acc/*mrom_*_s/ADA* u_acc/*mrom_*_s/DI* u_acc/*mrom_*_s/CEA u_acc/*mrom/bram/ADA* u_acc/*mrom/bram/DI* u_acc/*mrom/bram/CEA}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_copy/rom_wa_o* u_acc/u_copy/rom_wd_o* u_acc/u_copy/rom_we_o*}] -to [get_pins {u_acc/*mrom_*_s/ADA* u_acc/*mrom_*_s/DI* u_acc/*mrom_*_s/CEA u_acc/*mrom/bram/ADA* u_acc/*mrom/bram/DI* u_acc/*mrom/bram/CEA}]

// ---------------------------------------------------------------------
// PSRAM (U10, APS6408L Xccela) write pins against CK, 2026-11-30.
// Until now only the fabric side of the PHY was timed (controller ->
// ODDR D0/D1, all clk_mem); nothing related the pins to each other, so a
// placement that put part of i_hr_ctrl in a second clock quadrant
// (clk_mem_w on PBR0 + PBR1) moved RWDS (the write data mask) against DQ
// with 0 violations and corrupted every byte-masked write (two rolls on
// 2026-11-29; calibration writes whole words, so it passed).
// Datasheet, Table 29 "DDR timing parameters" (both the -7 133 MHz and
// -9 109 MHz columns): tDS = DQ and DM input setup time 1.1 ns, tDH = DQ
// and DM input hold time 1.1 ns. RWDS is the DM during writes. The part
// is marked -3OBMx on the board; a faster grade only relaxes these.
// CK: ODDR u_ck on clk_mem_90 (D0 = ck_en, D1 = 0), so CK rises at T/4
// and falls at 3T/4 of the data cycle; DQ/RWDS: ODDRs on clk_mem, the
// first byte on the pin for clk_mem high, the second for clk_mem low
// (hyperram_phy_gw5a.sv). Centre-aligned: about T/4 = 2.31 ns each side
// against 1.1 ns needed. Board traces are taken as matched (no skew term).
// CE# (tCSP / tCHD 2.5 ns) changes only around bursts with CK gated off
// and is not constrained here.
// ---------------------------------------------------------------------
// (hr_ck_pin, the CK pin, is defined after clk_mem_90 at the top: the clock groups name it)
// Gowin's analyzer takes the generated clock's edge at its source pin with
// zero delay and does not carry it through u_ck and the output buffer to
// the pad (Required Clock Path Delay 0.000 in the 2026-11-30 reports); it
// rejects a generated clock sourced at u_ck/CLK (TA2004), has no virtual
// clocks, and its set_clock_latency -late/-early apply early to the latch
// clock in setup, the opposite of what this check needs. So CK's own path
// is folded into the output delays, per corner:
//   CK path = clk_mem_90 tree to u_ck/CLK + ODDR tC2Q + output buffer tINS
//   slow (setup): 2.414 + 1.289 + 2.819 = 6.522 ns
//   fast (hold):  0.878 + 1.930         = 2.808 ns
// The ODDR + buffer part is the same IOB cell and IO standard as DQ/RWDS
// and is read off those pins. The tree part is taken equal to clk_mem's
// tree to the DQ ODDRs in the clean placement (same PBR1 spine, adjacent
// IOBs); the u_ck/D0 reports below measure the real clk_mem_90 tree on
// every build, so check it against 2.414 / 0.878 when reading a report
// (2026-11-30, two-quadrant placement, seed 20261129230546: 2.414 / 0.886).
//   -max = tDS - CK slow = 1.1 - 6.522 = -5.422
//   -min = -tDH - CK fast = -1.1 - 2.808 = -3.908
// What the analyzer then compares is the clk_mem tree delay to the DQ/RWDS
// ODDRs: setup slack = 0.715 + (2.414 - that delay), i.e. about +0.7 ns
// for the clean placement and -0.8 ns when clk_mem spans two quadrants.
set_output_delay -clock hr_ck_pin -max -5.422 [get_ports {hr_dq[*] hr_rwds}]
set_output_delay -clock hr_ck_pin -min -3.908 [get_ports {hr_dq[*] hr_rwds}]
set_output_delay -clock hr_ck_pin -clock_fall -max -5.422 -add_delay [get_ports {hr_dq[*] hr_rwds}]
set_output_delay -clock hr_ck_pin -clock_fall -min -3.908 -add_delay [get_ports {hr_dq[*] hr_rwds}]

report_timing -setup -max_paths 400 -max_common_paths 1
// the PSRAM write pins against CK, both checks (the 400-path setup list above rarely reaches them)
report_timing -setup -to_clock [get_clocks {hr_ck_pin}] -max_paths 40 -max_common_paths 1
report_timing -hold -to_clock [get_clocks {hr_ck_pin}] -max_paths 40 -max_common_paths 1
// the clk_mem_90 tree delay to the CK ODDR (Data Required Path), assumed above as 2.414 / 0.878
report_timing -setup -to [get_pins {i_hr_ctrl/u_phy/u_ck/D0}] -max_paths 1
report_timing -hold -to [get_pins {i_hr_ctrl/u_phy/u_ck/D0}] -max_paths 1
