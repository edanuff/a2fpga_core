// gowin_cells.v - plain functional models of the Gowin cells that appear in
// the synthesized Z80 SoftCard netlist, for the gate-level bench
// (run_gate.sh). Written for this bench: zero delay, no GSR, no timing
// checks. Verilator cannot digest Gowin's own simlib/gw5a/prim_sim.v. The
// carry cell (ALU) is not modelled here; run_gate.sh takes it from the
// installed Gowin simulation library.
`timescale 1ns/1ps

module LUT1 (output F, input I0); parameter INIT=2'h0; assign F = INIT[I0]; endmodule
module LUT2 (output F, input I0, I1); parameter INIT=4'h0; assign F = INIT[{I1,I0}]; endmodule
module LUT3 (output F, input I0, I1, I2); parameter INIT=8'h00; assign F = INIT[{I2,I1,I0}]; endmodule
module LUT4 (output F, input I0, I1, I2, I3); parameter INIT=16'h0000; assign F = INIT[{I3,I2,I1,I0}]; endmodule
module MUX2 (output O, input I0, I1, S0); assign O = S0 ? I1 : I0; endmodule
module MUX2_LUT5 (output O, input I0, I1, S0); assign O = S0 ? I1 : I0; endmodule
module MUX2_LUT6 (output O, input I0, I1, S0); assign O = S0 ? I1 : I0; endmodule
module MUX2_LUT7 (output O, input I0, I1, S0); assign O = S0 ? I1 : I0; endmodule
module MUX2_LUT8 (output O, input I0, I1, S0); assign O = S0 ? I1 : I0; endmodule
module INV (output O, input I); assign O = !I; endmodule
module IBUF (output O, input I); assign O = I; endmodule
module OBUF (output O, input I); assign O = I; endmodule
module VCC (output V); assign V = 1'b1; endmodule
module GND (output G); assign G = 1'b0; endmodule
module GSR (input GSRI); endmodule

// Flip-flops. CLEAR/PRESET are asynchronous, RESET/SET synchronous and
// ahead of CE, as in the Gowin library.
module DFFCE (output reg Q, input D, CLK, CE, CLEAR); parameter INIT=1'b0; initial Q=INIT;
  always @(posedge CLK or posedge CLEAR) if (CLEAR) Q<=1'b0; else if (CE) Q<=D; endmodule
module DFFPE (output reg Q, input D, CLK, CE, PRESET); parameter INIT=1'b1; initial Q=INIT;
  always @(posedge CLK or posedge PRESET) if (PRESET) Q<=1'b1; else if (CE) Q<=D; endmodule
module DFFRE (output reg Q, input D, CLK, CE, RESET); parameter INIT=1'b0; initial Q=INIT;
  always @(posedge CLK) if (RESET) Q<=1'b0; else if (CE) Q<=D; endmodule
module DFFSE (output reg Q, input D, CLK, CE, SET); parameter INIT=1'b1; initial Q=INIT;
  always @(posedge CLK) if (SET) Q<=1'b1; else if (CE) Q<=D; endmodule

// Block ROM, 16 Kbit. READ_MODE 0 = bypass (one clock), 1 = pipeline.
module pROM (output [31:0] DO, input CLK, CE, OCE, RESET, input [13:0] AD);
  parameter READ_MODE = 1'b0; parameter BIT_WIDTH = 32; parameter RESET_MODE = "SYNC";
  parameter INIT_RAM_00 = 256'h0;
  parameter INIT_RAM_01 = 256'h0;
  parameter INIT_RAM_02 = 256'h0;
  parameter INIT_RAM_03 = 256'h0;
  parameter INIT_RAM_04 = 256'h0;
  parameter INIT_RAM_05 = 256'h0;
  parameter INIT_RAM_06 = 256'h0;
  parameter INIT_RAM_07 = 256'h0;
  parameter INIT_RAM_08 = 256'h0;
  parameter INIT_RAM_09 = 256'h0;
  parameter INIT_RAM_0A = 256'h0;
  parameter INIT_RAM_0B = 256'h0;
  parameter INIT_RAM_0C = 256'h0;
  parameter INIT_RAM_0D = 256'h0;
  parameter INIT_RAM_0E = 256'h0;
  parameter INIT_RAM_0F = 256'h0;
  parameter INIT_RAM_10 = 256'h0;
  parameter INIT_RAM_11 = 256'h0;
  parameter INIT_RAM_12 = 256'h0;
  parameter INIT_RAM_13 = 256'h0;
  parameter INIT_RAM_14 = 256'h0;
  parameter INIT_RAM_15 = 256'h0;
  parameter INIT_RAM_16 = 256'h0;
  parameter INIT_RAM_17 = 256'h0;
  parameter INIT_RAM_18 = 256'h0;
  parameter INIT_RAM_19 = 256'h0;
  parameter INIT_RAM_1A = 256'h0;
  parameter INIT_RAM_1B = 256'h0;
  parameter INIT_RAM_1C = 256'h0;
  parameter INIT_RAM_1D = 256'h0;
  parameter INIT_RAM_1E = 256'h0;
  parameter INIT_RAM_1F = 256'h0;
  parameter INIT_RAM_20 = 256'h0;
  parameter INIT_RAM_21 = 256'h0;
  parameter INIT_RAM_22 = 256'h0;
  parameter INIT_RAM_23 = 256'h0;
  parameter INIT_RAM_24 = 256'h0;
  parameter INIT_RAM_25 = 256'h0;
  parameter INIT_RAM_26 = 256'h0;
  parameter INIT_RAM_27 = 256'h0;
  parameter INIT_RAM_28 = 256'h0;
  parameter INIT_RAM_29 = 256'h0;
  parameter INIT_RAM_2A = 256'h0;
  parameter INIT_RAM_2B = 256'h0;
  parameter INIT_RAM_2C = 256'h0;
  parameter INIT_RAM_2D = 256'h0;
  parameter INIT_RAM_2E = 256'h0;
  parameter INIT_RAM_2F = 256'h0;
  parameter INIT_RAM_30 = 256'h0;
  parameter INIT_RAM_31 = 256'h0;
  parameter INIT_RAM_32 = 256'h0;
  parameter INIT_RAM_33 = 256'h0;
  parameter INIT_RAM_34 = 256'h0;
  parameter INIT_RAM_35 = 256'h0;
  parameter INIT_RAM_36 = 256'h0;
  parameter INIT_RAM_37 = 256'h0;
  parameter INIT_RAM_38 = 256'h0;
  parameter INIT_RAM_39 = 256'h0;
  parameter INIT_RAM_3A = 256'h0;
  parameter INIT_RAM_3B = 256'h0;
  parameter INIT_RAM_3C = 256'h0;
  parameter INIT_RAM_3D = 256'h0;
  parameter INIT_RAM_3E = 256'h0;
  parameter INIT_RAM_3F = 256'h0;
  wire [16383:0] bits = {INIT_RAM_3F,INIT_RAM_3E,INIT_RAM_3D,INIT_RAM_3C,INIT_RAM_3B,INIT_RAM_3A,INIT_RAM_39,INIT_RAM_38,INIT_RAM_37,INIT_RAM_36,INIT_RAM_35,INIT_RAM_34,INIT_RAM_33,INIT_RAM_32,INIT_RAM_31,INIT_RAM_30,INIT_RAM_2F,INIT_RAM_2E,INIT_RAM_2D,INIT_RAM_2C,INIT_RAM_2B,INIT_RAM_2A,INIT_RAM_29,INIT_RAM_28,INIT_RAM_27,INIT_RAM_26,INIT_RAM_25,INIT_RAM_24,INIT_RAM_23,INIT_RAM_22,INIT_RAM_21,INIT_RAM_20,INIT_RAM_1F,INIT_RAM_1E,INIT_RAM_1D,INIT_RAM_1C,INIT_RAM_1B,INIT_RAM_1A,INIT_RAM_19,INIT_RAM_18,INIT_RAM_17,INIT_RAM_16,INIT_RAM_15,INIT_RAM_14,INIT_RAM_13,INIT_RAM_12,INIT_RAM_11,INIT_RAM_10,INIT_RAM_0F,INIT_RAM_0E,INIT_RAM_0D,INIT_RAM_0C,INIT_RAM_0B,INIT_RAM_0A,INIT_RAM_09,INIT_RAM_08,INIT_RAM_07,INIT_RAM_06,INIT_RAM_05,INIT_RAM_04,INIT_RAM_03,INIT_RAM_02,INIT_RAM_01,INIT_RAM_00};
  reg [31:0] bp = 0, pl = 0;
  wire [13:0] a = (BIT_WIDTH==32) ? {AD[13:5],5'b0} : (BIT_WIDTH==16) ? {AD[13:4],4'b0} : (BIT_WIDTH==8) ? {AD[13:3],3'b0} : AD;
  wire [31:0] w = bits[a +: 32] & ((BIT_WIDTH==32) ? 32'hFFFFFFFF : ((32'd1 << BIT_WIDTH) - 1));
  always @(posedge CLK) begin
    if (RESET) begin bp <= 0; pl <= 0; end
    else begin if (OCE) pl <= bp; if (CE) bp <= w; end
  end
  assign DO = READ_MODE ? pl : bp;
endmodule
