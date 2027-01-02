// Stand-in for hyperram_phy_gw5a in tb_short_enables_equiv: no pads, the capture
// side comes from the bench's shared response generator so every controller
// under comparison sees the same device.
module hyperram_phy_gw5a #(
    parameter DQ_WIDTH = 8,
    parameter CK_MODE  = 0,
    parameter CK_DLY   = 184
) (
    input  wire                 clk_mem,
    input  wire                 clk_mem_90,
    input  wire                 clk_cap,
    input  wire                 cs_n,
    input  wire                 ck_en,
    input  wire                 dq_oe,
    input  wire [DQ_WIDTH-1:0]  dq_o_r,
    input  wire [DQ_WIDTH-1:0]  dq_o_f,
    input  wire                 rwds_oe,
    input  wire                 rwds_o_r,
    input  wire                 rwds_o_f,
    output wire [DQ_WIDTH-1:0]  dq_i_r,
    output wire [DQ_WIDTH-1:0]  dq_i_f,
    output wire                 rwds_i_r,
    output wire                 rwds_i_f,
    input  wire [7:0]           dly_code,
    input  wire                 dly_load,
    output wire                 hr_ck,
    output wire                 hr_cs_n,
    inout  wire                 hr_rwds,
    inout  wire [DQ_WIDTH-1:0]  hr_dq
);
    assign dq_i_r   = tb_short_enables_equiv.g_dq_r;
    assign dq_i_f   = tb_short_enables_equiv.g_dq_f;
    assign rwds_i_r = tb_short_enables_equiv.g_rwds_r;
    assign rwds_i_f = tb_short_enables_equiv.g_rwds_f;
    assign hr_ck    = ck_en;
    assign hr_cs_n  = cs_n;
endmodule
