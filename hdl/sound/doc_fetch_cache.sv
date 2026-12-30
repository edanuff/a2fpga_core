// Word cache + request ordering for the baseline DOC on an external memory.
//
// The DOC fetches one wavetable BYTE per oscillator per slot. On a shared
// memory (HyperRAM / DDR3 behind a serialized arbiter) that is ~15% of the
// bus at full oscillator load and every fetch has a hard ~840 ns deadline.
// Sequential walks at <= 1 byte/sample touch the same 32-bit word up to four
// times, so a small word cache cuts the traffic ~4x and answers hits in two
// cycles. 64 entries, direct-mapped on a hash of the word address (addr[7:2]
// ^ addr[13:8], so oscillators parked at the same offset of different
// 256-byte tables do not evict each other), 8-bit tag addr[15:8] (the index
// hash is invertible given the tag, so the pair identifies the word).
//
// Ordering (formerly doc_fetch_filter): the DOC wants at most one response at
// a time. Any outstanding memory read is superseded by the next DOC request —
// its word is still written into the cache when it returns, but it is not
// delivered. Only requests the port accepted (rd && available) are tracked;
// a request issued into a full port queue produces no response and the DOC
// times out on its own. A hit is never answered while a memory read for the
// SAME request could still be pending (there is only ever one live request).
//
// Coherency: valid bits are cleared on every GLU sound-RAM write and again
// when that write is actually issued to memory (the write sits in a queue;
// a miss in between could cache the pre-write word).
//
// Storage: data 64 x 32 in one single-port BSRAM (SP x32 = one 18 Kb block on
// GW5A, measured); fills yield to a same-cycle hit read and retry next cycle.
module doc_fetch_cache #(
    // Prefetch word+1 after a miss. Measured on the a2p25 (Marble Madness,
    // 2026-10-15): 5x the memory reads and more late fetches — real
    // instruments often step a whole word or more per sample, so word+1 is
    // rarely the next fetch. Off by default; kept for titles that prove
    // sequential (per-frame telemetry decides).
    parameter bit PREFETCH = 1'b0,
    // 1 = invalidate only the written word's line (default). 0 = the earlier
    // behaviour: every sound-RAM write clears all 64 valid bits. Kept as a
    // hardware control for the Arkanoid pop investigation (2026-10-15).
    parameter bit PER_WORD_INVALIDATE = 1'b1,
    // Diagnostic: 1 = never report a hit (every fetch goes to memory through
    // the response path; the data RAM is still filled). Hardware bisect of
    // the Arkanoid pops (2026-10-15): pops with hits disabled = response /
    // ordering path, clean = hit path.
    parameter bit HIT_DISABLE = 1'b0
) (
    input  wire        clk_i,
    input  wire        rst_n_i,
    // DOC side
    input  wire        req_i,          // DOC wave_rd (one-cycle pulse)
    input  wire [15:0] addr_i,         // byte address
    input  wire        flush_i,        // a sound-RAM word was written (or that write was issued to memory)
    input  wire [13:0] flush_waddr_i,  // ... its word address: only the matching line is invalidated
    output reg         valid_o,        // byte for the DOC's current request
    output reg  [7:0]  data_o,
    // memory port (single-word reads, in-order responses)
    output wire        mem_rd_o,
    output wire [13:0] mem_addr_o,     // word address
    input  wire        mem_available_i,
    input  wire        mem_ready_i,
    input  wire [31:0] mem_q_i,
    // telemetry (wrap)
    output reg  [15:0] dbg_hits_o,
    output reg  [15:0] dbg_misses_o,
    output reg  [7:0]  dbg_late_o      // superseded responses discarded
);
    // ---- tags / valid (FF) ----
    wire [5:0] idx_w = addr_i[7:2] ^ addr_i[13:8];
    wire [7:0] tag_w = addr_i[15:8];
    reg  [7:0] tag_r   [0:63];
    reg  [63:0] valid_r;
    wire hit_w = !HIT_DISABLE && valid_r[idx_w] && (tag_r[idx_w] == tag_w);

    // ---- data (one single-port BSRAM, registered read; see doc_cache_data_sp) ----
    // The port is shared: a hit read has priority, a fill that loses the cycle
    // is retried next cycle (reads come at most once per ~60 clk).
    wire [31:0] rd_word_w;
    reg         rd_pend_r;              // a hit read was issued last cycle
    reg  [1:0]  rd_lane_r;
    reg         fill_pend_r;
    reg  [5:0]  fill_idx_r;
    reg  [31:0] fill_word_r;
    wire        hit_rd_w  = req_i && hit_w;
    wire        resp_w    = mem_ready_i && !q_empty_w;
    wire        fill_now_w = !hit_rd_w && (resp_w || fill_pend_r);
    wire [5:0]  fill_addr_w = resp_w ? q_idx[q_rp[1:0]] : fill_idx_r;
    wire [31:0] fill_data_w = resp_w ? mem_q_i : fill_word_r;
    doc_cache_data_sp u_data (
        .clk_i(clk_i),
        .we_i(fill_now_w),
        .addr_i(fill_now_w ? fill_addr_w : idx_w),
        .din_i(fill_data_w),
        .dout_o(rd_word_w));

    // ---- outstanding memory reads: tiny FIFO of {idx, tag, lane, stale} ----
    // Depth 4 > the port's 2-slot queue + 1.
    reg  [5:0] q_idx  [0:3];
    reg  [7:0] q_tag  [0:3];
    reg  [1:0] q_lane [0:3];
    reg        q_stale[0:3];
    reg        q_flushed[0:3];   // line written after the request: do not validate the returned word
    reg  [2:0] q_wp, q_rp;
    wire       q_empty_w = (q_wp == q_rp);
    wire       q_full_w  = (q_wp[1:0] == q_rp[1:0]) && (q_wp[2] != q_rp[2]);

    // live request = the newest accepted memory read, if not yet answered;
    // a hit is only taken when there is none (the DOC asks one at a time, so a
    // live request means the DOC's previous fetch is still in flight — which
    // this new request supersedes anyway).
    // Next-word prefetch: wavetable walks are sequential, so the word after a
    // miss is the next miss. Issue it one cycle after the miss (fill-only,
    // never delivered); on hardware 6-9% of misses crossed the ~840 ns
    // deadline (Marble Madness, 2026-10-14) — this makes them early hits.
    reg        pf_pend_r;
    reg [13:0] pf_waddr_r;
    wire [5:0] pf_idx_w = pf_waddr_r[5:0] ^ pf_waddr_r[11:6];
    wire [7:0] pf_tag_w = pf_waddr_r[13:6];
    wire       pf_hit_w = valid_r[pf_idx_w] && (tag_r[pf_idx_w] == pf_tag_w);
    wire [5:0] fl_idx_w = flush_waddr_i[5:0] ^ flush_waddr_i[11:6];   // index of the written word
    wire miss_issue_w = req_i && !hit_w && mem_available_i && !q_full_w;
    wire pf_issue_w   = PREFETCH && !req_i && pf_pend_r && !pf_hit_w && mem_available_i && !q_full_w;
    assign mem_rd_o   = miss_issue_w | pf_issue_w;
    // without PREFETCH a read is only ever issued with req_i, so the prefetch
    // address register and this mux are not built
    assign mem_addr_o = (PREFETCH && !req_i) ? pf_waddr_r : addr_i[15:2];

    integer i;
    always_ff @(posedge clk_i) begin
        if (!rst_n_i) begin
            valid_r <= '0; valid_o <= 1'b0; data_o <= '0;
            rd_pend_r <= 1'b0; rd_lane_r <= '0; fill_pend_r <= 1'b0; pf_pend_r <= 1'b0;
            q_wp <= '0; q_rp <= '0;
            dbg_hits_o <= '0; dbg_misses_o <= '0; dbg_late_o <= '0;
        end else begin
            valid_o <= 1'b0;

            // 1. memory response: fill, deliver if not superseded
            if (mem_ready_i && !q_empty_w) begin
                if (!q_stale[q_rp[1:0]] && !req_i) begin
                    valid_o <= 1'b1;
                    data_o  <= mem_q_i[8*q_lane[q_rp[1:0]] +: 8];
                end else begin
                    dbg_late_o <= dbg_late_o + 1'd1;   // superseded (or superseded this cycle)
                end
                // fill: the data port is busy if a hit read happens this cycle —
                // then the word is parked and written next cycle (valid is set
                // now; a hit on that index next cycle reads the parked write, so
                // mark valid only once the data is in the array)
                // a response for a line written since it was requested (q_stale set by
                // the flush path, or superseded) still carries pre-write data if the
                // write raced it: only validate lines whose request was never marked.
                if (hit_rd_w) begin
                    fill_pend_r <= !q_flushed[q_rp[1:0]];
                    fill_idx_r <= q_idx[q_rp[1:0]]; fill_word_r <= mem_q_i;
                end else if (!q_flushed[q_rp[1:0]]) begin
                    valid_r[q_idx[q_rp[1:0]]] <= 1'b1;
                end
                tag_r[q_idx[q_rp[1:0]]] <= q_tag[q_rp[1:0]];
                q_rp <= q_rp + 3'd1;
            end else if (fill_pend_r && !hit_rd_w) begin
                valid_r[fill_idx_r] <= 1'b1;
                fill_pend_r <= 1'b0;
            end

            // 2. hit read completes (registered BSRAM read from last cycle)
            if (rd_pend_r) begin
                rd_pend_r <= 1'b0;
                valid_o   <= 1'b1;
                data_o    <= rd_word_w[8*rd_lane_r +: 8];
            end

            // 3. DOC request
            if (req_i) begin
                // everything still outstanding is now stale
                for (i = 0; i < 4; i = i + 1) q_stale[i] <= 1'b1;   // (slot pushed below is re-cleared)
                if (hit_w) begin
                    rd_pend_r <= 1'b1;                 // data arrives from u_data next cycle
                    rd_lane_r <= addr_i[1:0];
                    dbg_hits_o <= dbg_hits_o + 1'd1;
                end else if (miss_issue_w) begin
                    q_idx[q_wp[1:0]]   <= idx_w;
                    q_tag[q_wp[1:0]]   <= tag_w;
                    q_lane[q_wp[1:0]]  <= addr_i[1:0];
                    q_stale[q_wp[1:0]] <= 1'b0;
                    q_flushed[q_wp[1:0]] <= 1'b0;
                    q_wp <= q_wp + 3'd1;
                    dbg_misses_o <= dbg_misses_o + 1'd1;
                    pf_pend_r  <= PREFETCH;             // prefetch the next word (parameter)
                    pf_waddr_r <= addr_i[15:2] + 14'd1;
                end
                if (!miss_issue_w) pf_pend_r <= 1'b0;   // a new request cancels a pending prefetch
            end else if (pf_pend_r) begin
                if (pf_issue_w) begin
                    q_idx[q_wp[1:0]]   <= pf_idx_w;
                    q_tag[q_wp[1:0]]   <= pf_tag_w;
                    q_lane[q_wp[1:0]]  <= 2'd0;
                    q_stale[q_wp[1:0]] <= 1'b1;         // fill only
                    q_flushed[q_wp[1:0]] <= 1'b0;
                    q_wp <= q_wp + 3'd1;
                    dbg_misses_o <= dbg_misses_o + 1'd1;
                end
                if (pf_issue_w || pf_hit_w) pf_pend_r <= 1'b0;   // issued, or already cached; else retry while the port is busy
                // (miss with port unavailable: dropped by the arbiter, DOC times out)
            end

            // 4. coherency: invalidate the written word's line only (a whole-cache
            // flush per write wiped every oscillator's line on streaming titles).
            // A parked fill or a queued memory read for that same line would
            // resurrect the pre-write word: drop the fill, and mark matching
            // outstanding reads stale (filled but then re-invalidated below is
            // not possible, so they are simply not delivered / not validated).
            if (flush_i && !PER_WORD_INVALIDATE) begin
                valid_r <= '0; fill_pend_r <= 1'b0;
            end else if (flush_i) begin
                valid_r[fl_idx_w] <= 1'b0;
                if (fill_pend_r && fill_idx_r == fl_idx_w) fill_pend_r <= 1'b0;
                for (i = 0; i < 4; i = i + 1)
                    if (q_idx[i] == fl_idx_w) q_flushed[i] <= 1'b1;
            end
        end
    end
