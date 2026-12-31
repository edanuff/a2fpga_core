// Stand-in for the Gowin_MIPI_DPHY wrapper: clocks come from the bench, the
// TX-side inputs are packed into one bus the bench compares.
module Gowin_MIPI_DPHY(
    inout ck_n, inout ck_p, inout d0_n, inout d0_p, inout d1_n, inout d1_p,
    inout d2_n, inout d2_p, inout d3_n, inout d3_p,
    input clkin, input mdclk,
    output clkout0, output clkout1, output clkout2, output clkout3, output clkout4,
    input tx_drst_n, output tx_clk_o, input txhclk_en, input hstxd_vld,
    input hstxen_ln0, input txdpen_ln0, input [15:0] d0ln_hstxd, input lprx_en_d0,
    output di_lprx0_n, output di_lprx0_p, input lptxen_ln0, input do_lptx0_n, input do_lptx0_p,
    input hstxen_ln1, input txdpen_ln1, input [15:0] d1ln_hstxd, input lprx_en_d1,
    output di_lprx1_n, output di_lprx1_p, input lptxen_ln1, input do_lptx1_n, input do_lptx1_p,
    input hstxen_ln2, input txdpen_ln2, input [15:0] d2ln_hstxd, input lprx_en_d2,
    output di_lprx2_n, output di_lprx2_p, input lptxen_ln2, input do_lptx2_n, input do_lptx2_p,
    input hstxen_ln3, input txdpen_ln3, input [15:0] d3ln_hstxd, input lprx_en_d3,
    output di_lprx3_n, output di_lprx3_p, input lptxen_ln3, input do_lptx3_n, input do_lptx3_p
);
    assign clkout0 = 1'b0; assign clkout1 = 1'b0; assign clkout2 = 1'b0; assign clkout3 = 1'b0;
    assign clkout4  = tb.clk_sym;
    assign tx_clk_o = tb.clk_tx;
    assign {di_lprx0_n, di_lprx0_p, di_lprx1_n, di_lprx1_p,
            di_lprx2_n, di_lprx2_p, di_lprx3_n, di_lprx3_p} = 8'd0;
    // per lane: {hstxen, txdpen, lptxen, lptx_n, lptx_p, lprx_en, data}
    wire [21:0] ln0 = {hstxen_ln0, txdpen_ln0, lptxen_ln0, do_lptx0_n, do_lptx0_p, lprx_en_d0, d0ln_hstxd};
    wire [21:0] ln1 = {hstxen_ln1, txdpen_ln1, lptxen_ln1, do_lptx1_n, do_lptx1_p, lprx_en_d1, d1ln_hstxd};
    wire [21:0] ln2 = {hstxen_ln2, txdpen_ln2, lptxen_ln2, do_lptx2_n, do_lptx2_p, lprx_en_d2, d2ln_hstxd};
    wire [21:0] ln3 = {hstxen_ln3, txdpen_ln3, lptxen_ln3, do_lptx3_n, do_lptx3_p, lprx_en_d3, d3ln_hstxd};
    wire [2:0]  common = {tx_drst_n, txhclk_en, hstxd_vld};
endmodule
