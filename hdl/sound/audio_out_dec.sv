// audio_out_dec.sv : audio output filter that decimates first.
//
// Same job and same audible response as hdl/sound/audio_out.v (Sorgelig's
// 3-pole low-pass and a DC blocker between the mix and the 48 kHz output),
// built for a device where logic is short and time is not.
//
// audio_out.v runs the low-pass at 4.6 MHz per channel. At that rate its poles
// sit at 0.98-0.99, so it needs 40-bit state and 24-bit coefficients, and it
// forms every product in parallel: on the GW5A-25, where only MULT12X12 is
// trusted (hdl/support/iir_filter_gw5a.v), that is 28 multipliers and their
// adder trees, 1,824 logic cells and 564 flip-flops on the a2p25.
//
// Here the full-rate mix is first averaged over DECIM clocks (a running sum,
// no multiplier), which takes it to clk / DECIM = 432 kHz at 54 MHz. The
// average sees every clock of the sources, so a 1-bit speaker edge keeps its
// timing to one clock; audio_out.v sampled the mix about every fifth clock.
// At 432 kHz the same poles sit at 0.82-0.91: 29-bit state and 23-bit
// coefficients are enough, and there are DECIM clocks per sample, so ONE
// multiplier and one accumulator do every product of both channels in turn.
//
// Filter, per channel, at clk / DECIM (transposed direct form II, all-pole):
//     y    = t0 + g  * xsum           xsum = sum of DECIM input samples
//     t0'  = t1 - a1 * y
//     t1'  = t2 - a2 * y
//     t2'  =    - a3 * y
// then the DC blocker as one more first-order section at the same rate:
//     yhp  = nlp + y                  nlp = minus the DC estimate
//     nlp' = nlp - c * yhp
// and audio = yhp, clamped to 16 bits. Every line is "state + operand x
// constant", which is the one operation the datapath has.
//
// The poles are those of audio_out.v's filter at the a2p25 / Tang Nano tuning
// (cy = -6216759, 6143386, -2023767 at a 4.634 MHz channel rate), each raised
// to the power 4.634 MHz / 432 kHz so they sit at the same frequencies. The
// response is within 0.1 dB of that filter to 30 kHz (sim/audio_out/run_dec.sh
// measures both); the DC corner is 14.9 Hz, as there. A different clock or
// DECIM needs new constants: sim/audio_out/design_dec.py prints them.
//
// Fixed point. State is in units of 2^-11 of an output LSB. An operand is 31
// bits (state << 2, or xsum << 8) split as s9 : u11 : u11; a constant is its
// value x 2^20 (|value| < 4) written as chi * 2048 + clo with BOTH digits
// signed, clo in -1024..1023. A product is five MULT12X12 partials summed
// most-significant first,
//     acc = op2*chi;  acc = (acc << 11) + op1*chi;  acc += op2*clo;
//                     acc = (acc << 11) + op0*chi;  acc += op1*clo;
// (the op0*clo partial, at most half a state unit, is left out) and the result
// is state + round(acc / 2^11). The signed low digit matters for the small
// negative DC constant: as -1 * 2048 + 1821 the left-out partial outweighed
// the product for small negative yhp and the estimate walked the wrong way
// (silence settled at -3). The DC update alone rounds away from zero, so the
// estimate always moves while yhp is outside 0..511 state units and silence
// reads exactly 0.
// Worst-case magnitudes, from the L1 norm of each node's impulse response and
// a full-scale input: under 2^27.2 for every state, so 29 signed bits never
// wrap and only the output clamps.
//
// Left and right use the multiplier one after the other: the right channel's
// averaging window is R_OFFSET clocks later than the left's (1.2 us at
// 54 MHz) so each sum goes straight from its accumulator into the operand
// register with no holding register.
//
// The outputs change at clk / DECIM, each channel at its own time; a consumer
// that wants one sample per audio_clk takes whichever is current (the a2p25's
// audio_sample_cdc mailbox does). They read 0 until 2^MUTE_LOG2 audio_clk
// strobes after reset, as audio_out.v's do, to cover the DC estimate's start.

