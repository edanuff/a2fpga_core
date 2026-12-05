// a2mega standalone PSRAM test — GW5AST-138B, CASCADE experiment: the board
// PLL's fractional 54 MHz (i_pll0, constrained at 56.25 MHz like the core;
// nothing is clocked on it) is the reference of the HyperRAM PLL (i_pll),
// CK 108 / logic 54 (the a2p25 rates) with HS_RETIME.
create_clock -name clk50 -period 20.000 -waveform {0 10.000} [get_ports {clk50_in}]
create_clock -name clk54 -period 17.777 -waveform {0 8.888} [get_pins {i_pll0/u_pll/PLL_inst/CLKOUT0}]

create_clock -name clk        -period 18.519 -waveform {0 9.259} [get_pins {i_pll/u_pll/PLL_inst/CLKOUT0}]
create_clock -name clk_mem    -period 9.259 -waveform {0 4.630} [get_pins {i_pll/u_pll/PLL_inst/CLKOUT1}]
create_clock -name clk_mem_90 -period 9.259 -waveform {2.315 6.944} [get_pins {i_pll/u_pll/PLL_inst/CLKOUT2}]

// Quasi-static IODELAY code (changes only during calibration / eye scan,
// followed by a settle wait before any capture is used)
set_false_path -from [get_regs {i_ctrl/dly_code*}]

set_clock_groups -asynchronous -group [get_clocks {clk50}] -group [get_clocks {clk54}] -group [get_clocks {clk clk_mem clk_mem_90}]

// a2mega durability margin (docs/timing_round2.md): 0.5 ns setup
// uncertainty on every fabric clock.
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk}]
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk_mem}]
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk_mem_90}]
