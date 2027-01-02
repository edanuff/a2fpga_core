//
// Multi-port HyperRAM arbiter (mem_port_if clients -> hyperram_ctrl)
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
// The HyperRAM counterpart of hdl/ddr3/ddr3_ports.sv: N clients multiplexed
// onto one hyperram_ctrl, with the same client contract as ddr3_ports so
// framebuffer_1080p, the apple_memory shadow ports and sound_glu / the DOC
// wavetable port drop in unchanged:
//
//   - A client fires a request by asserting rd or wr for one cycle while
//     available is high. Each port queues up to two requests (available
//     drops only when both slots are full), so a client may fire on
//     consecutive cycles exactly as it does against ddr3_port_cdc.
//   - ready pulses once per READ beat with the word on q. Writes complete
//     silently (ddr3_ports never pulses ready for a write either).
//   - rd with burst=0: one beat, the addressed word.
//     rd with burst=1: PORT_BURST_WORDS[port] beats from the address
//     rounded down to that burst (4 = the DDR3 128-bit word; 8 for the
//     framebuffer read port).
//   - wr on WIDE_WR_PORT: 4 consecutive words {wide_wr_data_hi, data} at
//     the address rounded down to 4, all bytes.
//     wr elsewhere: one word, byte_en honoured.
//   - Clients address 32-bit words from 0; PORT_BASE_ADDR is added here.
//
// This module takes the client signals as flat vectors (port p is field p of
// each vector). hyperram_ports_if.sv wraps it with a mem_port_if array for
// the board tops; the flat form is what the simulation harness drives
// (iverilog has no interface-array ports) and it also sidesteps the Gowin
// interface-array flattening bug noted in ddr3_port_cdc.sv.
//
// Same clock as the clients (hyperram_ctrl's user side is on clk), so no
// CDC and no settle states. Static priority, port 0 highest; a granted
// request runs to completion before the next pick.
//
// WIDE_MERGE (1, 2 or 4; default 1 = off): how many queued WIDE_WR_PORT
// requests one transaction may carry. The port's queue is as deep, and
// requests waiting in it whose addresses follow on from each other (+4
// words, inside one 16-word block) go out as a single 8, 12 or 16-word
// write. A 4-word write costs 19 clk on the spine and a 16-word one 43, so
// a framebuffer that has fallen behind drains at 2.7 clk a word instead of
// 4.8; one that is keeping up still sees 4-word writes and no added delay.
// The port's base address must be a multiple of 16 words.
// Loading the controller's write buffer (one word a clk, up to 15) keeps
// the memory itself idle, so with WIDE_MERGE > 1 it gives way: if a port
// that would win the pick turns up, the arbiter serves it and carries on
// loading afterwards from where it stopped (nothing else writes the
// buffer). The longest a higher port waits behind a wide write is then the
// 16-word write itself, 25 clk, about what an 8-word read burst costs it;
// without this the SHR renderer's shadow reads ran late on every word.
//
// c_boost / BOOST_ABOVE: while a port holds its c_boost bit high, its
// waiting request is picked ahead of every port numbered BOOST_ABOVE or
// higher (ports below BOOST_ABOVE keep their place above it). It is for a
// client that normally belongs at the bottom but has a deadline: the
// framebuffer line fetch raises it when the display is about to catch up
// with it (a2mega, 2026-12-27). Tie c_boost to 0 for plain static priority.
//
`timescale 1ns / 1ps

module hyperram_ports #(
    parameter NUM_PORTS       = 4,
    parameter PORT_ADDR_WIDTH = 21,          // 32-bit words (8 MB)
    // Packed per-port tables, port 0 in the least significant field:
    //   PORT_BASE_ADDR   {base[N-1], ..., base[0]}  word addresses
    //   PORT_BURST_WORDS {len[N-1],  ..., len[0]}   1..16 each
    parameter [NUM_PORTS*PORT_ADDR_WIDTH-1:0] PORT_BASE_ADDR   = '0,
    parameter [NUM_PORTS*5-1:0]               PORT_BURST_WORDS = {NUM_PORTS{5'd4}},
    parameter integer WIDE_WR_PORT    = -1,
    parameter integer WIDE_MERGE      = 1,
    parameter integer BOOST_ABOVE     = 0
) (
    input  wire clk,
    input  wire rst_n,

    // clients, flat (field p = port p)
    input  wire [NUM_PORTS-1:0]                 c_rd,
    input  wire [NUM_PORTS-1:0]                 c_wr,
    input  wire [NUM_PORTS-1:0]                 c_burst,
    input  wire [NUM_PORTS*PORT_ADDR_WIDTH-1:0] c_addr,
    input  wire [NUM_PORTS*32-1:0]              c_data,
    input  wire [NUM_PORTS*4-1:0]               c_be,
    input  wire [95:0]                          wide_wr_data_hi,   // WIDE_WR_PORT words 1..3
    input  wire [NUM_PORTS-1:0]                 c_boost,           // see BOOST_ABOVE
    output wire [NUM_PORTS-1:0]                 c_available,
    output reg  [NUM_PORTS-1:0]                 c_ready,
    output reg  [31:0]                          c_q,               // shared read-beat bus

    // hyperram_ctrl user interface
    input  wire                       hr_ready,
    input  wire                       hr_init_done,
    output reg                        hr_req,
    output reg                        hr_we,
    output reg  [PORT_ADDR_WIDTH-1:0] hr_addr,
    output reg  [4:0]                 hr_len,
    output reg  [31:0]                hr_wdata,
    output reg  [3:0]                 hr_wbe,
    output reg                        hr_wbuf_we,
    output reg  [3:0]                 hr_wbuf_idx,
    output reg  [31:0]                hr_wbuf_data,
    output reg  [3:0]                 hr_wbuf_be,
    input  wire                       hr_rvalid,
    input  wire [31:0]                hr_rdata,
    input  wire                       hr_done,

    output wire [NUM_PORTS-1:0]       dbg_req_pending,
    output wire [3:0]                 dbg_state
);
    localparam PORT_IDX_WIDTH = (NUM_PORTS > 1) ? $clog2(NUM_PORTS) : 1;
    localparam AW = PORT_ADDR_WIDTH;

    // Per-port constants, selected by a mux over constant slices. Indexing
    // the packed tables with a variable (TABLE[p*AW +: AW]) made
    // GowinSynthesis build p*AW and p*5 as DSP multipliers: two fixed DSP
    // cells in the arbiter's address path (2026-12-09).
    function automatic [AW-1:0] base_of(input integer p);
        integer k;
        begin
            base_of = '0;
            for (k = 0; k < NUM_PORTS; k = k + 1)
                if (p == k) base_of = PORT_BASE_ADDR[k*AW +: AW];
        end
    endfunction
    function automatic [4:0] burst_of(input integer p);
        integer k;
        begin
            burst_of = 5'd0;
            for (k = 0; k < NUM_PORTS; k = k + 1)
                if (p == k) burst_of = PORT_BURST_WORDS[k*5 +: 5];
        end
    endfunction

    // ---------------------------------------------------------------------
    // Per-port 2-entry request queue
    // ---------------------------------------------------------------------
    localparam REQ_W = 1 + AW + 32 + 4 + 1 + 96;   // {wr, addr, data, be, burst, wide_hi}

    // Every port has two slots; the wide-write port has four when
    // WIDE_MERGE > 2 (slots 2 and 3 exist only for it).
    localparam WQ4 = (WIDE_WR_PORT >= 0) && (WIDE_MERGE > 2);

    reg  [REQ_W-1:0]        q_slot0 [NUM_PORTS];
    reg  [REQ_W-1:0]        q_slot1 [NUM_PORTS];
    reg  [REQ_W-1:0]        w_slot2, w_slot3;
    reg  [2:0]              q_wr_ptr [NUM_PORTS];
    reg  [2:0]              q_rd_ptr [NUM_PORTS];
    wire [2:0]              q_cnt [NUM_PORTS];
    wire [NUM_PORTS-1:0]    q_empty, q_full, fire;
    reg  [NUM_PORTS-1:0]    q_pop;
    reg  [2:0]              pop_n;          // entries a wide-port pop removes (1..4)

    // Wide port: w_chain[slot] says the request in that slot follows on from
    // the one queued before it (address + 4 words, same 16-word block).
    reg  [3:0]              w_chain;
    reg  [AW-3:0]           w_last_r;
    reg                     w_last_valid_r;

    generate
        for (genvar gi = 0; gi < NUM_PORTS; gi++) begin : gen_q
            localparam IS_W4 = WQ4 && (gi == WIDE_WR_PORT);
            localparam IS_W  = (WIDE_WR_PORT >= 0) && (gi == WIDE_WR_PORT);
            assign q_cnt[gi]   = q_wr_ptr[gi] - q_rd_ptr[gi];
            assign q_empty[gi] = (q_cnt[gi] == 3'd0);
            assign q_full[gi]  = (q_cnt[gi] == (IS_W4 ? 3'd4 : 3'd2));
            assign c_available[gi] = hr_init_done && !q_full[gi];
            assign fire[gi] = c_available[gi] && (c_rd[gi] || c_wr[gi]);

            wire [REQ_W-1:0] req_w = {c_wr[gi], c_addr[gi*AW +: AW], c_data[gi*32 +: 32],
                                      c_be[gi*4 +: 4], c_burst[gi],
                                      (gi == WIDE_WR_PORT) ? wide_wr_data_hi : 96'd0};
            wire [1:0] widx_w = IS_W4 ? q_wr_ptr[gi][1:0] : {1'b0, q_wr_ptr[gi][0]};
            always_ff @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    q_wr_ptr[gi] <= 3'd0;
                    q_rd_ptr[gi] <= 3'd0;
                end else begin
                    if (fire[gi]) begin
                        if (widx_w == 2'd0) q_slot0[gi] <= req_w;
                        if (widx_w == 2'd1) q_slot1[gi] <= req_w;
                        q_wr_ptr[gi] <= q_wr_ptr[gi] + 3'd1;
                    end
                    if (q_pop[gi])
                        q_rd_ptr[gi] <= q_rd_ptr[gi] + (IS_W ? pop_n : 3'd1);
                end
            end
            if (IS_W) begin : g_wide
                wire [AW-3:0] blk_w = c_addr[gi*AW + 2 +: AW-2];
                always_ff @(posedge clk or negedge rst_n) begin
                    if (!rst_n) begin
                        w_chain        <= 4'd0;
                        w_last_valid_r <= 1'b0;
                        w_last_r       <= '0;
                    end else if (fire[gi]) begin
                        if (widx_w == 2'd2) w_slot2 <= req_w;
                        if (widx_w == 2'd3) w_slot3 <= req_w;
                        w_chain[widx_w] <= (WIDE_MERGE > 1) && c_wr[gi] && w_last_valid_r &&
                                           (blk_w == w_last_r + 1'b1) && (blk_w[1:0] != 2'd0);
                        w_last_r       <= blk_w;
                        w_last_valid_r <= c_wr[gi];
                    end
                end
            end
        end
    endgenerate

    // synthesis translate_off
    initial if (WIDE_WR_PORT >= 0 && WIDE_MERGE > 1 && base_of(WIDE_WR_PORT) % 16 != 0)
        $error("hyperram_ports: WIDE_MERGE needs the wide port's base on a 16-word boundary");
    initial if (WIDE_MERGE != 1 && WIDE_MERGE != 2 && WIDE_MERGE != 4)
        $error("hyperram_ports: WIDE_MERGE must be 1, 2 or 4");
    // synthesis translate_on

    assign dbg_req_pending = ~q_empty;

    // ---------------------------------------------------------------------
    // Arbiter
    // ---------------------------------------------------------------------
    localparam S_IDLE  = 4'd0;
    localparam S_LOAD  = 4'd1;   // decode the head request
    localparam S_WBUF  = 4'd2;   // wide write: words 1..3 into the write buffer
    localparam S_ISSUE = 4'd3;   // req when the controller is ready
    localparam S_WAIT  = 4'd4;   // beats out, then done
    reg [3:0] state;
    assign dbg_state = state;

    reg [PORT_IDX_WIDTH-1:0] active;
    reg                      a_wr, a_burst;
    reg [AW-1:0]             a_addr;
    reg [31:0]               a_data;
    reg [3:0]                a_be;
    reg [95:0]               a_hi;
    reg [3:0]                wbuf_n;
    reg [1:0]                a_more;        // wide write: further requests merged in (0..3)

    wire             a_wide  = (WIDE_WR_PORT >= 0) && (active == WIDE_WR_PORT[PORT_IDX_WIDTH-1:0]);
    // slot of the active port's k-th waiting request
    function automatic [REQ_W-1:0] slot_of(input [1:0] idx);
        begin
            if (a_wide && WQ4 && idx[1]) slot_of = idx[0] ? w_slot3 : w_slot2;
            else                         slot_of = idx[0] ? q_slot1[active] : q_slot0[active];
        end
    endfunction
    wire [1:0] h_idx = (a_wide && WQ4) ? q_rd_ptr[active][1:0] : {1'b0, q_rd_ptr[active][0]};
    wire [REQ_W-1:0] h = slot_of(h_idx);
    // wide write: how many of the requests behind the head go with it
    wire [2:0] w_cnt   = q_cnt[active];
    wire       w_m1    = (WIDE_MERGE > 1) && (w_cnt >= 3'd2) && w_chain[WQ4 ? h_idx + 2'd1 : {1'b0, ~h_idx[0]}];
    wire       w_m2    = WQ4 && w_m1 && (w_cnt >= 3'd3) && w_chain[h_idx + 2'd2];
    wire       w_m3    = WQ4 && w_m2 && (w_cnt >= 3'd4) && w_chain[h_idx + 2'd3];
    wire [1:0] w_more  = {1'b0, w_m1} + {1'b0, w_m2} + {1'b0, w_m3};
    // write-buffer word wbuf_n of the transaction: request wbuf_n / 4, word wbuf_n % 4
    wire [REQ_W-1:0] wb_req  = slot_of(WQ4 ? h_idx + wbuf_n[3:2] : {1'b0, h_idx[0] ^ wbuf_n[2]});
    wire [127:0]     wb_128  = {wb_req[95:0], wb_req[96+1+4 +: 32]};
    wire [31:0]      wb_word = wb_128[32*wbuf_n[1:0] +: 32];
    wire             h_wr    = h[REQ_W-1];
    wire [AW-1:0]    h_addr  = h[REQ_W-2 -: AW];
    wire [31:0]      h_data  = h[96+1+4 +: 32];
    wire [3:0]       h_be    = h[96+1 +: 4];
    wire             h_burst = h[96];
    wire [95:0]      h_hi    = h[95:0];

    // Ports that may be picked this cycle. A boosted waiting port hides the
    // un-boosted ports numbered BOOST_ABOVE and up.
    wire [NUM_PORTS-1:0] waiting_w = ~q_empty & ~q_pop;
    wire [NUM_PORTS-1:0] below_w   = ~({NUM_PORTS{1'b1}} << BOOST_ABOVE);   // ports 0 .. BOOST_ABOVE-1
    wire [NUM_PORTS-1:0] boosted_w = waiting_w & c_boost;
    wire [NUM_PORTS-1:0] pickable_w = (|boosted_w) ? (waiting_w & (below_w | c_boost)) : waiting_w;

    // S_WBUF gives way (WIDE_MERGE > 1) to a port that beats the wide port
    // at a pick: any waiting port numbered below it, or a boosted one.
    localparam WBUF_YIELD = (WIDE_WR_PORT >= 0) && (WIDE_MERGE > 1);
    wire [NUM_PORTS-1:0] above_wide_w = ~({NUM_PORTS{1'b1}} << ((WIDE_WR_PORT >= 0) ? WIDE_WR_PORT : 0));
    wire [NUM_PORTS-1:0] active_1h_w  = {{(NUM_PORTS-1){1'b0}}, 1'b1} << active;
    wire                 wbuf_yield_w = WBUF_YIELD && |(pickable_w & (above_wide_w | c_boost) & ~active_1h_w);
    reg                  w_resume_r;    // the head wide request has words 1..wbuf_n-1 loaded already

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state       <= S_IDLE;
            active      <= '0;
            hr_req      <= 1'b0;
            hr_we       <= 1'b0;
            hr_addr     <= '0;
            hr_len      <= 5'd1;
            hr_wdata    <= '0;
            hr_wbe      <= 4'hF;
            hr_wbuf_we  <= 1'b0;
            hr_wbuf_idx <= 4'd0;
            hr_wbuf_data<= '0;
            hr_wbuf_be  <= 4'hF;
            q_pop       <= '0;
            c_ready     <= '0;
            c_q         <= '0;
            a_wr <= 1'b0; a_burst <= 1'b0; a_addr <= '0; a_data <= '0; a_be <= '0; a_hi <= '0;
            wbuf_n      <= 4'd0;
            a_more      <= 2'd0;
            pop_n       <= 3'd1;
            w_resume_r  <= 1'b0;
        end else begin
            hr_req     <= 1'b0;
            hr_wbuf_we <= 1'b0;
            q_pop      <= '0;
            c_ready    <= '0;
            case (state)
                S_IDLE: begin : pick
                    // q_pop is still asserted in the first IDLE cycle after a
                    // transaction and its pointer update lands at the end of
                    // it: a port being popped must not be re-picked from its
                    // stale head (that re-issued finished requests).
                    integer i;
                    for (i = NUM_PORTS - 1; i >= 0; i = i - 1)
                        if (pickable_w[i]) begin
                            active <= i[PORT_IDX_WIDTH-1:0];
                            state  <= S_LOAD;
                        end
                end
                S_LOAD: begin
                    a_wr    <= h_wr;
                    a_burst <= h_burst;
                    a_data  <= h_data;
                    a_be    <= h_be;
                    a_hi    <= h_hi;
                    if (h_wr && a_wide) begin
                        a_addr <= (base_of(active) + h_addr) & ~{{(AW-2){1'b0}}, 2'b11};
                        if (!w_resume_r) begin
                            a_more <= w_more;
                            wbuf_n <= 4'd1;
                        end
                        state  <= S_WBUF;
                    end else if (!h_wr && h_burst) begin
                        a_addr <= (base_of(active) + h_addr) &
                                  ~({{(AW-5){1'b0}}, burst_of(active)} - {{(AW-1){1'b0}}, 1'b1});
                        state  <= S_ISSUE;
                    end else begin
                        a_addr <= base_of(active) + h_addr;
                        state  <= S_ISSUE;
                    end
                end
                S_WBUF: begin
                    // the controller accepts write-buffer loads while ready
                    if (wbuf_yield_w) begin
                        w_resume_r <= 1'b1;
                        state      <= S_IDLE;
                    end else if (hr_ready) begin
                        hr_wbuf_we   <= 1'b1;
                        hr_wbuf_idx  <= wbuf_n;
                        hr_wbuf_data <= wb_word;
                        hr_wbuf_be   <= 4'hF;
                        if (wbuf_n == {a_more, 2'b11}) state <= S_ISSUE;
                        wbuf_n <= wbuf_n + 4'd1;
                    end
                end
                S_ISSUE: begin
                    if (hr_ready) begin
                        hr_req   <= 1'b1;
                        hr_we    <= a_wr;
                        hr_addr  <= a_addr;
                        hr_wdata <= a_data;
                        if (a_wr) begin
                            hr_len <= a_wide ? {2'b00, a_more, 2'b00} + 5'd4 : 5'd1;
                            if (a_wide) w_resume_r <= 1'b0;
                            hr_wbe <= a_wide ? 4'hF : a_be;
                        end else begin
                            hr_len <= a_burst ? burst_of(active) : 5'd1;
                            hr_wbe <= 4'hF;
                        end
                        state <= S_WAIT;
                    end
                end
                S_WAIT: begin
                    if (hr_rvalid) begin
                        c_q             <= hr_rdata;
                        c_ready[active] <= 1'b1;
                    end
                    if (hr_done) begin
                        q_pop[active] <= 1'b1;
                        pop_n <= (a_wide && a_wr) ? {1'b0, a_more} + 3'd1 : 3'd1;
                        state <= S_IDLE;
                    end
                end
                default: state <= S_IDLE;
            endcase
        end
    end
endmodule
