// Fractional strobe divider: the same strobe, clock for clock, as the
// sign-bit phase accumulator
//
//     acc = -DEC;
//     strobe <= !acc[msb];
//     acc    <= acc + INC - (acc[msb] ? 0 : DEC);
//
// (INC strobes every DEC clocks, e.g. 48 kHz from 138.857 MHz = 7 / 20,250),
// for ratios where DEC mod INC == INC - 1. For those the accumulator's
// strobe spacing is LONG = ceil(DEC / INC) clocks, except one interval in
// every INC that is LONG - 1; its first strobe comes ceil(DEC / INC) + 1
// clocks after start, and the short interval is the one that begins when
// the accumulator wrapped to INC - 1.
//
// That accumulator is one carry chain as wide as DEC with a select on its
// own sign bit in front: at 138.857 MHz it was the a2p25's thinnest clk_pix
// path on some placements (+0.24 ns, 2026-12-30). Here the interval is a
// 12-bit down count kept as two 6-bit halves with registered zero flags, so
// no path is longer than a 6-bit decrement, plus a phase count 0..INC-1 that
// picks the interval. sim/audio_strobe compares the two every clock.
module audio_strobe_div #(
    parameter int INC = 7,
    parameter int DEC = 20_250
) (
    input  wire  clk,
    output logic strobe_o = 1'b0
);
    localparam int LONG  = (DEC + INC - 1) / INC;      // ceil(DEC / INC)
    localparam int PH0   = LONG * INC - DEC;           // accumulator value at its first wrap
    localparam logic [11:0] R_LONG  = 12'(LONG - 1);
    localparam logic [11:0] R_SHORT = 12'(LONG - 2);
    localparam logic [11:0] R_FIRST = 12'(LONG);

    // synthesis translate_off
    initial if (DEC % INC != INC - 1 || LONG > 4095 || INC > 16)
        $error("audio_strobe_div: ratio %0d / %0d is not one this divider reproduces", INC, DEC);
    // synthesis translate_on

    logic [5:0] lo   = R_FIRST[5:0];
    logic [5:0] hi   = R_FIRST[11:6];
    logic       lo_z = (R_FIRST[5:0]  == 6'd0);
    logic       hi_z = (R_FIRST[11:6] == 6'd0);
    logic [3:0] ph   = 4'(PH0);
    logic       ph_last = (PH0 == INC - 1);            // this interval is the short one

    wire        term_w   = lo_z && hi_z;
    wire [11:0] reload_w = ph_last ? R_SHORT : R_LONG;

    always_ff @(posedge clk) begin
        strobe_o <= term_w;
        if (term_w) begin
            lo      <= reload_w[5:0];
            hi      <= reload_w[11:6];
            lo_z    <= (reload_w[5:0]  == 6'd0);
            hi_z    <= (reload_w[11:6] == 6'd0);
            ph      <= ph_last ? 4'd0 : ph + 4'd1;
            ph_last <= ph_last ? (INC == 1) : (ph == 4'(INC - 2));
        end else begin
            lo   <= lo - 6'd1;
            lo_z <= (lo == 6'd1);
            if (lo_z) begin
                hi   <= hi - 6'd1;
                hi_z <= (hi == 6'd1);
            end
        end
    end
endmodule
