// tb_audio_out_dec.sv : hdl/sound/audio_out_dec.sv (decimate-first filter)
// against a bit-exact model of its arithmetic, and its frequency response
// beside hdl/sound/audio_out.v's (the GW2A iir_filter.v, a2p25 tuning).
// Run: sim/audio_out/run_dec.sh [+long]
`timescale 1ns/1ps
module tb_audio_out_dec;
    localparam int  CLK_P = 54_000_000;
    localparam real TP = 1.0e9 / CLK_P;
    logic clk = 0, reset = 1;
    GSR GSR (.GSRI(1'b1));            // Gowin primitive models read GSR.GSRO
    always #(TP / 2.0) clk = ~clk;

    logic [15:0] core_l = 0, core_r = 0;
    logic aud = 0;
    int   acc_a = 0;
    always @(posedge clk) begin aud <= 0; if (acc_a == 1124) begin acc_a <= 0; aud <= 1; end else acc_a <= acc_a + 1; end

    logic [15:0] dut_l, dut_r, ref_l, ref_r;
    audio_out_dec dut (.clk(clk), .reset(reset), .core_l(core_l), .core_r(core_r),
                       .audio_clk(aud), .audio_l(dut_l), .audio_r(dut_r));
    // the filter this one replaces, at the a2p25's tuning (boards/a2p25/hdl/top.sv)
    audio_out #(.CLK_RATE(CLK_P), .AUDIO_RATE(48000), .INPUT_STABLE(0)) rf (
        .reset(reset), .clk(clk), .flt_rate(32'd5_594_066), .cx(40'd4258969), .cx0(8'd3), .cx1(8'd3), .cx2(8'd1),
        .cy0(-24'd6216759), .cy1(24'd6143386), .cy2(-24'd2023767), .is_signed(1'b1),
        .core_l(core_l), .core_r(core_r), .audio_clk(aud), .audio_l(ref_l), .audio_r(ref_r));

    // ---- the model: the same arithmetic written the plain way ----
    function automatic longint mulr(longint op, longint c, bit away = 0);
        // every step its own signed statement: one unsigned term in an
        // expression would make its >>> a logical shift
        longint op0, op1, op2, clo, chi, acc, q, r;
        op2 = op >>> 22;  op1 = (op >>> 11) - (op2 <<< 11);  op0 = op - ((op >>> 11) <<< 11);
        chi = (c + 1024) >>> 11;   clo = c - (chi <<< 11);     // clo in -1024..1023
        acc = op2 * chi;
        acc = (acc <<< 11) + op1 * chi + op2 * clo;
        acc = (acc <<< 11) + op0 * chi + op1 * clo;
        q = acc >>> 11;  r = (acc >>> 10) - (q <<< 1);      // r = bit 10
        if (away) return (acc > 0 && acc != (q <<< 11)) ? q + 1 : q;
        return q + r;
    endfunction
    longint m_t [2][3];
    longint m_nlp [2];
    longint m_max = 0;
    function automatic int model_step(int ch, longint xsum);
        longint y, t0, t1, t2, yhp, nlp, o;
        y   = m_t[ch][0] + mulr(xsum <<< 8, 1551);
        t0  = m_t[ch][1] + mulr(y <<< 2, 2746244);
        t1  = m_t[ch][2] + mulr(y <<< 2, -2419484);
        t2  = mulr(y <<< 2, 715588);
        yhp = m_nlp[ch] + mulr(y <<< 2, 1048576);
        nlp = m_nlp[ch] + mulr(yhp <<< 2, -227, 1);
        m_t[ch][0] = t0; m_t[ch][1] = t1; m_t[ch][2] = t2; m_nlp[ch] = nlp;
        foreach (m_t[ch][j]) if ((m_t[ch][j] < 0 ? -m_t[ch][j] : m_t[ch][j]) > m_max) m_max = (m_t[ch][j] < 0 ? -m_t[ch][j] : m_t[ch][j]);
        if ((yhp < 0 ? -yhp : yhp) > m_max) m_max = (yhp < 0 ? -yhp : yhp);
        o = yhp >>> 11;
        if (o > 32767) o = 32767; if (o < -32768) o = -32768;
        return int'(o);
    endfunction

    // the model takes its input from an independent running sum of the same
    // window, and its result is compared when the channel's sequence ends
    int errors = 0, checks = 0, box_errors = 0;
    longint sum_l = 0, sum_r = 0;
    int exp_l = 0, exp_r = 0;
    logic exp_l_v = 0, exp_r_v = 0;
    always @(posedge clk) if (!reset) begin
        if (dut.start_l_w) begin
            if (sum_l !== longint'($signed(dut.box_l_r))) box_errors++;
            if (exp_l_v) begin checks++; if ($signed(dut.out_l_r) !== 16'(exp_l)) begin errors++; if (errors <= 10) $display("MISMATCH L t=%0t dut %0d model %0d", $time, $signed(dut.out_l_r), exp_l); end end
            exp_l = model_step(0, sum_l); exp_l_v = 1;
            sum_l = longint'($signed(core_l));
        end else sum_l += longint'($signed(core_l));
        if (dut.start_r_w) begin
            if (sum_r !== longint'($signed(dut.box_r_r))) box_errors++;
            if (exp_r_v) begin checks++; if ($signed(dut.out_r_r) !== 16'(exp_r)) begin errors++; if (errors <= 10) $display("MISMATCH R t=%0t dut %0d model %0d", $time, $signed(dut.out_r_r), exp_r); end end
            exp_r = model_step(1, sum_r); exp_r_v = 1;
            sum_r = longint'($signed(core_r));
        end else sum_r += longint'($signed(core_r));
    end

    // ---- stimulus ----
    task automatic random_words(int cycles, int maxhold);
        int hold = 0;
        repeat (cycles) begin
            @(negedge clk);
            if (hold == 0) begin core_l = $urandom(); core_r = $urandom(); hold = $urandom_range(0, maxhold); end
            else hold--;
        end
    endtask
    // full-scale rails only: the worst case for the state magnitudes
    task automatic rail_words(int cycles, int maxhold);
        int hold = 0;
        repeat (cycles) begin
            @(negedge clk);
            if (hold == 0) begin core_l = $urandom_range(0, 1) ? 16'h7FFF : 16'h8000; core_r = $urandom_range(0, 1) ? 16'h7FFF : 16'h8000; hold = $urandom_range(0, maxhold); end
            else hold--;
        end
    endtask

    real  tone_f = 1000.0;
    logic tone_on = 0;
    int   tone_hold = 54;      // clocks per source sample (54 = 1 us, as the sources step)
    int   tone_div = 0;
    always @(negedge clk) if (tone_on) begin
        if (tone_div >= tone_hold - 1) begin tone_div = 0; core_l = 16'($rtoi(20000.0 * $sin(6.283185307179586 * tone_f * $realtime * 1.0e-9))); core_r = core_l; end
        else tone_div++;
    end

    // half the peak-to-peak swing, so an offset still draining from the DC
    // estimate (10.7 ms time constant) does not count
    task automatic measure(real f, output real gd, output real gr);
        int hi_d = -100000, lo_d = 100000, hi_r = -100000, lo_r = 100000, vd, vr;
        tone_f = f; tone_on = 1;
        repeat (int'(CLK_P * 0.004)) @(posedge clk);
        repeat (int'(CLK_P * 0.003)) begin
            @(posedge clk);
            vd = $signed(dut.out_l_r);          if (vd > hi_d) hi_d = vd; if (vd < lo_d) lo_d = vd;
            vr = $signed(rf.IIR_filter.out_l);  if (vr > hi_r) hi_r = vr; if (vr < lo_r) lo_r = vr;
        end
        gd = 20.0 * $log10((hi_d > lo_d ? (hi_d - lo_d) / 2.0 : 0.5) / 20000.0);
        gr = 20.0 * $log10((hi_r > lo_r ? (hi_r - lo_r) / 2.0 : 0.5) / 20000.0);
    endtask

    function automatic real freq_at(int k);
        case (k)
            0: return 500.0;   1: return 1000.0;  2: return 2000.0;  3: return 5000.0;  4: return 8000.0;
            5: return 10000.0; 6: return 12000.0; 7: return 15000.0; 8: return 20000.0; 9: return 30000.0;
            default: return 50000.0;
        endcase
    endfunction

    real gd, gr, f, tol;
    int  i, fails = 0, pk, v;
    initial begin
        foreach (m_t[c, j]) m_t[c][j] = 0;
        m_nlp[0] = 0; m_nlp[1] = 0;
        repeat (20) @(posedge clk);
        @(negedge clk); reset = 0;

        // 1. bit-exact against the model: random words, then rails
        random_words(int'(CLK_P * 0.040), 200);
        random_words(int'(CLK_P * 0.020), 4000);
        rail_words(int'(CLK_P * 0.040), 3000);
        rail_words(int'(CLK_P * 0.020), 20000);
        $display("model equality: %0d samples, %0d mismatches, %0d running-sum mismatches; largest state 2^%0.2f (29-bit state holds 2^28)",
                 checks, errors, box_errors, $ln(real'(m_max)) / $ln(2.0));
        if (m_max >= (64'd1 <<< 28)) begin fails++; $display("FAIL: state magnitude reached 2^28"); end
        if (dut_l !== 16'd0 || dut_r !== 16'd0) begin fails++; $display("FAIL: outputs not muted after reset"); end

        // 2. silence: the DC estimate drains and the output is exactly 0
        core_l = 0; core_r = 0;
        repeat (int'(CLK_P * 0.150)) @(posedge clk);
        pk = 0;
        repeat (int'(CLK_P * 0.005)) begin @(posedge clk); v = $signed(dut.out_l_r); if (v < 0) v = -v; if (v > pk) pk = v; v = $signed(dut.out_r_r); if (v < 0) v = -v; if (v > pk) pk = v; end
        $display("silence: peak |out| %0d", pk);
        if (pk != 0) begin fails++; $display("FAIL: output not 0 in silence"); end

        // 3. frequency response beside audio_out.v's
        $display("   f (Hz)   audio_out_dec (dB)   audio_out (dB)   diff");
        for (i = 0; i < 11; i++) begin
            f = freq_at(i);
            measure(f, gd, gr);
            $display("  %7.0f   %10.2f      %10.2f   %6.2f", f, gd, gr, gd - gr);
            tol = (f <= 20000.0) ? 0.15 : 0.5;
            if (gd - gr > tol || gr - gd > tol) begin fails++; $display("FAIL: responses differ by more than %0.2f dB at %0.0f Hz", tol, f); end
        end
        tone_on = 0;

        // 4. alias: a full-rate tone 1 kHz under the decimated rate folds to
        //    1 kHz; the running sum must have taken it down first
        tone_hold = 1; tone_f = 431000.0; tone_on = 1;
        repeat (int'(CLK_P * 0.004)) @(posedge clk);
        pk = 0;
        repeat (int'(CLK_P * 0.003)) begin @(posedge clk); v = $signed(dut.out_l_r); if (v < 0) v = -v; if (v > pk) pk = v; end
        gd = 20.0 * $log10((pk > 0 ? pk : 0.5) / 20000.0);
        $display("alias of 431 kHz at 1 kHz: %0.1f dB", gd);
        if (gd > -45.0) begin fails++; $display("FAIL: alias above -45 dB"); end
        tone_on = 0; tone_hold = 54;

        // 5. optional: through the start-up mute (8192 strobes = 171 ms)
        if ($test$plusargs("long")) begin
            tone_f = 1000.0; tone_on = 1;
            repeat (int'(CLK_P * 0.050)) @(posedge clk);
            $display("long run: out %0d / %0d (unmuted %0d)", $signed(dut_l), $signed(dut_r), dut.mute_cnt_r[13]);
            if (!dut.mute_cnt_r[13] || dut_l !== dut.out_l_r) begin fails++; $display("FAIL: still muted"); end
            tone_on = 0;
        end

        $display("model equality at the end: %0d samples, %0d mismatches", checks, errors);
        if (errors == 0 && box_errors == 0 && fails == 0) $display("AUDIO OUT DEC RESULT: PASS");
        else $display("AUDIO OUT DEC RESULT: FAIL (%0d mismatches, %0d sum mismatches, %0d checks failed)", errors, box_errors, fails);
        $finish;
    end
endmodule
