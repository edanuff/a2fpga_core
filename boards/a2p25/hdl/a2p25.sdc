// a2p25 displayport2 full core — clocks. Logic/HyperRAM from the i_hr_pll
// cascade (clk_hr = clk_logic), DP from i_mgmt_pll / the D-PHY PLL / the pixel PLL.
// Apple II bus clocks are sampled (cdc) and left unconstrained, as on the a2mega.
// a2p25 DP bring-up timing constraints — 4-lane RBR 1080p60 variant

// 50 MHz SOM oscillator
create_clock -name clk50  -period 20.000 -waveform {0 10.000} [get_ports {clk}]

// The DisplayPort AUX/management logic runs on clk50 itself (MGMT_DIV_LOG2 = 1
// in top.sv); there is no 100 MHz management clock or PLL any more.

// 54 MHz D-PHY PLL reference (board PLL, VCO 1350 / 25)
create_clock -name clk54  -period 18.519 -waveform {0 9.259} [get_pins {i_sys_pll/u_pll/PLLA_inst/CLKOUT2}]

// D-PHY PLL: VCO 810 MHz. clkout4 / 10 = 81 MHz link-symbol clock.
create_clock -name clk_sym -period 12.346 -waveform {0 6.173} [get_pins {i_phy/u_dphy/u_pll/PLLA_inst/CLKOUT4}]

// 101.25 MHz D-PHY byte clock (16-bit gearbox), from the hard PHY
create_clock -name clk_tx -period 9.877 -waveform {0 4.938} [get_pins {i_phy/u_dphy/u_mipi_dphy/mipi_dphy_inst/TX_CLK_O}]

// Pixel clock: 135 MHz (81 MHz * 10 / 6, VCO 810) or 138.857 MHz (81 MHz *
// 12 / 7, VCO 972), by A2_DP_H_TOTAL in a2p25_profile.vh. Constrained at the
// faster of the two so one file covers both builds.
create_clock -name clk_pix -period 7.201 -waveform {0 3.600} [get_pins {i_dp/i_pixel_pll/PLLA_inst/CLKOUT0}]

// All domain crossings go through gray-coded FIFOs or 2FF synchronizers.

// HyperRAM clock cascade: clk54 (i_sys_pll) -> i_hr_pll: clk_hr (54, user side),
// clk_mem (108, HyperBus CK), clk_mem_90 (+90 deg, drives CK). Same as
// a2p25_psram_test_ck108.sdc but on this project's instance names.
create_clock -name clk_hr     -period 18.519 -waveform {0 9.259} [get_pins {i_hr_pll/PLLA_inst/CLKOUT0}]
create_clock -name clk_mem    -period 9.259 -waveform {0 4.630} [get_pins {i_hr_pll/PLLA_inst/CLKOUT1}]
create_clock -name clk_mem_90 -period 9.259 -waveform {2.315 6.944} [get_pins {i_hr_pll/PLLA_inst/CLKOUT2}]
set_false_path -from [get_regs {i_hr_ctrl/dly_code*}]
// Reset release into the controller's clk_mem re-registration (rst_n_m):
// hr_rst_sync_r[2] toggles exactly once per power/reset event and is stable
// for thousands of cycles either side, and the controller sits in reset
// until it propagates — the single-cycle 54->108 requirement on this cone
// is not real (it failed -0.148 ns on a placement roll, 8.9 ns of route).
// Scoped to this crossing only; clk_hr-domain release paths stay timed.
set_false_path -from [get_regs {hr_rst_sync_r_2*}] -to [get_regs {i_hr_ctrl/rst_n_m*}]
# Audio output filter (i_audio_out, hdl/sound/audio_out_dec.sv): single-cycle,
# no exception. (The full-rate filter it replaced on 2026-12-29 had three-cycle
# multicycle paths here for its cascaded multipliers.)
// Setup margin, the a2mega policy (boards/a2mega/hdl/a2mega.sdc, 2026-09-05):
// Gowin's placer stops improving a clock once its slack is barely positive,
// so a build that "closes" does so at +0.0x ns and the next roll does not.
// 0.5 ns of setup uncertainty on the fabric clocks makes "0 violations" mean
// at least 0.5 ns of real margin: REPORTED slack = real slack - 0.5.
// Do not remove to "fix" a violation.
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk50}]
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk_sym}]
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk_tx}]
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk_pix}]
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk_hr}]
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk_mem}]
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk_mem_90}]

set_clock_groups -asynchronous -group [get_clocks {clk50}] -group [get_clocks {clk54}] -group [get_clocks {clk_sym}] -group [get_clocks {clk_tx}] -group [get_clocks {clk_pix}] -group [get_clocks {clk_hr clk_mem clk_mem_90}]

// ---------------------------------------------------------------------
// Z80 SoftCard (hdl/softcard/z80_softcard.sv, built only when
// A2_FEATURE_Z80_SOFTCARD is 1). Same exception, for the same reasons, as
// boards/a2mega/hdl/a2mega_138b.sdc, which has the full explanation.
// THE SIX set_multicycle_path LINES BELOW ARE COMMENTED OUT because the
// card is off in this board's profile: the tool treats a constraint whose
// objects do not exist as an error (TA2003) and the build stops. Remove
// the comment mark from all six when the profile flag goes to 1, and put
// it back when the flag goes to 0.
// In short: the T80 advances only on z80_cen_r, at most every third
// clk_logic, so paths inside it (register to register, and from the decode
// block ROM's DO pins) have two periods; the exception rests on that
// enable spacing (CEN_A_TICK / CEN_B_TICK), not on CE pins. The last two
// lines cover the T80's power-up flag, which synthesis merges with an
// identical flop in the Mockingboard's 6522.
// ---------------------------------------------------------------------
//set_multicycle_path 2 -setup -end -from [get_regs {z80_softcard/g_card.z80/* z80_softcard/g_card.z80/u0/* z80_softcard/g_card.z80/u0/Regs/*}] -to [get_regs {z80_softcard/g_card.z80/* z80_softcard/g_card.z80/u0/* z80_softcard/g_card.z80/u0/Regs/*}]
//set_multicycle_path 1 -hold  -end -from [get_regs {z80_softcard/g_card.z80/* z80_softcard/g_card.z80/u0/* z80_softcard/g_card.z80/u0/Regs/*}] -to [get_regs {z80_softcard/g_card.z80/* z80_softcard/g_card.z80/u0/* z80_softcard/g_card.z80/u0/Regs/*}]
//set_multicycle_path 2 -setup -end -from [get_pins {z80_softcard/g_card.z80/u0/*/DO*}] -to [get_regs {z80_softcard/g_card.z80/* z80_softcard/g_card.z80/u0/* z80_softcard/g_card.z80/u0/Regs/*}]
//set_multicycle_path 1 -hold  -end -from [get_pins {z80_softcard/g_card.z80/u0/*/DO*}] -to [get_regs {z80_softcard/g_card.z80/* z80_softcard/g_card.z80/u0/* z80_softcard/g_card.z80/u0/Regs/*}]
//set_multicycle_path 2 -setup -end -from [get_regs {mockingboard/m6522_left/port_b_c_7_s0}] -to [get_regs {z80_softcard/g_card.z80/* z80_softcard/g_card.z80/u0/* z80_softcard/g_card.z80/u0/Regs/*}]
//set_multicycle_path 1 -hold  -end -from [get_regs {mockingboard/m6522_left/port_b_c_7_s0}] -to [get_regs {z80_softcard/g_card.z80/* z80_softcard/g_card.z80/u0/* z80_softcard/g_card.z80/u0/Regs/*}]
