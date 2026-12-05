// a2mega standalone PSRAM test — GW5AST-138B, CASCADE experiment: the board
// PLL's fractional 54 MHz (i_pll0, constrained at 56.25 MHz like the core;
// nothing is clocked on it) is the reference of the HyperRAM PLL (i_pll),
// CK 90 / logic 45 as in the crystal-fed build.
create_clock -name clk50 -period 20.000 -waveform {0 10.000} [get_ports {clk50_in}]
create_clock -name clk54 -period 17.777 -waveform {0 8.888} [get_pins {i_pll0/u_pll/PLL_inst/CLKOUT0}]

create_clock -name clk        -period 22.222 -waveform {0 11.111} [get_pins {i_pll/u_pll/PLL_inst/CLKOUT0}]
create_clock -name clk_mem    -period 11.111 -waveform {0 5.556} [get_pins {i_pll/u_pll/PLL_inst/CLKOUT1}]
create_clock -name clk_mem_90 -period 11.111 -waveform {2.778 8.333} [get_pins {i_pll/u_pll/PLL_inst/CLKOUT2}]

// Quasi-static IODELAY code (changes only during calibration / eye scan,
// followed by a settle wait before any capture is used)
set_false_path -from [get_regs {i_ctrl/dly_code*}]

set_clock_groups -asynchronous -group [get_clocks {clk50}] -group [get_clocks {clk54}] -group [get_clocks {clk clk_mem clk_mem_90}]

// a2mega durability margin (docs/timing_round2.md): 0.5 ns setup
// uncertainty on every fabric clock.
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk}]
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk_mem}]
set_clock_uncertainty 0.5 -setup -from [get_clocks {clk_mem_90}]
