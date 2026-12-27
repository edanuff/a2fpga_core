// tb_wire18.sv — 18 bpp (RGB 6 bpc) main-link packing, 1080p CVT-RB
// blanking on RBR x 2 (dp_transmitter WIRE_BPP = 18).
//
// Drives the whole dp_transmitter (DP_VENDOR_DPHY export, sim pixel clock)
// with a coordinate-hash picture and a 48 kHz audio strobe, and decodes the
// stream that goes to the scrambler (msa_merged_data) independently:
//
//   - per lane, the bytes between BE and BS (FS..FE fill removed) are read
//     as one MSB-first bit stream of 18-bit pixels, the DP 1.2 Table 2-9
//     mapping, and every pixel is compared with the top six bits of the
//     picture at (2n + lane, line)
//   - every active line carries exactly H_VISIBLE / 2 pixels per lane and
//     ends on a byte boundary; no control symbol other than FS/FE appears
//     inside a line (an audio packet overrunning its gap would show here)
//   - 1080 BE per frame, no FIFO underrun, no packer restart, MISC0 = 6 bpc
//   - audio packets (SS) do get inserted in the hblank gap
//
// The packer's own shadow-walk $fatal assertions run as well.
//
// Run (Verilator 5):
//   cd hdl/displayport && verilator --binary --timing -Wno-fatal -Wno-lint \
//     -Wno-style -DDP_VENDOR_DPHY --top-module tb_wire18 -Mdir /tmp/tb_wire18 \
//     sim/tb_wire18.sv dp_transmitter.sv video/*.v audio/*.v audio/*.sv \
//     auxch/*.v core/*.v gowin/afe_adjust_seq.v && /tmp/tb_wire18/Vtb_wire18
`timescale 1ns / 1ps

// Second timing (2088 total, 138.857 MHz = 81 MHz x 12/7, 96.4 % of the link,
// 61/62 data symbols per TU): add  -GH_TOT=2088 -GPIX_MULT=12 -GPIX_DIV=7
module tb_wire18 #(
    parameter int H_TOT    = 2080,
    parameter int PIX_MULT = 5,         // pixel clock = 81 MHz * PIX_MULT / PIX_DIV
    parameter int PIX_DIV  = 3
);

    localparam int H_VIS = 1920, V_VIS = 1080, V_TOT = 1111;
    localparam int FRAMES = 2;          // full frames checked (frame wrap included)

    // symbol half-period PIX_MULT, pixel half-period PIX_DIV: the period
    // ratio is exactly PIX_MULT : PIX_DIV
    logic clk_sym = 0, clk_pix = 0, clk100 = 0;
    always #(PIX_MULT) clk_sym = ~clk_sym;
    always #(PIX_DIV)  clk_pix = ~clk_pix;
    always #7  clk100  = ~clk100;

    logic reset = 1;
    initial begin
        repeat (20) @(posedge clk_sym);
        reset = 0;
    end

    logic        clk_pixel;
    logic [10:0] cx, cy;
    logic [23:0] rgb;
    logic        clk_audio = 0;
    logic [15:0] audio_sample_word [1:0];
    logic [79:0] ext_tx_symbols;
    logic [3:0]  ext_powerup_channel;

    function automatic [23:0] picture(input int x, input int y);
        logic [7:0] r, g, b;
        r = 8'(x * 7 + y * 3);
        g = 8'((x ^ (y << 1)) + (x >> 5));
        b = 8'((x >> 3) + y * 5 + 8'h5A);
        picture = {r, g, b};
    endfunction

    always_ff @(posedge clk_pixel)
        rgb <= picture(int'(cx), int'(cy));

    // 48 kHz strobe: 135e6 / 48e3 = 2812.5 pixel clocks
    int aud_div = 0;
    always_ff @(posedge clk_pixel) begin
        clk_audio <= 1'b0;
        if (aud_div >= 5625) begin
            aud_div   <= aud_div - 5625 + 2;
            clk_audio <= 1'b1;
            audio_sample_word[0] <= audio_sample_word[0] + 16'd257;
            audio_sample_word[1] <= audio_sample_word[1] - 16'd131;
        end else
            aud_div <= aud_div + 2;
    end
    initial begin
        audio_sample_word[0] = 16'h0100;
        audio_sample_word[1] = 16'hFF00;
    end

    dp_transmitter #(
        .LANE_COUNT (2), .LINK_RATE_MBPS (1620),
        .H_VISIBLE (H_VIS), .H_TOTAL (H_TOT), .H_SYNC_WIDTH (32), .H_START (112),
        .V_VISIBLE (V_VIS), .V_TOTAL (V_TOT), .V_SYNC_WIDTH (5),  .V_START (28),
        .V_SYNC_ACTIVE_HIGH (1'b0),
        .WIRE_BPP (18),
        .PIXEL_CLK_MULT (PIX_MULT), .PIXEL_CLK_DIV (PIX_DIV)
    ) dut (
        .clk100 (clk100), .refclk0 (1'b0), .refclk1 (1'b0),
        .sim_clk_pixel (clk_pix), .reset (reset),
        .clk_audio (clk_audio), .audio_sample_word (audio_sample_word),
        .clk_pixel (clk_pixel), .rgb (rgb), .cx (cx), .cy (cy),
        .hpd (1'b0), .auxch_in (1'b1),
        .ext_symbol_clk (clk_sym), .ext_tx_running (4'b0011),
        .ext_tx_symbols (ext_tx_symbols), .ext_powerup_channel (ext_powerup_channel),
        .drp_dbg_idx (5'd0)
    );

    // ------------------------------------------------------------------
    // Independent decoder on the pre-scrambler stream
    // ------------------------------------------------------------------
    localparam [8:0] BE = 9'b111111011, BS = 9'b110111100,
                     FS = 9'b111111110, FE = 9'b111110111, SS = 9'b101011100;

    int        errors = 0;
    int        line_no [2];             // active line index within the frame
    int        frame_no [2];
    int        pix_cnt [2];
    int        nbits [2];
    logic [31:0] acc [2];
    bit        in_line [2], in_fill [2];
    int        be_total = 0, ss_total = 0, pixels_ok = 0;
    bit        done = 0;

    task automatic fail(input string msg);
        errors++;
        if (errors <= 20) $display("FAIL: %s (t=%0t)", msg, $time);
    endtask

    task automatic take_symbol(input int lane, input logic [8:0] s);
        logic [17:0] got, want;
        logic [23:0] p;
        if (!in_line[lane]) begin
            if (s == BE) begin
                in_line[lane] = 1; in_fill[lane] = 0;
                pix_cnt[lane] = 0; nbits[lane] = 0; acc[lane] = '0;
                if (lane == 0) be_total++;
            end else if (s == SS && lane == 0)
                ss_total++;
        end else if (s == BS) begin
            if (pix_cnt[lane] != H_VIS / 2)
                fail($sformatf("lane %0d line %0d: %0d pixels", lane, line_no[lane], pix_cnt[lane]));
            if (nbits[lane] != 0)
                fail($sformatf("lane %0d line %0d: %0d bits left over", lane, line_no[lane], nbits[lane]));
            in_line[lane] = 0;
            if (line_no[lane] == V_VIS - 1) begin
                line_no[lane] = 0;
                frame_no[lane]++;
            end else
                line_no[lane]++;
        end else if (s == FS) begin
            if (in_fill[lane]) fail("FS inside fill");
            in_fill[lane] = 1;
        end else if (s == FE) begin
            if (!in_fill[lane]) fail("FE without FS");
            in_fill[lane] = 0;
        end else if (s[8]) begin
            fail($sformatf("lane %0d line %0d: control symbol %03x inside the line", lane, line_no[lane], s));
        end else if (!in_fill[lane]) begin
            acc[lane]   = {acc[lane][23:0], s[7:0]};
            nbits[lane] = nbits[lane] + 8;
            while (nbits[lane] >= 18) begin
                got  = 18'(acc[lane] >> (nbits[lane] - 18));
                p    = picture(2 * pix_cnt[lane] + lane, line_no[lane]);
                want = {p[23:18], p[15:10], p[7:2]};
                if (got !== want)
                    fail($sformatf("lane %0d frame %0d line %0d pixel %0d: got %05x want %05x",
                                   lane, frame_no[lane], line_no[lane], 2 * pix_cnt[lane] + lane, got, want));
                else
                    pixels_ok++;
                pix_cnt[lane]++;
                nbits[lane] = nbits[lane] - 18;
            end
        end
    endtask

    logic running_d = 0;
    always @(posedge clk_sym) begin
        if (!reset && !done) begin
            for (int k = 0; k < 2; k++)          // slot 0 then slot 1
                for (int l = 0; l < 2; l++)
                    take_symbol(l, dut.msa_merged_data[18*l + 9*k +: 9]);
            if (dut.fifo_underrun) fail("pixel FIFO underrun");
            running_d <= dut.i_video_stream_packer.running;
            if (running_d && !dut.i_video_stream_packer.running) fail("packer restarted");
            if (frame_no[0] == FRAMES && frame_no[1] == FRAMES && line_no[0] == 4 && line_no[1] == 4)
                done = 1;
        end
    end

    initial begin
        wait (done);
        if (be_total != FRAMES * V_VIS + 4)
            fail($sformatf("BE count %0d, expected %0d", be_total, FRAMES * V_VIS + 4));
        if (dut.g_msa2.i_msa.misc0 !== 8'h01)
            fail($sformatf("MISC0 = %02x, expected 01 (6 bpc RGB, synchronous clock)", dut.g_msa2.i_msa.misc0));
        if (ss_total < 100)
            fail($sformatf("only %0d secondary packets seen", ss_total));
        $display("BS_POS=%0d SYMS_PER_LINE=%0d valid/TU=%0d/%0d  pixels checked=%0d  SS packets=%0d",
                 dut.i_video_stream_packer.BS_POS, dut.SYMS_PER_LINE,
                 dut.VALID_NUM, dut.VALID_DEN, pixels_ok, ss_total);
        if (errors == 0) $display("PASS: tb_wire18");
        else             $display("FAIL: tb_wire18, %0d errors", errors);
        $finish;
    end

    initial begin
        #1_200_000_000;
        $display("FAIL: tb_wire18 timeout (frames %0d/%0d, lines %0d/%0d, errors %0d)",
                 frame_no[0], frame_no[1], line_no[0], line_no[1], errors);
        $finish;
    end

endmodule
