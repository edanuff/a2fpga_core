// Timing constraints — a2mega FULL CORE on the PSRAM SPINE, GW5AST-138B,
// 1.0a5 (a2mega_138B_1_0a5_psram_ddr3.gprj: the spine WITH the DDR3 IP kept). Derived from a2mega_138b.sdc:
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
set_clock_groups -asynchronous -group [get_clocks {clk}] -group [get_clocks {refclk135}] -group [get_clocks {clk_logic clk_mem clk_mem_90}] -group [get_clocks {clk100}] -group [get_clocks {clk_pix}] -group [get_clocks {clk_sym}] -group [get_clocks {cm_life}] -group [get_clocks {clk_pixel}] -group [get_clocks {clk4x}] -group [get_clocks {clk1x}]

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
create_clock -name clk_gs -period 9.091 -waveform {0 4.545} [get_pins {i_gs_pll/u_pll/PLL_inst/CLKOUT0}]
set_clock_groups -asynchronous -group [get_clocks {gs_ph2}] -group [get_clocks {clk_gs}] -group [get_clocks {clk100}] -group [get_clocks {clk}] -group [get_clocks {clk_logic clk_mem clk_mem_90}] -group [get_clocks {refclk135}] -group [get_clocks {clk_pix}] -group [get_clocks {clk_sym}] -group [get_clocks {cm_life}] -group [get_clocks {clk_pixel}] -group [get_clocks {clk4x}] -group [get_clocks {clk1x}]
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk_gs}]
