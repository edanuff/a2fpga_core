//
// OSD text bank writer — copies the ESP32's 40x24 menu/console text page
// into text bank 1 of the shadow memory, where the Apple II text renderer
// reads it when the ESP32 takes the screen (video_control_if.enable).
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
// The a2fpga OSD is the video-bank mechanism: the MCU's text lives in a
// second text bank of the shadow memory and video_control_if.enable makes
// the shared renderer (apple_video_gen) read that bank with forced modes.
// This is the a2mega's write side of it.
//
// The ESP32 keeps its XFER SPACE 1 contract (screen codes, linear y*40+x,
// into the connector's 2 KB text RAM). Its bytes cannot go to the PSRAM as
// they arrive: a page repaint is 960 bytes at one byte per SCLK (13.5 clk at
// 4 MHz) with no back-pressure, while a single-word PSRAM write takes about
// as long. So the text RAM is the write buffer and this module does the
// placement: whenever the page has changed it walks the 480 character pairs
// and writes each as ONE WHOLE WORD at the Apple II text address of its row
// ($0400 + (row & 7) * $80 + (row >> 3) * $28), in the shadow's lane order
// {odd aux, odd main, even aux, even main}:
//
//     {8'hA0, char[x+1], 8'hA0, char[x]}        x even
//
// The 40-column renderer takes the main lanes; the aux lanes get a blank.
// Whole words on purpose: no dependence on the PSRAM's byte-mask (RWDS)
// timing, which is the first thing to go on a marginal build.
//
// A write that lands during a pass marks the page dirty again, so the pass
// that follows the last write always copies the final page. Nothing can
// overflow, whatever the link speed or however long the port is starved.
//
// The memory side is one mem_port_if client, wired as discrete members (see
// ddr3_debug_reader.sv for why). It is meant for the arbiter's LOWEST
// priority port, shared with the debug reader: mem_available_i is the
// port's available AND "the other user is not firing this cycle". Writes
// complete silently, so issuing is all there is to it.
//
module osd_text_bank_writer #(
    // Absolute word address of shadow text bank 1 (shadow base + 21'h8000:
    // the read side is {bank, addr[15:1]} relative to the shadow base)
    parameter [20:0] TEXT_BANK_WORD_BASE = 21'h058000
) (
    input  wire        clk,
    input  wire        rst_n,

    input  wire        dirty_i,           // pulse: the ESP32 wrote the text RAM
    input  wire        enable_i,          // video takeover; a pass runs when it rises

    // Text RAM read port (registered read on clk)
    output wire [10:0] vram_addr_o,
    input  wire [7:0]  vram_data_i,

    // mem_port_if members
    output wire        mem_wr_o,
    output wire [20:0] mem_addr_o,
    output wire [31:0] mem_data_o,
    input  wire        mem_available_i,

    output wire        busy_o             // a pass is running or owed
);

    localparam [9:0] ROW0_WORD = 10'h200;       // $0400 >> 1

    localparam [1:0] ST_IDLE = 2'd0;
    localparam [1:0] ST_EVEN = 2'd1;    // even column addressed
    localparam [1:0] ST_ODD  = 2'd2;    // even char valid, odd column addressed
    localparam [1:0] ST_WR   = 2'd3;    // odd char latched last cycle; issue the word

    reg [1:0] state_r;
    reg       dirty_r;
    reg       enable_d_r;

    reg [9:0] idx_r;        // linear text RAM index, y*40+x
    reg [4:0] pair_r;       // 0..19 within the row
    reg [4:0] row_r;        // 0..23
    reg [9:0] row_word_r;   // word address of the row's first pair, bank-relative
    reg [9:0] waddr_r;
    reg [7:0] even_r;
    reg [7:0] odd_r;
    reg       odd_valid_r;

    wire wr_fire_w  = (state_r == ST_WR) && odd_valid_r && mem_available_i;
    wire last_w     = (row_r == 5'd23) && (pair_r == 5'd19);

    assign vram_addr_o = {1'b0, idx_r};
    assign mem_wr_o    = wr_fire_w;
    assign mem_addr_o  = TEXT_BANK_WORD_BASE + {11'b0, waddr_r};
    assign mem_data_o  = {8'hA0, odd_r, 8'hA0, even_r};
    assign busy_o      = dirty_r || (state_r != ST_IDLE);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_r     <= ST_IDLE;
            dirty_r     <= 1'b1;        // first pass: bank 1 = the text RAM
            enable_d_r  <= 1'b0;
            idx_r       <= 10'd0;
            pair_r      <= 5'd0;
            row_r       <= 5'd0;
            row_word_r  <= ROW0_WORD;
            waddr_r     <= ROW0_WORD;
            even_r      <= 8'hA0;
            odd_r       <= 8'hA0;
            odd_valid_r <= 1'b0;
        end else begin
            enable_d_r <= enable_i;

            // Set wins over the clear at pass start
            if (dirty_i || (enable_i && !enable_d_r))
                dirty_r <= 1'b1;
            else if (state_r == ST_IDLE)
                dirty_r <= 1'b0;

            case (state_r)
                ST_IDLE: begin
                    idx_r      <= 10'd0;
                    pair_r     <= 5'd0;
                    row_r      <= 5'd0;
                    row_word_r <= ROW0_WORD;
                    if (dirty_r)
                        state_r <= ST_EVEN;
                end

                ST_EVEN: begin
                    idx_r       <= idx_r + 10'd1;
                    waddr_r     <= row_word_r + {5'b0, pair_r};
                    odd_valid_r <= 1'b0;
                    state_r     <= ST_ODD;
                end

                ST_ODD: begin
                    even_r  <= vram_data_i;
                    idx_r   <= idx_r + 10'd1;
                    state_r <= ST_WR;
                end

                ST_WR: begin
                    if (!odd_valid_r) begin
                        odd_r       <= vram_data_i;
                        odd_valid_r <= 1'b1;
                    end
                    if (wr_fire_w) begin
                        if (pair_r == 5'd19) begin
                            pair_r     <= 5'd0;
                            row_r      <= row_r + 5'd1;
                            // next row: +$80, or back to the top third + $28
                            row_word_r <= (row_r[2:0] == 3'd7) ? row_word_r - 10'h1C0 + 10'h014
                                                               : row_word_r + 10'h040;
                        end else begin
                            pair_r <= pair_r + 5'd1;
                        end
                        state_r <= last_w ? ST_IDLE : ST_EVEN;
                    end
                end
            endcase
        end
    end

endmodule