module audio_out_dec #(
    parameter int DECIM     = 125,     // clocks per filter sample
    parameter int R_OFFSET  = 63,      // right channel's window starts this many clocks after the left's
    parameter int MUTE_LOG2 = 13,      // output muted for 2^MUTE_LOG2 audio_clk strobes after reset
    // constants x 2^20, for clk / DECIM = 432 kHz (sim/audio_out/design_dec.py)
    parameter int C_GAIN = 1551,       // g: unity-gain numerator, the 1/DECIM of the average and audio_out's -0.24 dB
    parameter int C_A1   = 2746244,    // -a1
    parameter int C_A2   = -2419484,   // -a2
    parameter int C_A3   = 715588,     // -a3
    parameter int C_DC   = -227,       // -c: DC blocker corner = fs * c / 2 pi
    // 1 = the product is an explicit Gowin MULT12X12 (the one DSP cell with
    // hardware proof on the GW5A, instantiated by name so a .cst can place it);
    // 0 = an inferred 12 x 12 multiply, for other families.
    parameter bit USE_MULT12X12 = 1
) (
    input  wire               clk,
    input  wire               reset,
    input  wire signed [15:0] core_l,
    input  wire signed [15:0] core_r,
    input  wire               audio_clk,   // one-clock strobe at the output sample rate (mute timing only)
    output wire        [15:0] audio_l,
    output wire        [15:0] audio_r
);

    localparam int W = 29;                 // state width
    localparam int CW = $clog2(DECIM);

    // ---- averaging: a running sum per channel, restarted every DECIM clocks ----
    reg [CW-1:0] cnt_r = '0;
    wire start_l_w = (cnt_r == '0);
    wire start_r_w = (cnt_r == CW'(R_OFFSET));
    reg signed [22:0] box_l_r = '0, box_r_r = '0;
    always @(posedge clk) begin
        if (reset) cnt_r <= '0;
        else       cnt_r <= (cnt_r == CW'(DECIM - 1)) ? '0 : cnt_r + 1'b1;
        // on its start clock each register holds the sum of the last DECIM samples
        box_l_r <= start_l_w ? 23'(core_l) : box_l_r + 23'(core_l);
        box_r_r <= start_r_w ? 23'(core_r) : box_r_r + 23'(core_r);
    end

    // ---- sequencer: 6 products of 7 clocks each per channel ----
    reg       run_r = 1'b0;
    reg       ch_r  = 1'b0;                // 0 = left
    reg [2:0] p_r   = 3'd0;                // product 0..5
    reg [2:0] k_r   = 3'd0;                // 0..4 issue a partial, 5 waits, 6 = result
    wire      rt_w  = run_r && (k_r == 3'd6);
    always @(posedge clk) begin
        if (reset) run_r <= 1'b0;
        else if (start_l_w || start_r_w) begin
            run_r <= 1'b1; ch_r <= start_r_w; p_r <= 3'd0; k_r <= 3'd0;
        end else if (run_r) begin
            if (k_r == 3'd6) begin
                k_r <= 3'd0;
                if (p_r == 3'd5) run_r <= 1'b0;
                else             p_r   <= p_r + 3'd1;
            end else k_r <= k_r + 3'd1;
        end
    end

    // ---- operand and constant ----
    wire signed [W-1:0] res_w;
    reg  signed [30:0]  opr_r = '0;
    always @(posedge clk) begin
        if (start_l_w)      opr_r <= {box_l_r, 8'd0};
        else if (start_r_w) opr_r <= {box_r_r, 8'd0};
        else if (rt_w && (p_r == 3'd0 || p_r == 3'd4)) opr_r <= {res_w, 2'b00};   // y, then yhp
    end

    // {chi, clo}, both signed 12 bits, clo in -1024..1023
    function automatic [23:0] digits(input int c);
        int hi;
        hi = (c + 1024) >>> 11;
        digits = {12'(hi), 12'(c - hi * 2048)};
    endfunction
    reg [23:0] c_w;
    always @* begin
        case (p_r)
            3'd0:    c_w = digits(C_GAIN);
            3'd1:    c_w = digits(C_A1);
            3'd2:    c_w = digits(C_A2);
            3'd3:    c_w = digits(C_A3);
            3'd4:    c_w = digits(1 << 20);    // 1.0
            default: c_w = digits(C_DC);
        endcase
    end

    reg signed [11:0] ma_w, mb_w;
    always @* begin
        case (k_r)
            3'd0, 3'd2: ma_w = {{3{opr_r[30]}}, opr_r[30:22]};
            3'd3:       ma_w = {1'b0, opr_r[10:0]};
            default:    ma_w = {1'b0, opr_r[21:11]};       // 1, 4
        endcase
        case (k_r)
            3'd2, 3'd4: mb_w = c_w[11:0];                  // clo
            default:    mb_w = c_w[23:12];                 // chi: 0, 1, 3
        endcase
    end

    wire signed [23:0] prod_w;
    generate if (USE_MULT12X12) begin : g_prim
        // combinational, every register stage bypassed: the configuration
        // hdl/support/iir_filter_gw5a.v proved on the a2p25
        MULT12X12 #(.AREG_CLK("BYPASS"), .BREG_CLK("BYPASS"), .PREG_CLK("BYPASS"), .OREG_CLK("BYPASS"))
            m_p (.DOUT(prod_w), .A(ma_w), .B(mb_w), .CLK(2'b00), .CE(2'b00), .RESET(2'b00));
    end else begin : g_infer
        assign prod_w = ma_w * mb_w;
    end endgenerate

    // ---- accumulate, one clock behind the issue ----
    reg signed [23:0] prod_r = '0;
    reg        [2:0]  kd_r   = 3'd7;
    reg               rund_r = 1'b0;
    reg signed [43:0] acc_r  = '0;
    always @(posedge clk) begin
        prod_r <= prod_w;
        kd_r   <= k_r;
        rund_r <= run_r;
        if (rund_r) begin
            case (kd_r)
                3'd0:       acc_r <= 44'(prod_r);
                3'd1, 3'd3: acc_r <= (acc_r <<< 11) + 44'(prod_r);
                3'd2, 3'd4: acc_r <= acc_r + 44'(prod_r);
                default: ;
            endcase
        end
    end

    // ---- state: a queue, head = the state the current product adds to ----
    // Order per channel t0, t1, t2, nlp; the other channel's four follow.
    reg signed [W-1:0] ring_r [0:7];
    wire signed [W-1:0] head_w = (p_r == 3'd3) ? '0 : ring_r[0];
    // round to nearest; the DC update (product 5) away from zero instead
    wire rnd_w = (p_r == 3'd5) ? (!acc_r[43] && |acc_r[10:0]) : acc_r[10];
    assign res_w = head_w + acc_r[11 +: W] + W'(rnd_w);

    wire store_w = rt_w && (p_r == 3'd1 || p_r == 3'd2 || p_r == 3'd3 || p_r == 3'd5);
    reg  shift_late_r = 1'b0;                              // t0', t1': store, then drop the head
    wire shift_w = (rt_w && (p_r == 3'd0 || p_r == 3'd5)) || shift_late_r;
    integer i;
    always @(posedge clk) begin
        if (reset) begin
            for (i = 0; i < 8; i = i + 1) ring_r[i] <= '0;
            shift_late_r <= 1'b0;
        end else begin
            shift_late_r <= rt_w && (p_r == 3'd1 || p_r == 3'd2);
            if (shift_w) for (i = 0; i < 7; i = i + 1) ring_r[i] <= ring_r[i + 1];
            if (store_w) ring_r[7] <= res_w;
        end
    end

    // ---- output: yhp / 2^11, clamped ----
    wire signed [W-12:0] yq_w = res_w[W-1:11];             // 18 bits
    wire [15:0] yclamp_w = (yq_w > 18'sd32767)  ? 16'h7FFF :
                           (yq_w < -18'sd32768) ? 16'h8000 : yq_w[15:0];
    reg [15:0] out_l_r = '0, out_r_r = '0;
    always @(posedge clk) begin
        if (reset) begin out_l_r <= '0; out_r_r <= '0; end
        else if (rt_w && p_r == 3'd4) begin
            if (ch_r) out_r_r <= yclamp_w;
            else      out_l_r <= yclamp_w;
        end
    end

    reg [MUTE_LOG2:0] mute_cnt_r = '0;
    always @(posedge clk) begin
        if (reset) mute_cnt_r <= '0;
        else if (audio_clk && !mute_cnt_r[MUTE_LOG2]) mute_cnt_r <= mute_cnt_r + 1'b1;
    end
    assign audio_l = mute_cnt_r[MUTE_LOG2] ? out_l_r : 16'd0;
    assign audio_r = mute_cnt_r[MUTE_LOG2] ? out_r_r : 16'd0;

endmodule
