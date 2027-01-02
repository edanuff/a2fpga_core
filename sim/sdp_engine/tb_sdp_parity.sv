// sdp_engine PARITY_DB_DIRECT equivalence.
//   a: the engine from git        b: working tree, PARITY_DB_DIRECT = 0
//   c: working tree, PARITY_DB_DIRECT = 1
// Same random main-link stream, insertion gaps of random length and
// spacing, frame pulses, audio samples and Maud. Every output of b and c
// must equal a on every clock. The engine's own parity self-check
// ($fatal on a diverged pipeline) is live in all three.
`timescale 1ns/1ps
module tb;
    parameter LANES = 2;
    parameter longint CYCLES = 4000000;
    reg clk = 0; always #5 clk = ~clk;
    reg reset = 1;
    reg [72:0] in_data = 0; reg sdp_gap = 0, frame_pulse = 0;
    reg [127:0] buffer = 0; reg buffer_ready = 0; reg [23:0] maud = 24'h0123AB;
    wire [72:0] oa, ob, oc; wire ta, tb_, tc, ma, mb, mc;

    `define ENG(M, NAME, EXTRA, O, T, MU) \
        M #(.LANE_COUNT(LANES), .AUDIO_BIT_WIDTH(16), .AUDIO_RATE(48000) EXTRA) NAME ( \
            .clk(clk), .reset(reset), .in_data(in_data), .sdp_gap(sdp_gap), .frame_pulse(frame_pulse), \
            .out_data(O), .buffer(buffer), .buffer_ready(buffer_ready), .buffer_take(T), .maud(maud), .audio_mute(MU));
    `ENG(sdp_engine_old, a, , oa, ta, ma)
    `ENG(sdp_engine, b, `COMMA .PARITY_DB_DIRECT(0), ob, tb_, mb)
    `ENG(sdp_engine, c, `COMMA .PARITY_DB_DIRECT(1), oc, tc, mc)

    longint n = 0, mism = 0, takes = 0, ins = 0, frames = 0, changed = 0;
    always @(negedge clk) if (!reset) begin
        n++;
        if (oa !== ob || ta !== tb_ || ma !== mb) begin mism++; if (mism <= 8) $display("MISMATCH b at clk %0d", n); end
        if (oa !== oc || ta !== tc  || ma !== mc) begin mism++; if (mism <= 8) $display("MISMATCH c at clk %0d", n); end
        if (ta) takes++;
        if (a.inserting) ins++;
        if (oa !== 73'd0 && oa[62:0] !== in_d1[62:0]) changed++;
    end
    reg [72:0] in_d1 = 0; always @(posedge clk) in_d1 <= in_data;

    // stimulus: gaps of 1..120 clocks every 0..400, audio arriving at random
    integer gap_left = 0, idle_left = 20, fcnt = 0;
    always @(posedge clk) begin
        in_data <= {$urandom, $urandom, $urandom};
        frame_pulse <= 1'b0;
        fcnt <= fcnt + 1;
        if (fcnt >= 20000 + ($urandom % 5000)) begin frame_pulse <= 1'b1; fcnt <= 0; frames <= frames + 1; end
        if (gap_left > 0) begin sdp_gap <= 1'b1; gap_left <= gap_left - 1; end
        else begin
            sdp_gap <= 1'b0;
            if (idle_left > 0) idle_left <= idle_left - 1;
            else begin gap_left <= 1 + ($urandom % 120); idle_left <= $urandom % 400; end
        end
        // sample buffer: holds a block until taken, refills after a random wait
        if (ta) buffer_ready <= 1'b0;
        else if (!buffer_ready && ($urandom % 64) == 0) begin
            buffer <= {$urandom, $urandom, $urandom, $urandom}; buffer_ready <= 1'b1;
        end
        if (($urandom % 50000) == 0) maud <= 24'($urandom);
        if (($urandom % 400000) == 0) reset <= 1'b1; else if (reset && n > 0) reset <= 1'b0;
    end
    initial begin
        repeat (8) @(posedge clk); reset = 1'b0;
        wait (n >= CYCLES);
        $display("FINAL lanes=%0d clocks=%0d frames=%0d sample_takes=%0d inserting_clocks=%0d mismatches=%0d",
                 LANES, n, frames, takes, ins, mism);
        if (mism == 0 && takes > 1000 && ins > CYCLES/100 && frames > 50) $display("SDP PARITY RESULT: PASS");
        else $display("SDP PARITY RESULT: FAIL");
        $finish;
    end
endmodule
