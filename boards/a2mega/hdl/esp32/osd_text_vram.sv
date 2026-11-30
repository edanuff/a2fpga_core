//
// OSD text page RAM — the ESP32's menu/console text (XFER SPACE 1), 2 KB.
//
// (c) 2026 Ed Anuff <ed@a2fpga.com>
//
// Permission to use, copy, modify, and/or distribute this software for any
// purpose with or without fee is hereby granted, provided that the above
// copyright notice and this permission notice appear in all copies.
//
// THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
// WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
// MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
// ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
// WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
// ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
// OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
//
// Description:
//
// The ESP32 writes Apple II screen codes at linear addresses (the firmware
// contract on every board): addr[9:0] = y*40 + x of a 40x24 page, addr[10]
// selects the main (0) or aux (1) half of each cell — the aux half is the
// extra column of 80-column text (screen column 2x+0 = aux, 2x+1 = main).
//
// APPLE_LAYOUT = 0 (overlay cores): stored as written, read linearly by
// osd_text_overlay.
//
// APPLE_LAYOUT = 1 (video-bank cores): the write address is placed at the
// Apple II text-page address of its cell, the way the shadow memory holds
// text page 1, so the Apple II renderer reads it as its video bank 1
// (osd_text_bank_mux):
//
//     byte address = {A[9:0], aux}      A = (y & 7) * $80 + (y >> 3) * $28 + x
//
// i.e. the four bytes of a renderer word (Apple address pair A, A+1) are
// consecutive: main A, aux A, main A+1, aux A+1. Linear addresses 960-1023
// (past row 23) are dropped.
//
// Kept BYTE-WIDE on purpose: 2048 x 8 is one semi-dual-port block (SDPB x8).
// A 512 x 32 organisation would also hold the page, but the GW5A flow's
// Convert_SDP32_36_to_SDP16_18 option (on in every a2fpga project) splits
// each x32/x36 SDP primitive into two blocks. The reader pays with four
// byte reads per word instead.
//
module osd_text_vram #(
    parameter APPLE_LAYOUT = 0
) (
    input  wire        clk,
    input  wire        we_i,
    input  wire [10:0] waddr_i,         // {aux, y*40+x}
    input  wire [7:0]  wdata_i,

    input  wire        rclk,
    input  wire [10:0] raddr_i,
    output reg  [7:0]  rdata_o          // registered: raddr at edge n, data after edge n
);

    reg [7:0] mem [0:2047] /* synthesis syn_ramstyle = "block_ram" */;

    wire        we_w;
    wire [10:0] wa_w;
    wire [7:0]  wd_w;

    generate if (APPLE_LAYOUT) begin : g_apple
        // Linear index -> Apple text address, three registered stages (the
        // ESP32 writes one byte per SCLK, so latency is free):
        //   1: third = idx / 320, r = idx - third * 320       (r < 320)
        //   2: row7  = r / 40                                  (0..7)
        //   3: A = row7 * 128 + third * 40 + (r - row7 * 40)
        reg       s1_we, s2_we, s3_we;
        reg       s1_aux, s2_aux, s3_aux;
        reg [7:0] s1_d, s2_d, s3_d;
        reg [1:0] s1_third, s2_third;
        reg [8:0] s1_r, s2_r;
        reg [2:0] s2_row7;
        reg [9:0] s3_a;

        wire [9:0] idx_w = waddr_i[9:0];

        always @(posedge clk) begin
            s1_we  <= we_i && (idx_w < 10'd960);
            s1_aux <= waddr_i[10];
            s1_d   <= wdata_i;
            if (idx_w >= 10'd640)      begin s1_third <= 2'd2; s1_r <= 9'(idx_w - 10'd640); end
            else if (idx_w >= 10'd320) begin s1_third <= 2'd1; s1_r <= 9'(idx_w - 10'd320); end
            else                       begin s1_third <= 2'd0; s1_r <= idx_w[8:0];          end

            s2_we    <= s1_we;
            s2_aux   <= s1_aux;
            s2_d     <= s1_d;
            s2_third <= s1_third;
            s2_r     <= s1_r;
            s2_row7  <= (s1_r >= 9'd280) ? 3'd7 : (s1_r >= 9'd240) ? 3'd6 :
                        (s1_r >= 9'd200) ? 3'd5 : (s1_r >= 9'd160) ? 3'd4 :
                        (s1_r >= 9'd120) ? 3'd3 : (s1_r >=  9'd80) ? 3'd2 :
                        (s1_r >=  9'd40) ? 3'd1 : 3'd0;

            s3_we  <= s2_we;
            s3_aux <= s2_aux;
            s3_d   <= s2_d;
            // r - row7*40 < 40; third*40 in {0, 40, 80}
            s3_a   <= {s2_row7, 7'd0} + 10'(s2_third * 6'd40) + 10'(s2_r - 9'(s2_row7 * 6'd40));
        end

        assign we_w = s3_we;
        assign wa_w = {s3_a, s3_aux};
        assign wd_w = s3_d;
    end else begin : g_linear
        assign we_w = we_i;
        assign wa_w = waddr_i;
        assign wd_w = wdata_i;
    end endgenerate

    always @(posedge clk) begin
        if (we_w)
            mem[wa_w] <= wd_w;
    end

    always @(posedge rclk) begin
        rdata_o <= mem[raddr_i];
    end

endmodule
