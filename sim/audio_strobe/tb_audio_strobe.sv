// audio_strobe_div against the sign-bit accumulator it replaces (the code
// that was in boards/a2p25/hdl/top.sv), every clock from power-up, for both
// a2p25 pixel clocks: 7 / 20,250 (138.857 MHz) and 2 / 5,625 (135 MHz).
`timescale 1ns / 1ps
module tb_audio_strobe;
    logic clk = 1'b0;
    always #3.6 clk = ~clk;

    int mism = 0, total = 0;
    for (genvar g = 0; g < 2; g++) begin : cfg
        localparam int INC = g ? 2 : 7;
        localparam int DEC = g ? 5_625 : 20_250;
        localparam logic signed [15:0] A_INC = 16'(INC);
        localparam logic signed [15:0] A_DEC = 16'(DEC);
        // reference: the accumulator, verbatim
        logic ref_stb = 1'b0;
        logic signed [15:0] aud_acc = -A_DEC;
        always_ff @(posedge clk) begin
            ref_stb <= 1'b0;
            if (!aud_acc[15]) begin
                aud_acc <= aud_acc + A_INC - A_DEC;
                ref_stb <= 1'b1;
            end else begin
                aud_acc <= aud_acc + A_INC;
            end
        end
        wire stb;
        audio_strobe_div #(.INC(INC), .DEC(DEC)) dut (.clk(clk), .strobe_o(stb));
        int n = 0;
        always @(posedge clk) begin
            if (stb !== ref_stb) begin
                mism++;
                if (mism <= 5) $display("MISMATCH cfg %0d at %0t", g, $time);
            end
            if (ref_stb) n++;
        end
    end

    initial begin
        repeat (60_000_000) @(posedge clk);
        total = cfg[0].n + cfg[1].n;
        $display("FINAL clocks=60000000 strobes %0d / %0d  mismatches=%0d", cfg[0].n, cfg[1].n, mism);
        if (mism == 0 && cfg[0].n > 20000 && cfg[1].n > 20000) $display("AUDIO STROBE RESULT: PASS");
        else $display("AUDIO STROBE RESULT: FAIL");
        $finish;
    end
endmodule
