//Copyright (C)2014-2023 GOWIN Semiconductor Corporation.
//All rights reserved.
//File Title: Timing Constraints file
//GOWIN Version: 1.9.8.11 Education
//Created Time: 2023-06-02 16:47:45

create_clock -name clk -period 37.037 -waveform {0 18.518} [get_ports {clk}] -add

// Reference PLL output pins directly to avoid net renaming issues
create_generated_clock -name clk_logic -source [get_ports {clk}] -master_clock clk -divide_by 1 -multiply_by 2 -add [get_pins {clk_logic_inst/rpll_inst/CLKOUT}]
// clk_pixel (CLKOUTD = CLKOUT/2 = 27 MHz) is derived from the PLL input, like clk_logic.
// Derived from the CLKOUT pin, Gowin V1.9.12.04-1 gives it no PLL delay while clk_logic
// gets 3.6 ns, and reports 755 false hold violations between the two (docs/gotchas.md).
create_generated_clock -name clk_pixel -source [get_ports {clk}] -master_clock clk -divide_by 1 -multiply_by 1 -add [get_pins {clk_logic_inst/rpll_inst/CLKOUTD}]
create_generated_clock -name clk_hdmi -source [get_pins {clk_logic_inst/rpll_inst/CLKOUTD}] -master_clock clk_pixel -divide_by 1 -multiply_by 5 -add [get_pins {clk_hdmi_inst/rpll_inst/CLKOUT}]

// SPI clock from BL616 MCU (4 MHz, used as direct clock for SPI shift registers)
create_clock -name spi_sclk -period 250.000 [get_ports {spi_sclk}]

// CDC between SPI clock domain and system clock domain uses toggle synchronizer.
// These cross-domain paths are safe by design -- false path both directions.
set_false_path -from [get_clocks {spi_sclk}] -to [get_clocks {clk_logic}]
set_false_path -from [get_clocks {clk_logic}] -to [get_clocks {spi_sclk}]

// ---------------------------------------------------------------------
// Z80 SoftCard (hdl/softcard/z80_softcard.sv, built only when
// A2_FEATURE_Z80_SOFTCARD is 1). Same exception, for the same reasons, as
// boards/a2mega/hdl/a2mega_138b.sdc, which has the full explanation.
// THE SIX set_multicycle_path LINES BELOW ARE COMMENTED OUT because the
// card is off in this board's profile: the tool treats a constraint whose
// objects do not exist as an error (TA2003) and the build stops. Remove
// the leading "//" from all six when the profile flag goes to 1, and put
// it back when the flag goes to 0. A card-on build without them fails
// timing by about 1.5 ns in the T80, so forgetting is not silent.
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
