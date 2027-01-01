// Timing constraints — a2mega FULL CORE on the PSRAM SPINE, GW5AST-138B,
// 1.0a5 (a2mega_138B.gprj: the spine, the DDR3 IP as the S7 accelerator's memory). Derived from the 1.0a3 DDR3-spine constraints:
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
// (CK_MODE 1: clk_mem_90 has no loads; the PSRAM write pins are checked at the end)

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
// (clk100 is gone: the DisplayPort management domain runs on the 50 MHz
// oscillator clock `clk` since 2026-12-10; i_mgmt_pll is not instantiated.)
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
set_clock_groups -asynchronous -group [get_clocks {clk}] -group [get_clocks {refclk135}] -group [get_clocks {clk_logic clk_mem clk_mem_90}] -group [get_clocks {clk_pix}] -group [get_clocks {clk_sym}] -group [get_clocks {cm_life}] -group [get_clocks {clk_pixel}] -group [get_clocks {clk4x}] -group [get_clocks {clk1x}]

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
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk}]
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
// clk_gs = the socket's own sequencer PLL (kept off clk100,
// whose AUX ladder is on the knife edge).  With it the 8 PRIMARY clock
// nets are all used and gs_ph2 takes a long-wire net - fine at 2.86 MHz.
// Both are asynchronous to everything else: the crossings are a two-flop
// toggle sync, quasi-static control/telemetry, and the core's quasi-static
// outputs sampled >= 2 clk_gs after the fall by design (gs_socket_phy
// OUT_DELAY; the core's longest path bounds its output settle at ~27 ns -
// keep OUT_DELAY >= 2).  (That sentence is the S6 socket build's, whose
// core runs on PHI2; the accelerator's core runs on clk_gs, its PHY has
// OUT_DELAY 1 and its paths are constrained in the S7 block below.)
// ---------------------------------------------------------------------
create_clock -name gs_ph2 -period 349.0 -waveform {209.4 349.0} [get_ports {gs_ph2}]
// 120 MHz accelerator clock (top.sv GS_CLK_MDIV 24; 60 MHz steps).  The
// builds from 2026-12-30 had 115 MHz here (period 8.696).  This period is
// also the constraint of the fall-back rates (A2MEGA_GS_ACCEL_115 / _110 /
// _105 / _100), which it over-constrains.  It is a period for the tool's
// commercial-grade delay data (GowinIDE V1.9.12.02 and later: junction
// 0-85 C, core >= 0.873 V); the industrial-grade figures the older tools
// used for this part hold about 105 MHz.  To build a fall-back rate at its
// own period, BOTH change together: the define in
// hdl/a2mega_138b_defines.v (the PLL), and here the period, the waveform
// and the max delay below.  For 115 MHz that is A2MEGA_GS_ACCEL_115 with
// period 8.696, waveform {0 4.348} and max delay 8.696; for the older delay
// data, A2MEGA_GS_ACCEL_105 with 9.524, {0 4.762} and 9.524.  The period
// alone, with the PLL left at 120 MHz, would sign off a clock the design
// does not run at.
// (boards/a2mega/docs/gs_socket_s7_accel_only_build.md, sections 3s and 3t)
create_clock -name clk_gs -period 8.333 -waveform {0 4.167} [get_pins {i_gs_pll/u_pll/PLL_inst/CLKOUT0}]
set_clock_groups -asynchronous -group [get_clocks {gs_ph2}] -group [get_clocks {clk_gs}] -group [get_clocks {clk}] -group [get_clocks {clk_logic clk_mem clk_mem_90}] -group [get_clocks {refclk135}] -group [get_clocks {clk_pix}] -group [get_clocks {clk_sym}] -group [get_clocks {cm_life}] -group [get_clocks {clk_pixel}] -group [get_clocks {clk4x}] -group [get_clocks {clk1x}]
// 1.05 ns here, against the 0.5 ns of the other fabric clocks.  The pass line for
// this clock is the same 0.5 ns: reported clk_gs slack is after the 1.05, so a
// build passes when that slack is -0.55 ns or more, and a report that lists
// clk_gs violations smaller than that is a pass.  The placer stops at the line
// it is given: asked for 0.5 or 0.65 it leaves about one placement in ten of
// this clock under 0.5, asked for 1.05 none of those placed so far (section 3t).
set_clock_uncertainty 1.05 -setup -from [get_clocks {clk_gs}]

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
// and reaches the core in one clk (= the clk_gs period above)
set_max_delay 8.333 -from [get_regs {u_acc/u_brk/ce_c* u_acc/u_brk/ce_r* u_acc/u_brk/fa_c* u_acc/u_brk/fb_c* u_acc/u_brk/fh_c* u_acc/u_brk/fx_c*}] -to [get_regs {u_acc/u_cpu/* u_acc/u_cpu/MCode/* u_acc/u_cpu/AddrGen/*}]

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

// ---- the HyperRAM read-eye calibration readout (top.sv dbg_slotcap_cal_s0 /
// _s1): quasi-static status from the controller's clk_mem registers into a
// two-flop synchronizer in clk_logic. The first stage is what the second
// flop is there for; timed, it missed hold by 0.018 ns in two of three
// rolls on 2026-12-29 (i_hr_ctrl/arr_cyc_3 -> dbg_slotcap_cal_s0_4).
set_false_path -to [get_regs {dbg_slotcap_cal_s0*}]

// ---- (report only) one path per endpoint, for a wider view of the step paths
// than the default table

// Sample more of the placement in the timing report (node LOCs per module)

# ---- (FAR_BRAM) both far memories' block memories, back in the accelerator: banks
# 00/01 (mram) and the ROM image (mrom), back in the accelerator: the far
# read's two-clk paths, as accel_only_138b.sdc had them (scoped to u_acc)
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_brk/ml_sel_r* u_acc/u_brk/ml_phys* u_acc/u_brk/ml_rom*}] -to [get_pins {u_acc/*mram_*_s/ADB* u_acc/*mrom_*_s/ADB* u_acc/*mram/bram/ADB* u_acc/*mrom/bram/ADB*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_brk/ml_sel_r* u_acc/u_brk/ml_phys* u_acc/u_brk/ml_rom*}] -to [get_pins {u_acc/*mram_*_s/ADB* u_acc/*mrom_*_s/ADB* u_acc/*mram/bram/ADB* u_acc/*mrom/bram/ADB*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_brk/ml_sel_r* u_acc/u_brk/ml_phys* u_acc/u_brk/ml_rom*}] -to [get_regs {u_acc/*ram_sel_* u_acc/*rom_sel_*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_brk/ml_sel_r* u_acc/u_brk/ml_phys* u_acc/u_brk/ml_rom*}] -to [get_regs {u_acc/*ram_sel_* u_acc/*rom_sel_*}]
set_multicycle_path 2 -setup -end -from [get_pins {u_acc/*mram_*_s/CLKB u_acc/*mrom_*_s/CLKB u_acc/*mram/bram/CLKB u_acc/*mrom/bram/CLKB}] -to [get_regs {u_acc/u_brk/alt_q*}]
set_multicycle_path 1 -hold  -end -from [get_pins {u_acc/*mram_*_s/CLKB u_acc/*mrom_*_s/CLKB u_acc/*mram/bram/CLKB u_acc/*mrom/bram/CLKB}] -to [get_regs {u_acc/u_brk/alt_q*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/*ram_sel_* u_acc/*rom_sel_*}] -to [get_regs {u_acc/u_brk/alt_q*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/*ram_sel_* u_acc/*rom_sel_*}] -to [get_regs {u_acc/u_brk/alt_q*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/g_far16.far_lo*}] -to [get_regs {u_acc/u_brk/alt_q*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/g_far16.far_lo*}] -to [get_regs {u_acc/u_brk/alt_q*}]
set_multicycle_path 2 -setup -end -from [get_pins {u_acc/*mram_*_s/CLKB u_acc/*mrom_*_s/CLKB u_acc/*mram/bram/CLKB u_acc/*mrom/bram/CLKB}] -to [get_regs {u_acc/g_far16.fline_q*}]
set_multicycle_path 1 -hold  -end -from [get_pins {u_acc/*mram_*_s/CLKB u_acc/*mrom_*_s/CLKB u_acc/*mram/bram/CLKB u_acc/*mrom/bram/CLKB}] -to [get_regs {u_acc/g_far16.fline_q*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/*ram_sel_* u_acc/*rom_sel_*}] -to [get_regs {u_acc/g_far16.fline_q*}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/*ram_sel_* u_acc/*rom_sel_*}] -to [get_regs {u_acc/g_far16.fline_q*}]
set_multicycle_path 2 -setup -end -from [get_regs {u_acc/u_copy/rom_wa_o* u_acc/u_copy/rom_wd_o* u_acc/u_copy/rom_we_o*}] -to [get_pins {u_acc/*mrom_*_s/ADA* u_acc/*mrom_*_s/DI* u_acc/*mrom_*_s/CEA u_acc/*mrom/bram/ADA* u_acc/*mrom/bram/DI* u_acc/*mrom/bram/CEA}]
set_multicycle_path 1 -hold  -end -from [get_regs {u_acc/u_copy/rom_wa_o* u_acc/u_copy/rom_wd_o* u_acc/u_copy/rom_we_o*}] -to [get_pins {u_acc/*mrom_*_s/ADA* u_acc/*mrom_*_s/DI* u_acc/*mrom_*_s/CEA u_acc/*mrom/bram/ADA* u_acc/*mrom/bram/DI* u_acc/*mrom/bram/CEA}]

// ---------------------------------------------------------------------
// PSRAM (U10, APS6408L Xccela) write pins against CK.
// Datasheet, Table 29 "DDR timing parameters" (both the -7 133 MHz and
// -9 109 MHz columns): tDS = DQ and DM input setup time 1.1 ns, tDH = DQ
// and DM input hold time 1.1 ns. RWDS is the DM during writes. The part
// is marked -3OBMx on the board; a faster grade only relaxes these.
//
// This core builds the PHY in CK_MODE 1 (A2MEGA_HR_CK_SINGLE_CLOCK):
// CK, DQ, RWDS and CS# all leave ODDRs clocked by clk_mem, and CK alone
// goes through a static IODELAY of A2MEGA_HR_CK_DLY taps that centres it
// (T/4 = 2.315 ns) on each byte. CK-to-data offset = IODELAY + same-bank
// clock-tree skew + ODDR/buffer differences; the clk_mem tree delay itself
// is common to both and cancels. In CK_MODE 0 (CK on clk_mem_90, two
// trees), clk_mem spreading over two quadrants moved every data and mask
// pin 1.5 ns late against CK and corrupted byte-masked writes
// (2026-11-29); 0926b3c8 caught that with a generated clock on hr_ck and
// CK's path folded into constant output delays. That form cannot check
// CK_MODE 1: the constants would hold CK still while clk_mem's tree moved,
// and would reject exactly the placements this mode makes safe. Gowin does
// not propagate a generated clock through the ODDR and output buffer, has
// no virtual clocks, and rejects a generated clock sourced at an internal
// pin (TA2004), so the relation between pins is computed outside the
// analyzer:
//   - every PSRAM output pin gets a probe output delay against clk_mem
//     that cannot fail (-max -T: required 2T after launch; -min 0);
//   - the two reports below list, per pin, the clock delay to its ODDR and
//     the ODDR-to-pad data delay, slow corner (setup) and fast (hold);
//   - tools/hr_pin_check.py (run by tools/build.sh whenever these reports
//     are present) takes arrival = clock delay + data delay per pin and
//     requires, in each corner,
//       CK - latest DQ/RWDS              >= tDS (1.1 ns)
//       earliest DQ/RWDS + T/2 - CK      >= tDH (1.1 ns)
//     failing the build otherwise.
// Board traces are taken as matched (no skew term). CE# (tCSP / tCHD
// 2.5 ns) changes only around bursts with CK gated off; it is reported,
// not judged.
// ---------------------------------------------------------------------
set_output_delay -clock clk_mem -max -9.259 [get_ports {hr_ck hr_cs_n hr_dq[*] hr_rwds}]
set_output_delay -clock clk_mem -min 0 [get_ports {hr_ck hr_cs_n hr_dq[*] hr_rwds}]

report_timing -setup -max_paths 400 -max_common_paths 1
// the 200 least hold slacks of the design, one per endpoint (a clock that is
// not among them is bounded by the last row); without this line the only
// hold list in the report is the PSRAM pins' below
report_timing -hold -max_paths 200 -max_common_paths 1
// the PSRAM output pins, both corners, read by tools/hr_pin_check.py
// (4 paths per pin: a DQ/RWDS pin's least-delay path is its tristate enable
// (ODDR Q1 -> buffer OE), not its data; the script keeps the Q0 data paths)
report_timing -setup -to [get_ports {hr_ck hr_cs_n hr_dq[*] hr_rwds}] -max_paths 80 -max_common_paths 4
report_timing -hold -to [get_ports {hr_ck hr_cs_n hr_dq[*] hr_rwds}] -max_paths 80 -max_common_paths 4

// ---------------------------------------------------------------------
// Z80 SoftCard (hdl/softcard/z80_softcard.sv, built only when
// A2_FEATURE_Z80_SOFTCARD is 1).
// THE FOUR + TWO set_multicycle_path LINES BELOW ARE COMMENTED OUT because
// the card is off in this board's profile: the tool treats a constraint
// whose objects do not exist as an error (TA2003) and the build stops.
// Remove the leading "//" from all six when the profile flag goes to 1,
// and put it back when the flag goes to 0. A card-on build without them
// fails timing by about 1.8 ns in the T80, so forgetting is not silent.
// The T80 advances only on z80_cen_r, which
// the card raises at most every third clk_logic (CEN_A_TICK / CEN_B_TICK
// are 3 apart, then nothing until the next Apple cycle), so every path
// inside the core has at least two periods. GowinSynthesis also builds
// part of the opcode decode as a block ROM that is a retimed copy of
// decode registers: it is addressed by the next instruction-register
// value, and its outputs are next used at an enable two or more clk
// after they change, so its DO pins are launch points like the
// registers. Caveat: Gowin
// folds the enable into the D logic of most T80 flops (CE tied high), so
// this exception relies on the enable spacing above, not on CE pins. The
// card's own registers, and every path between them and the core
// (z80_cen_r, z80_wait_n_r, z80_di_r in; address, data and strobes out),
// stay single-cycle.
// ---------------------------------------------------------------------
//set_multicycle_path 2 -setup -end -from [get_regs {z80_softcard/g_card.z80/* z80_softcard/g_card.z80/u0/* z80_softcard/g_card.z80/u0/Regs/*}] -to [get_regs {z80_softcard/g_card.z80/* z80_softcard/g_card.z80/u0/* z80_softcard/g_card.z80/u0/Regs/*}]
//set_multicycle_path 1 -hold  -end -from [get_regs {z80_softcard/g_card.z80/* z80_softcard/g_card.z80/u0/* z80_softcard/g_card.z80/u0/Regs/*}] -to [get_regs {z80_softcard/g_card.z80/* z80_softcard/g_card.z80/u0/* z80_softcard/g_card.z80/u0/Regs/*}]
//set_multicycle_path 2 -setup -end -from [get_pins {z80_softcard/g_card.z80/u0/*/DO*}] -to [get_regs {z80_softcard/g_card.z80/* z80_softcard/g_card.z80/u0/* z80_softcard/g_card.z80/u0/Regs/*}]
//set_multicycle_path 1 -hold  -end -from [get_pins {z80_softcard/g_card.z80/u0/*/DO*}] -to [get_regs {z80_softcard/g_card.z80/* z80_softcard/g_card.z80/u0/* z80_softcard/g_card.z80/u0/Regs/*}]

// GowinSynthesis gives the T80 a power-up flag (a flop with D tied high, no
// reset, no enable: 0 for the first clk after configuration, 1 for ever
// after) and merges it with the identical flop it made for the
// Mockingboard's 6522, which places it far from the T80. The flag is
// constant long before the Z80 leaves reset, so its paths into the core get
// the same two periods as the core's own. If a later synthesis names the
// flop differently this line matches nothing and the path is timed
// single-cycle again (it fails safe); look for a D(VCC) DFFCE among the
// T80 module's inputs in the .vg and update the name.
//set_multicycle_path 2 -setup -end -from [get_regs {mockingboard/m6522_left/port_b_c_7_s0}] -to [get_regs {z80_softcard/g_card.z80/* z80_softcard/g_card.z80/u0/* z80_softcard/g_card.z80/u0/Regs/*}]
//set_multicycle_path 1 -hold  -end -from [get_regs {mockingboard/m6522_left/port_b_c_7_s0}] -to [get_regs {z80_softcard/g_card.z80/* z80_softcard/g_card.z80/u0/* z80_softcard/g_card.z80/u0/Regs/*}]
