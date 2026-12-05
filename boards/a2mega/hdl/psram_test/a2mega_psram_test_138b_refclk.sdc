// a2mega standalone PSRAM test — GW5AST-138B, SERDES-REFERENCE experiment:
// the HyperRAM PLL (i_pll) is referenced by the 135 MHz DP oscillator through
// the GTR12 quad (FABRIC_CMU_CK_REF_O), CK 108 / logic 54 with HS_RETIME.
create_clock -name clk50     -period 20.000 -waveform {0 10.000} [get_ports {clk50_in}]
create_clock -name refclk135 -period 7.407  -waveform {0 3.703}  [get_pins {i_serdes/i_dp_serdes_138b/gtr12_quad_inst0/FABRIC_CMU_CK_REF_O}]
// TX word clock of the (idle) master lane and the quad housekeeping clock:
// only frequency counters / the IP's own DRP arbiter live on them.
create_clock -name clk_sym   -period 7.407  -waveform {0 3.703}  [get_pins {i_serdes/i_dp_serdes_138b/gtr12_quad_inst0/LANE2_PCS_TX_O_FABRIC_CLK}]
create_clock -name cm_life   -period 15.0 [get_pins {i_serdes/i_dp_serdes_138b/gtr12_quad_inst0/FABRIC_CM_LIFE_CLK_O}]

create_clock -name clk        -period 18.519 -waveform {0 9.259} [get_pins {i_pll/u_pll/PLL_inst/CLKOUT0}]
create_clock -name clk_mem    -period 9.259 -waveform {0 4.630} [get_pins {i_pll/u_pll/PLL_inst/CLKOUT1}]
create_clock -name clk_mem_90 -period 9.259 -waveform {2.315 6.944} [get_pins {i_pll/u_pll/PLL_inst/CLKOUT2}]

// Quasi-static IODELAY code (changes only during calibration / eye scan,
// followed by a settle wait before any capture is used)
set_false_path -from [get_regs {i_ctrl/dly_code*}]
// Frequency-counter results: latched once per ms in their own domain, read
// as quasi-static words from clk.
set_false_path -from [get_regs {rc_meas*}]
set_false_path -from [get_regs {sc_meas*}]

set_clock_groups -asynchronous -group [get_clocks {clk50}] -group [get_clocks {refclk135}] -group [get_clocks {clk_sym}] -group [get_clocks {cm_life}] -group [get_clocks {clk clk_mem clk_mem_90}]

// a2mega durability margin (docs/timing_round2.md): 0.5 ns setup
// uncertainty on every fabric clock.
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk}]
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk_mem}]
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk_mem_90}]
