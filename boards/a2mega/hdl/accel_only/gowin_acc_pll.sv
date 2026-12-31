// The accelerator's clock (see gowin_acc_pll_mod.v): gowin_gs_pll's wrapper
// (hdl/dp_test_138b/gowin_plls_138b.sv) with the ratio as a parameter - 50 MHz x MDIV / 10,
// set by top.sv's GS_CLK_MDIV (24 = 120 MHz; 23, 22, 21, 20 as fall-backs - 23, 115 MHz,
// is what the builds from 2026-12-30 had).
module gowin_acc_pll #(parameter int MDIV = 21) (output lock, output clkout, input clkin);

    wire [5:0] icpsel;
    wire [2:0] lpfres;
    wire       pll_lock;
    wire       pll_rst;

    gowin_acc_pll_MOD #(.MDIV(MDIV)) u_pll (
        .clkout0 (clkout),
        .lock    (pll_lock),
        .clkin   (clkin),
        .reset   (pll_rst),
        .icpsel  (icpsel),
        .lpfres  (lpfres),
        .lpfcap  (2'b00)
    );

    PLL_INIT u_pll_init (
        .CLKIN   (clkin),         // 50 MHz crystal - always running
        .I_RST   (1'b0),
        .O_RST   (pll_rst),
        .PLLLOCK (pll_lock),
        .O_LOCK  (lock),
        .ICPSEL  (icpsel),
        .LPFRES  (lpfres)
    );
    defparam u_pll_init.CLK_PERIOD = 20;   // ns, 50 MHz
    defparam u_pll_init.MULTI_FAC  = MDIV; // MDIV_SEL

endmodule