endmodule

// 64 x 32 single-port RAM with registered read (one 18 Kb block on GW5A as
// SP x32). Write-else-read on one address: the cache never reads and writes
// in the same cycle (the fill yields). Gowin-safe inference idiom: separate
// write and read statements, no reset on the array.
module doc_cache_data_sp (
    input  wire        clk_i,
    input  wire        we_i,
    input  wire [5:0]  addr_i,
    input  wire [31:0] din_i,
    output reg  [31:0] dout_o
);
    reg [31:0] mem [0:63] /* synthesis syn_ramstyle="block_ram" */;
    always @(posedge clk_i) begin
        if (we_i) mem[addr_i] <= din_i;
        else      dout_o <= mem[addr_i];
    end
endmodule

// doc_fetch_cache with the tags in block RAM, for devices with no distributed
// RAM (GW5A-25): there the 64 x 8 tag array of doc_fetch_cache is 512 flops
// behind two 64:1 multiplexers. Same ports, same cache (64 lines, the same
// index hash and tag), same ordering and coherency rules; read the header of
// doc_fetch_cache for those.
//
// Storage: ONE true dual-port block, 256 x 16. A line is three rows at
// {index, sel}: sel 0 = word[15:0], 1 = word[31:16], 2 = {8'b0, tag}. The
// valid bits stay in flops (a flush has to clear one at any time).
//
// Lookup, cycle 0 (req_i): port A reads the tag row, port B reads the half
// that holds the requested byte. Cycle 1: compare; a hit is delivered exactly
// when doc_fetch_cache delivers one (valid_o in cycle 2); a miss is issued to
// memory in cycle 1, one clock later than doc_fetch_cache, from the latched
// index and tag (the word address is {tag, index ^ tag[5:0]}).
//
// Fill: a returned word is latched and written in two cycles (tag + low half,
// then high half), yielding the ports to a lookup. The line's valid bit is
// cleared when the fill starts and set when the last row is in, so a lookup
// can never match a half-written line. A word that returns while another
// fill is still being written is not cached (the DOC asks every ~60 clocks,
// so that needs two reads returning within three clocks).
//
// Differences from doc_fetch_cache:
//   - PREFETCH is not supported (its "already cached?" test was a second
//     combinational tag read). No board enables it.
//   - a flush in the compare cycle of the same line makes that lookup a miss;
//     doc_fetch_cache would deliver the pre-write byte in its request cycle.
module doc_fetch_cache_ram #(
    parameter bit PER_WORD_INVALIDATE = 1'b1,
    parameter bit HIT_DISABLE = 1'b0
) (
    input  wire        clk_i,
    input  wire        rst_n_i,
    input  wire        req_i,
    input  wire [15:0] addr_i,
    input  wire        flush_i,
    input  wire [13:0] flush_waddr_i,
    output reg         valid_o,
    output reg  [7:0]  data_o,
    output wire        mem_rd_o,
    output wire [13:0] mem_addr_o,
    input  wire        mem_available_i,
    input  wire        mem_ready_i,
    input  wire [31:0] mem_q_i,
    output reg  [15:0] dbg_hits_o,
    output reg  [15:0] dbg_misses_o,
    output reg  [7:0]  dbg_late_o
);
    wire [5:0] idx_w = addr_i[7:2] ^ addr_i[13:8];
    wire [5:0] fl_idx_w = flush_waddr_i[5:0] ^ flush_waddr_i[11:6];
    reg  [63:0] valid_r;

    // ---- lookup in flight (cycle 1 of a request) ----
    reg        lk_r;
    reg  [5:0] lk_idx_r;
    reg  [7:0] lk_tag_r;
    reg  [1:0] lk_lane_r;
    wire [15:0] a_q_w, b_q_w;                 // tag row, data half
    wire       lk_live_w = lk_r && !req_i;    // a new request supersedes it
    wire       lk_flush_w = flush_i && (!PER_WORD_INVALIDATE || fl_idx_w == lk_idx_r);
    wire       hit_w = lk_live_w && !HIT_DISABLE && valid_r[lk_idx_r] &&
                       (a_q_w[7:0] == lk_tag_r) && !lk_flush_w;

    // ---- outstanding memory reads ----
    reg  [5:0] q_idx  [0:3];
    reg  [7:0] q_tag  [0:3];
    reg  [1:0] q_lane [0:3];
    reg        q_stale[0:3];
    reg        q_flushed[0:3];
    reg  [2:0] q_wp, q_rp;
    wire       q_empty_w = (q_wp == q_rp);
    wire       q_full_w  = (q_wp[1:0] == q_rp[1:0]) && (q_wp[2] != q_rp[2]);
    wire       resp_w    = mem_ready_i && !q_empty_w;

    wire miss_issue_w = lk_live_w && !hit_w && mem_available_i && !q_full_w;
    assign mem_rd_o   = miss_issue_w;
    assign mem_addr_o = {lk_tag_r, lk_idx_r ^ lk_tag_r[5:0]};

    // ---- fill ----
    reg  [1:0]  fill_st_r;                    // 0 idle, 1 tag + low half, 2 high half
    reg         fill_ok_r;                    // not written-to since it was requested
    reg  [5:0]  fill_idx_r;
    reg  [7:0]  fill_tag_r;
    reg  [31:0] fill_word_r;
    wire        fill_a_w = !req_i && (fill_st_r == 2'd1);
    wire        fill_b_w = !req_i && (fill_st_r != 2'd0);

    doc_cache_ram_dpb u_ram (
        .clk_i(clk_i),
        .a_we_i(fill_a_w),
        .a_addr_i(fill_a_w ? {fill_idx_r, 2'd2} : {idx_w, 2'd2}),
        .a_din_i({8'h00, fill_tag_r}),
        .a_dout_o(a_q_w),
        .b_we_i(fill_b_w),
        .b_addr_i(fill_b_w ? {fill_idx_r, 1'b0, fill_st_r[1]} : {idx_w, 1'b0, addr_i[1]}),
        .b_din_i(fill_st_r[1] ? fill_word_r[31:16] : fill_word_r[15:0]),
        .b_dout_o(b_q_w));

    integer i;
    always_ff @(posedge clk_i) begin
        if (!rst_n_i) begin
            valid_r <= '0; valid_o <= 1'b0; data_o <= '0;
            lk_r <= 1'b0; fill_st_r <= 2'd0; fill_ok_r <= 1'b0;
            q_wp <= '0; q_rp <= '0;
            dbg_hits_o <= '0; dbg_misses_o <= '0; dbg_late_o <= '0;
        end else begin
            valid_o <= 1'b0;

            // 1. memory response: deliver if not superseded, start a fill
            if (resp_w) begin
                if (!q_stale[q_rp[1:0]] && !req_i) begin
                    valid_o <= 1'b1;
                    data_o  <= mem_q_i[8*q_lane[q_rp[1:0]] +: 8];
                end else begin
                    dbg_late_o <= dbg_late_o + 1'd1;
                end
                if (fill_st_r == 2'd0 && !q_flushed[q_rp[1:0]]) begin
                    fill_st_r   <= 2'd1;
                    fill_ok_r   <= 1'b1;
                    fill_idx_r  <= q_idx[q_rp[1:0]];
                    fill_tag_r  <= q_tag[q_rp[1:0]];
                    fill_word_r <= mem_q_i;
                    valid_r[q_idx[q_rp[1:0]]] <= 1'b0;   // rows change under the old tag
                end
                q_rp <= q_rp + 3'd1;
            end

            // 2. fill rows (the ports belong to a lookup in its request cycle)
            if (fill_a_w) fill_st_r <= 2'd2;
            else if (fill_b_w) begin
                fill_st_r <= 2'd0;
                if (fill_ok_r) valid_r[fill_idx_r] <= 1'b1;
            end

            // 3. lookup: request cycle, then compare cycle
            lk_r <= req_i;
            if (req_i) begin
                lk_idx_r <= idx_w; lk_tag_r <= addr_i[15:8]; lk_lane_r <= addr_i[1:0];
                for (i = 0; i < 4; i = i + 1) q_stale[i] <= 1'b1;   // everything outstanding is superseded
            end
            if (hit_w) begin
                valid_o <= 1'b1;
                data_o  <= lk_lane_r[0] ? b_q_w[15:8] : b_q_w[7:0];
                dbg_hits_o <= dbg_hits_o + 1'd1;
            end else if (miss_issue_w) begin
                q_idx[q_wp[1:0]]     <= lk_idx_r;
                q_tag[q_wp[1:0]]     <= lk_tag_r;
                q_lane[q_wp[1:0]]    <= lk_lane_r;
                q_stale[q_wp[1:0]]   <= 1'b0;
                q_flushed[q_wp[1:0]] <= 1'b0;
                q_wp <= q_wp + 3'd1;
                dbg_misses_o <= dbg_misses_o + 1'd1;
            end

            // 4. coherency (last, so it wins over a fill finishing or starting
            // this cycle): a written word's line is invalid, a fill of it must
            // not validate, and reads of it still outstanding must not either.
            if (flush_i && !PER_WORD_INVALIDATE) begin
                valid_r <= '0; fill_ok_r <= 1'b0;
                for (i = 0; i < 4; i = i + 1) q_flushed[i] <= 1'b1;
            end else if (flush_i) begin
                valid_r[fl_idx_w] <= 1'b0;
                if (fill_idx_r == fl_idx_w) fill_ok_r <= 1'b0;
                if (resp_w && q_idx[q_rp[1:0]] == fl_idx_w) fill_ok_r <= 1'b0;   // fill starting this cycle
                for (i = 0; i < 4; i = i + 1)
                    if (q_idx[i] == fl_idx_w) q_flushed[i] <= 1'b1;
            end
        end
    end
endmodule

// 256 x 16 true dual-port block RAM, registered read, output holds on a write
// (Gowin DPB, bypass read / normal write; the word address is AD[13:4] and
// AD[1:0] are the byte enables of a write, UG300).
module doc_cache_ram_dpb (
    input  wire        clk_i,
    input  wire        a_we_i,
    input  wire [7:0]  a_addr_i,
    input  wire [15:0] a_din_i,
    output wire [15:0] a_dout_o,
    input  wire        b_we_i,
    input  wire [7:0]  b_addr_i,
    input  wire [15:0] b_din_i,
    output wire [15:0] b_dout_o
);
    DPB #(
        .READ_MODE0  (1'b0),   .READ_MODE1  (1'b0),
        .WRITE_MODE0 (2'b00),  .WRITE_MODE1 (2'b00),
        .BIT_WIDTH_0 (16),     .BIT_WIDTH_1 (16),
        .BLK_SEL_0   (3'b000), .BLK_SEL_1   (3'b000),
        .RESET_MODE  ("SYNC")
    ) u_dpb (
        .DOA(a_dout_o), .DOB(b_dout_o),
        .DIA(a_din_i),  .DIB(b_din_i),
        .BLKSELA(3'b000), .BLKSELB(3'b000),
        .ADA({2'b00, a_addr_i, 2'b00, a_we_i, a_we_i}),
        .ADB({2'b00, b_addr_i, 2'b00, b_we_i, b_we_i}),
        .WREA(a_we_i), .WREB(b_we_i),
        .CLKA(clk_i), .CLKB(clk_i),
        .CEA(1'b1), .CEB(1'b1),
        .OCEA(1'b1), .OCEB(1'b1),
        .RESETA(1'b0), .RESETB(1'b0)
    );
endmodule
