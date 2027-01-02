// hyperram_ports: merged wide writes (WIDE_MERGE) and the write-buffer load
// that gives way to higher ports, against a reference memory.
//
// Port 1 is the wide-write port (a framebuffer's pixel writes: 128-bit words,
// mostly at consecutive addresses, with jumps and pauses, random data).
// Port 0, above it, issues single-word writes and 4-word read bursts at
// random moments so that write-buffer loads are interrupted and resumed.
// Port 2, below, reads 8-word bursts. hr_ctrl_model is the memory.
// The clients drive and sample on the falling edge.
//
// Checks: every word the wide port and port 0 were given is in the memory, no
// other word of the wide region was written, port 0's reads return what it
// wrote, no wide transaction crosses a 16-word block, and the run saw 4, 8,
// 12 and 16-word writes and resumed loads. With -GMERGE=1 the same traffic
// must give 4-word writes only.
`timescale 1ns / 1ps
module tb_wide_merge;
    parameter int MERGE = 4;
    parameter int N_WIDE = 20000;
    localparam NP = 3, AW = 21;
    localparam [AW-1:0] B0 = 21'h100000, B1 = 21'h000000, B2 = 21'h000000;

    logic clk = 0; always #5 clk = ~clk;
    logic rst_n = 0;

    // one set of request signals per client process
    logic          rd0 = 0, wr0 = 0, bu0 = 0, wr1 = 0, rd2 = 0, bu2 = 0;
    logic [AW-1:0] ad0 = '0, ad1 = '0, ad2 = '0;
    logic [31:0]   da0 = '0, da1 = '0;
    wire [NP-1:0]    c_rd    = {rd2, 1'b0, rd0};
    wire [NP-1:0]    c_wr    = {1'b0, wr1, wr0};
    wire [NP-1:0]    c_burst = {bu2, 1'b0, bu0};
    wire [NP*AW-1:0] c_addr  = {ad2, ad1, ad0};
    wire [NP*32-1:0] c_data  = {32'd0, da1, da0};
    wire [NP*4-1:0]  c_be    = '1;
    logic [95:0]      wide_hi = '0;
    wire  [NP-1:0]    c_available, c_ready;
    wire  [31:0]      c_q;

    wire hr_ready, hr_init_done, hr_req, hr_we, hr_wbuf_we, hr_rvalid, hr_done;
    wire [AW-1:0] hr_addr; wire [4:0] hr_len;
    wire [31:0] hr_wdata, hr_wbuf_data, hr_rdata; wire [3:0] hr_wbe, hr_wbuf_idx, hr_wbuf_be;

    hr_ctrl_model #(.STRETCH_PCT(5)) u_hr (
        .clk (clk), .rst_n (rst_n), .ready (hr_ready), .init_done (hr_init_done),
        .req (hr_req), .we (hr_we), .addr (hr_addr), .len (hr_len), .wdata (hr_wdata), .wbe (hr_wbe),
        .wbuf_we (hr_wbuf_we), .wbuf_idx (hr_wbuf_idx), .wbuf_data (hr_wbuf_data), .wbuf_be (hr_wbuf_be),
        .rvalid (hr_rvalid), .rdata (hr_rdata), .done (hr_done));

    hyperram_ports #(
        .NUM_PORTS (NP), .PORT_BASE_ADDR ({B2, B1, B0}),
        .PORT_BURST_WORDS ({5'd8, 5'd4, 5'd4}), .WIDE_WR_PORT (1), .WIDE_MERGE (MERGE)
    ) u_dut (
        .clk (clk), .rst_n (rst_n),
        .c_rd (c_rd), .c_wr (c_wr), .c_burst (c_burst), .c_addr (c_addr), .c_data (c_data), .c_be (c_be),
        .wide_wr_data_hi (wide_hi), .c_boost ('0),
        .c_available (c_available), .c_ready (c_ready), .c_q (c_q),
        .hr_ready (hr_ready), .hr_init_done (hr_init_done),
        .hr_req (hr_req), .hr_we (hr_we), .hr_addr (hr_addr), .hr_len (hr_len),
        .hr_wdata (hr_wdata), .hr_wbe (hr_wbe),
        .hr_wbuf_we (hr_wbuf_we), .hr_wbuf_idx (hr_wbuf_idx), .hr_wbuf_data (hr_wbuf_data), .hr_wbuf_be (hr_wbuf_be),
        .hr_rvalid (hr_rvalid), .hr_rdata (hr_rdata), .hr_done (hr_done),
        .dbg_req_pending (), .dbg_state ());

    int errors = 0;
    logic [31:0] ref_mem [int];      // absolute word address -> expected

    // the real controller takes write-buffer loads only while it is ready
    always @(posedge clk) if (rst_n && hr_wbuf_we && !hr_ready) begin
        errors++; $display("[%0t] ERROR write-buffer load while the controller is busy", $time);
    end

    // transaction census
    int len_hist [17]; int resumes = 0; logic resume_q = 0;
    always @(posedge clk) begin
        if (hr_req && hr_we && hr_addr < B0) begin
            len_hist[hr_len]++;
            if ((int'(hr_addr) % 16) + int'(hr_len) > 16) begin
                errors++; $display("[%0t] ERROR wide write %0d words at %h crosses a 16-word block", $time, hr_len, hr_addr);
            end
        end
        resume_q <= u_dut.w_resume_r;
        if (u_dut.w_resume_r && !resume_q) resumes++;
    end

    // ---------------------------------------------------------- wide port
    int wide_sent = 0;
    initial begin : wide
        logic [AW-1:0] a; logic [127:0] d; int mode;
        a = 21'd0;
        wait (rst_n && hr_init_done);
        @(negedge clk);
        while (wide_sent < N_WIDE) begin
            // traffic shape changes every so often: back to back, sparse, mixed
            if (wide_sent % 500 == 0) mode = $urandom_range(2);
            if (mode == 1) repeat ($urandom_range(60, 15)) @(negedge clk);
            else if (mode == 2 && $urandom_range(3) == 0) repeat ($urandom_range(40)) @(negedge clk);
            d = {$urandom, $urandom, $urandom, $urandom};
            while (!c_available[1]) @(negedge clk);
            ad1 = a; da1 = d[31:0]; wide_hi = d[127:32]; wr1 = 1'b1;
            @(negedge clk);
            wr1 = 1'b0;
            for (int k = 0; k < 4; k++) ref_mem[int'(B1 + a) + k] = d[32*k +: 32];
            wide_sent++;
            // next address: usually the next word group; now and then a jump
            // (a new line), always forward so no address is written twice
            case ($urandom_range(19))
                0:       a = a + 21'd4 * AW'($urandom_range(40, 2));
                1:       a = (a + 21'd35) & ~21'd3;          // odd line stride, off the 16-word grid
                default: a = a + 21'd4;
            endcase
        end
    end

    // ------------------------------------------------------- port 0 (above)
    int p0_reads = 0, p0_writes = 0;
    logic [AW-1:0] p0_ra; int p0_beat = -1;
    always @(negedge clk) if (c_ready[0]) begin
        automatic int abs_a = int'(B0 + (p0_ra & ~21'd3)) + p0_beat;
        if (ref_mem.exists(abs_a) && c_q !== ref_mem[abs_a]) begin
            errors++; $display("[%0t] ERROR port 0 read %h: %h want %h", $time, abs_a, c_q, ref_mem[abs_a]);
        end
        p0_beat = p0_beat + 1;
    end
    initial begin : p0
        logic [AW-1:0] a; logic [31:0] d;
        wait (rst_n && hr_init_done);
        @(negedge clk);
        forever begin
            repeat ($urandom_range(70, 3)) @(negedge clk);
            a = AW'($urandom_range(1023));
            if ($urandom_range(1)) begin
                d = $urandom;
                while (!c_available[0]) @(negedge clk);
                ad0 = a; da0 = d; wr0 = 1'b1;
                @(negedge clk);
                wr0 = 1'b0;
                // wait for it to land before it is read back or overwritten
                ref_mem[int'(B0 + a)] = d; p0_writes++;
                repeat (80) @(negedge clk);
            end else begin
                while (!c_available[0]) @(negedge clk);
                p0_ra = a; p0_beat = 0;
                ad0 = a; bu0 = 1'b1; rd0 = 1'b1;
                @(negedge clk);
                rd0 = 1'b0; bu0 = 1'b0;
                wait (p0_beat == 4);
                @(negedge clk);
                p0_reads++;
            end
        end
    end

    // ------------------------------------------------------- port 2 (below)
    initial begin : p2
        wait (rst_n && hr_init_done);
        @(negedge clk);
        forever begin
            repeat ($urandom_range(50, 1)) @(negedge clk);
            while (!c_available[2]) @(negedge clk);
            ad2 = AW'($urandom_range(4095)) << 3; bu2 = 1'b1; rd2 = 1'b1;
            @(negedge clk);
            rd2 = 1'b0; bu2 = 1'b0;
            repeat (8) @(negedge clk iff c_ready[2]);
        end
    end

    initial begin
        int bad = 0, stray = 0, wide_words = 0;
        repeat (10) @(posedge clk); rst_n = 1;
        wait (wide_sent == N_WIDE);
        repeat (2000) @(posedge clk);
        foreach (ref_mem[a]) begin
            if (a < int'(B0)) wide_words++;
            if (u_hr.mem[a] !== ref_mem[a]) begin
                if (bad < 10) $display("ERROR mem %h: %h want %h", a, u_hr.mem[a], ref_mem[a]);
                bad++;
            end
        end
        for (int a = 0; a < int'(B0); a++)
            if (u_hr.written[a] && !ref_mem.exists(a)) stray++;
        if (bad)   begin errors++; $display("ERROR %0d words wrong in memory", bad); end
        if (stray) begin errors++; $display("ERROR %0d words written that no request asked for", stray); end
        $display("wide requests %0d (%0d words), port 0 writes %0d reads %0d", wide_sent, wide_words, p0_writes, p0_reads);
        $display("wide transactions by length: 4 words %0d, 8 %0d, 12 %0d, 16 %0d; loads resumed %0d",
                 len_hist[4], len_hist[8], len_hist[12], len_hist[16], resumes);
        if (4*len_hist[4] + 8*len_hist[8] + 12*len_hist[12] + 16*len_hist[16] != wide_words) begin
            errors++; $display("ERROR the transactions do not add up to the words requested");
        end
        if (MERGE == 4 && (!len_hist[4] || !len_hist[8] || !len_hist[12] || !len_hist[16] || !resumes)) begin
            errors++; $display("ERROR the run did not exercise every length and a resumed load");
        end
        if (MERGE == 1 && (len_hist[8] || len_hist[12] || len_hist[16] || resumes)) begin
            errors++; $display("ERROR MERGE 1 merged or resumed");
        end
        if (errors) $display("WIDE_MERGE FAIL (%0d errors)", errors);
        else        $display("WIDE_MERGE PASS");
        $finish;
    end
    initial begin #2000000000; $display("TIMEOUT"); $finish; end
endmodule
