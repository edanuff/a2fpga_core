// scanline_dim: every active raster line must sit on the source-line grid of
// the window (bright band then dim band per source line), border included,
// for any V_TOTAL. Run from the repo root (Verilator >= 5):
//   verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -GVT=1111 -GSC=5 -GVB=60 \
//     --top-module tb_dim -Mdir /tmp/dimsim sim/scanline_dim/tb_dim.sv hdl/video/scanline_dim.sv \
//     && /tmp/dimsim/Vtb_dim
// Cases: VT 1111 / 1125; SC,VB = 5,60 (Apple)  5,40 (SHR)  4,108 (Videx).
`timescale 1ns/1ps
module tb_dim #(parameter int VT = 1111, parameter int SC = 5, parameter int VB = 60);
    logic clk = 0; always #1 clk = ~clk;
    logic [11:0] x = 0; logic [10:0] y = 0;
    always @(posedge clk) begin
        if (x == 39) begin x <= 0; y <= (y == VT-1) ? 0 : y + 1; end else x <= x + 1;
    end
    wire [23:0] o;
    scanline_dim #(.H_TRIGGER(12'd30), .V_TOTAL(11'(VT))) dut (.clk_i(clk), .enable_i(1'b1),
        .screen_x_i(x), .screen_y_i(y), .v_scale_i(3'(SC)), .v_border_i(11'(VB)), .rgb_i(24'hFFFFFF), .rgb_o(o));
    int frame = 0, bad = 0; string s;
    always @(posedge clk) if (x == 5) begin
        if (y == 0) frame++;
        if (frame == 3 && y < 1080) begin
            automatic bit dim = (o != 24'hFFFFFF);
            automatic bit exp = (((y + SC*400 - VB) % SC) >= SC - SC/2);
            if (dim != exp) begin bad++; if (bad < 8) $display("  line %0d dim=%0d expected=%0d", y, dim, exp); end
        end
        if (frame == 4) begin $display("VT=%0d scale=%0d border=%0d: %0d lines off the source grid", VT, SC, VB, bad); $finish; end
    end
endmodule
