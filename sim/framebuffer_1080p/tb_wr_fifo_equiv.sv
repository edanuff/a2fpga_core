// framebuffer_1080p write FIFO, WR_FIFO_BEATS against the 64 x 149 FIFO.
//
// Three framebuffers get the same pixel stream and raster, each with its own
// hyperram_ports_if and controller model (hr_ctrl_model, no random stretch):
//   side 0  framebuffer_1080p_old   the file from a git revision
//   side 1  framebuffer_1080p       working tree, WR_FIFO_BEATS 0
//   side 2  framebuffer_1080p       working tree, WR_FIFO_BEATS 1
// Checked:
//   0 vs 1  every clock: r/g/b, and wr / addr / 128-bit data on the write port
//   0 vs 2  the writes fired on the write port, in order (address and data)
//           and a hash of every displayed pixel, per output frame
//   all     each fired write is one of the groups the packer offered, in
//           order, and offered = fired + dropped (so an overflow loses whole
//           groups and nothing else). With OVERFLOW=1 the port is slowed
//           until groups are dropped; the drop sets of 0 and 2 may then
//           differ by timing, and only this check and the counts apply.
// Pixels are random; a line is BURST=0: one pixel every 4 clk, BURST=1: one
// pixel every clk. Frames alternate SHR 640 x 200 and Apple 560 x 192.
`timescale 1ns / 1ps

module wf_side #(
    parameter int KIND = 0,
    parameter int MERGE = 4,
    parameter int WR_BASE = 10,
    parameter int H_TOT = 2080,
    parameter int V_TOT = 1111,
    parameter int TRK_X = 1984
) (
    input  logic        clk, clk_pixel, rst_n,
    input  logic        fb_vsync, fb_we,
    input  logic [17:0] fb_data,
    input  logic [10:0] fb_width,
    input  logic [9:0]  fb_height,
    input  logic [11:0] cx,
    input  logic [10:0] cy,
    output wire  [7:0]  r_o, g_o, b_o,
    output wire         init_done_o,
    output wire         wr_o,
    output wire         fire_o,
    output wire [20:0]  addr_o,
    output wire [127:0] data_o,
    output wire         offer_o,
    output wire         drop_o,
    output wire [6:0]   level_o
);
    localparam NP = 7;
    mem_port_if #(.PORT_ADDR_WIDTH(21), .DATA_WIDTH(32), .DQM_WIDTH(4), .PORT_OUTPUT_WIDTH(32))
        ports [0:NP-1] ();

    wire        hr_ready, hr_init_done, hr_req, hr_we, hr_rvalid, hr_done, hr_wbuf_we;
    wire [20:0] hr_addr;
    wire [4:0]  hr_len;
    wire [31:0] hr_wdata, hr_wbuf_data, hr_rdata;
    wire [3:0]  hr_wbe, hr_wbuf_idx, hr_wbuf_be;
    wire [95:0] fb_wide_hi;

    hr_ctrl_model #(.STRETCH_PCT(0), .WR_BASE(WR_BASE)) u_hr (
        .clk (clk), .rst_n (rst_n),
        .ready (hr_ready), .init_done (hr_init_done),
        .req (hr_req), .we (hr_we), .addr (hr_addr), .len (hr_len),
        .wdata (hr_wdata), .wbe (hr_wbe),
        .wbuf_we (hr_wbuf_we), .wbuf_idx (hr_wbuf_idx), .wbuf_data (hr_wbuf_data), .wbuf_be (hr_wbuf_be),
        .rvalid (hr_rvalid), .rdata (hr_rdata), .done (hr_done)
    );

    hyperram_ports_if #(
        .NUM_PORTS        (NP),
        .PORT_BASE_ADDR   ({21'h080000, 21'd0, 21'd0, 21'h080000, 21'h050000, 21'h050000, 21'h080000}),
        .PORT_BURST_WORDS ({5'd4, 5'd8, 5'd4, 5'd4, 5'd4, 5'd4, 5'd4}),
        .WIDE_WR_PORT     (4),
        .WIDE_MERGE       (MERGE)
    ) u_ports (
        .clk (clk), .rst_n (rst_n),
        .ports (ports),
        .wide_wr_data_hi (fb_wide_hi),
        .boost ('0),
        .hr_ready (hr_ready), .hr_init_done (hr_init_done),
        .hr_req (hr_req), .hr_we (hr_we), .hr_addr (hr_addr), .hr_len (hr_len),
        .hr_wdata (hr_wdata), .hr_wbe (hr_wbe),
        .hr_wbuf_we (hr_wbuf_we), .hr_wbuf_idx (hr_wbuf_idx), .hr_wbuf_data (hr_wbuf_data), .hr_wbuf_be (hr_wbuf_be),
        .hr_rvalid (hr_rvalid), .hr_rdata (hr_rdata), .hr_done (hr_done),
        .dbg_req_pending (), .dbg_state ()
    );

    for (genvar gi = 0; gi < NP; gi++) begin : g_idle
        if (gi != 4 && gi != 5) begin : g
            assign ports[gi].rd = 1'b0; assign ports[gi].wr = 1'b0; assign ports[gi].burst = 1'b0;
            assign ports[gi].addr = 21'd0; assign ports[gi].data = 32'd0; assign ports[gi].byte_en = 4'hF;
        end
    end

`define WF_FB_PORTS \
        .clk (clk), .clk_pixel (clk_pixel), .rst_n (rst_n), \
        .fb_vsync (fb_vsync), .fb_we (fb_we), .fb_data (fb_data), \
        .fb_width (fb_width), .fb_height (fb_height), \
        .fb_write_port (ports[4]), .fb_read_port (ports[5]), \
        .fb_wr_wide_data_hi_o (fb_wide_hi), \
        .hdmi_cx (cx), .hdmi_cy (cy), \
        .r_o (r_o), .g_o (g_o), .b_o (b_o), \
        .border_color (18'h3F000), .v_scale_o (), .v_border_o (), .sleep_i (1'b0), \
        .dbg_fifo_level_o (), .dbg_fifo_highwater_o (), .dbg_fifo_overflow_o (), \
        .dbg_fetch_start_o (), .dbg_fetch_done_o (), .dbg_read_blocked_o (), \
        .dbg_yield_busy_o (), .dbg_late_line_o (), .dbg_flags_o (), \
        .dbg_line_not_ready_o (), .dbg_line_lag_max_o (), \
        .dbg_ready_phase_err_o (), .fetch_active_o (), \
        .dbg_vsync_raw_o (), .dbg_frame_start_accept_o (), .dbg_frame_start_reject_o (), \
        .dbg_fifo_pop_o (), .dbg_fifo_push_o (), .dbg_rd_fifo_max_o (), .dbg_rd_fifo_drop_o (), \
        .dbg_line_not_ready_total_o (), .dbg_beat_extra_o (), .dbg_beat_timeout_o ()

    if (KIND == 0) begin : g
        framebuffer_1080p_old #(.COLOR_BITS(18), .FB_READ_BURST_WORDS(8), .LINE_BANKS(4), .LINE_BUF_WIDE(1),
                                .TEST_PATTERN(0), .HDMI_H_TOTAL(H_TOT), .HDMI_V_TOTAL(V_TOT),
                                .TRK_ADVANCE_X(TRK_X)) u_fb (`WF_FB_PORTS);
    end else begin : g
        framebuffer_1080p #(.COLOR_BITS(18), .FB_READ_BURST_WORDS(8), .LINE_BANKS(4), .LINE_BUF_WIDE(1),
                            .WR_FIFO_BEATS(KIND == 2),
                            .TEST_PATTERN(0), .HDMI_H_TOTAL(H_TOT), .HDMI_V_TOTAL(V_TOT),
                            .TRK_ADVANCE_X(TRK_X)) u_fb (`WF_FB_PORTS);
    end

    assign init_done_o = hr_init_done;
    assign wr_o   = ports[4].wr;
    assign fire_o = ports[4].wr && ports[4].available;
    assign addr_o = ports[4].addr;
    assign data_o = {fb_wide_hi, ports[4].data};
    // a completed group reaching the FIFO, taken or not
    assign offer_o = g.u_fb.fb_we_r && !g.u_fb.frame_pending_r && !g.u_fb.frame_start_w &&
                     g.u_fb.wr_x_r[0] && (g.u_fb.wr_accum_slot_r == 2'd3);
    assign drop_o  = offer_o && g.u_fb.fifo_full_w;
    assign level_o = g.u_fb.fifo_count_w;
endmodule

module tb_wr_fifo_equiv #(
    parameter int MERGE = 4,
    parameter int BURST = 0,
    parameter int OVERFLOW = 0,
    parameter int FRAMES = 6
);
    localparam LINE_CLKS = 3429;    // 63.5 us at 54 MHz
    localparam H_TOT = 2080, V_TOT = 1111;

    logic clk = 1'b0;
    always #9.259 clk = ~clk;
    logic clk_pixel = 1'b0;
    always #3.704 clk_pixel = ~clk_pixel;
    logic rst_n = 1'b0;

    logic        fb_we = 1'b0, fb_vsync = 1'b0;
    logic [17:0] fb_data = 18'd0;
    logic [10:0] fb_width = 11'd640;
    logic [9:0]  fb_height = 10'd200;

    logic [11:0] cx = 12'd0;
    logic [10:0] cy = 11'd0;
    always @(posedge clk_pixel) begin
        if (cx == 12'(H_TOT - 1)) begin
            cx <= 12'd0;
            cy <= (cy == 11'(V_TOT - 1)) ? 11'd0 : cy + 11'd1;
        end else
            cx <= cx + 12'd1;
    end

    wire [7:0]   r [3], g [3], b [3];
    wire         init_done [3], wr [3], fire [3], offer [3], drop [3];
    wire [20:0]  addr [3];
    wire [127:0] data [3];
    wire [6:0]   level [3];
    for (genvar k = 0; k < 3; k++) begin : g_side
        wf_side #(.KIND(k), .MERGE(MERGE), .WR_BASE(OVERFLOW ? 200 : 10)) u (
            .clk (clk), .clk_pixel (clk_pixel), .rst_n (rst_n),
            .fb_vsync (fb_vsync), .fb_we (fb_we), .fb_data (fb_data),
            .fb_width (fb_width), .fb_height (fb_height), .cx (cx), .cy (cy),
            .r_o (r[k]), .g_o (g[k]), .b_o (b[k]), .init_done_o (init_done[k]),
            .wr_o (wr[k]), .fire_o (fire[k]), .addr_o (addr[k]), .data_o (data[k]),
            .offer_o (offer[k]), .drop_o (drop[k]), .level_o (level[k])
        );
    end

    // ----------------------------------------------------------------- writer
    task automatic write_frame(input int w, input int h);
        @(posedge clk); fb_vsync <= 1'b1;
        @(posedge clk); fb_vsync <= 1'b0;
        repeat (LINE_CLKS * 20) @(posedge clk);
        for (int y = 0; y < h; y++) begin
            for (int x = 0; x < w; x++) begin
                fb_data <= 18'($urandom); fb_we <= 1'b1;
                @(posedge clk);
                if (!BURST) begin
                    fb_we <= 1'b0;
                    repeat (3) @(posedge clk);
                end
            end
            fb_we <= 1'b0;
            repeat (LINE_CLKS - (BURST ? 1 : 4) * w) @(posedge clk);
        end
        repeat (LINE_CLKS * (262 - 20 - h) - 2) @(posedge clk);
    endtask

    // ---------------------------------------------------------------- checks
    int mism01 = 0, mism_seq = 0, mism_hash = 0, mism_sub = 0;
    int n_offer [3], n_fire [3], n_drop [3], max_level [3], skipped [3], busy_clks [3];
    logic [148:0] offered [3][$];      // groups offered and not yet matched
    logic [148:0] fired0 [$], fired2 [$];

    // the offered group's contents, from the old framebuffer's accumulator
    wire [148:0] offer_data = g_side[0].u.g.u_fb.fifo_wdata_w;

    always @(posedge clk) if (rst_n) begin
        // 0 vs 1, every clock
        if (wr[0] !== wr[1] || (wr[0] && (addr[0] !== addr[1] || data[0] !== data[1]))) begin
            mism01++;
            if (mism01 <= 5) $display("MISMATCH 0/1 write port at %0t", $time);
        end
        for (int k = 0; k < 3; k++) begin
            if (offer[k] !== offer[0]) begin
                mism01++;
                if (mism01 <= 5) $display("MISMATCH offer side %0d at %0t", k, $time);
            end
            if (offer[k]) begin
                n_offer[k]++;
                offered[k].push_back(offer_data);
            end
            if (drop[k]) n_drop[k]++;
            if (int'(level[k]) > max_level[k]) max_level[k] = int'(level[k]);
            if (level[k] >= 7'd48) busy_clks[k]++;       // fifo_busy: reads yield
            if (fire[k]) begin
                automatic logic [148:0] e = {addr[k], data[k]};
                automatic bit found = 1'b0;
                n_fire[k]++;
                // in order among the offered groups; the ones passed over were dropped
                while (offered[k].size() != 0) begin
                    automatic logic [148:0] o = offered[k].pop_front();
                    if (o === e) begin found = 1'b1; break; end
                    skipped[k]++;
                end
                if (!found) begin
                    mism_sub++;
                    if (mism_sub <= 5) $display("MISMATCH side %0d fired a write that was not offered, at %0t", k, $time);
                end
                if (k == 0) fired0.push_back(e);
                if (k == 2) fired2.push_back(e);
            end
        end
        while (fired0.size() != 0 && fired2.size() != 0) begin
            automatic logic [148:0] a = fired0.pop_front();
            automatic logic [148:0] c = fired2.pop_front();
            if (a !== c && !OVERFLOW) begin
                mism_seq++;
                if (mism_seq <= 5) $display("MISMATCH 0/2 write order or contents at %0t", $time);
            end
        end
    end

    // displayed pixels: 0 vs 1 every pixel clock, 0 vs 2 a hash per output frame
    logic [63:0] hash [3];
    logic [10:0] cy_q = 11'd0;
    int rframe = 0, mism_pix01 = 0;
    always @(posedge clk_pixel) begin
        cy_q <= cy;
        if (rst_n && (r[0] !== r[1] || g[0] !== g[1] || b[0] !== b[1])) begin
            mism_pix01++;
            if (mism_pix01 <= 5) $display("MISMATCH 0/1 pixel at %0t", $time);
        end
        if (cx < 12'd1920 && cy < 11'd1080)
            for (int k = 0; k < 3; k++)
                hash[k] <= (hash[k] * 64'd1099511628211) ^ {40'd0, r[k], g[k], b[k]};
        if (cx == 12'd0 && cy == 11'd0 && cy_q != 11'd0) begin
            if (rframe > 1 && hash[0] !== hash[2] && !OVERFLOW) begin
                mism_hash++;
                $display("MISMATCH 0/2 output frame %0d hash %h / %h", rframe, hash[0], hash[2]);
            end
            for (int k = 0; k < 3; k++) hash[k] <= 64'hcbf29ce484222325;
            rframe++;
        end
    end

    initial begin
        automatic bit ok = 1'b1;
        for (int k = 0; k < 3; k++) begin
            n_offer[k] = 0; n_fire[k] = 0; n_drop[k] = 0; max_level[k] = 0; skipped[k] = 0; busy_clks[k] = 0;
            hash[k] = 64'hcbf29ce484222325;
        end
        repeat (20) @(posedge clk);
        rst_n = 1'b1;
        wait (init_done[0] && init_done[1] && init_done[2]);
        repeat (LINE_CLKS * 60) @(posedge clk);
        for (int f = 0; f < FRAMES; f++) begin
            if (f % 3 == 2) begin fb_width = 11'd560; fb_height = 10'd192; write_frame(560, 192); end
            else            begin fb_width = 11'd640; fb_height = 10'd200; write_frame(640, 200); end
        end
        repeat (LINE_CLKS * 40) @(posedge clk);
        for (int k = 0; k < 3; k++) begin
            $display("FINAL side %0d  offered %0d  fired %0d  dropped %0d  passed over %0d  left %0d  max level %0d  busy clks %0d",
                     k, n_offer[k], n_fire[k], n_drop[k], skipped[k], offered[k].size(), max_level[k], busy_clks[k]);
            // groups dropped after the last fired write are still in the queue
            if (n_offer[k] != n_fire[k] + n_drop[k] || skipped[k] + offered[k].size() != n_drop[k]) ok = 1'b0;
            if (!OVERFLOW && offered[k].size() != 0) ok = 1'b0;
        end
        $display("FINAL merge=%0d burst=%0d overflow=%0d out_frames=%0d  mism01=%0d pix01=%0d seq02=%0d hash02=%0d not_offered=%0d",
                 MERGE, BURST, OVERFLOW, rframe, mism01, mism_pix01, mism_seq, mism_hash, mism_sub);
        if (mism01 != 0 || mism_pix01 != 0 || mism_seq != 0 || mism_hash != 0 || mism_sub != 0) ok = 1'b0;
        if (n_offer[0] < 40000) ok = 1'b0;
        if (OVERFLOW ? (n_drop[0] == 0 || n_drop[2] == 0) : (n_drop[0] != 0 || n_drop[2] != 0)) ok = 1'b0;
        if (!OVERFLOW && fired0.size() + fired2.size() != 0) ok = 1'b0;
        if (ok) $display("WR FIFO EQUIV RESULT: PASS");
        else    $display("WR FIFO EQUIV RESULT: FAIL");
        $finish;
    end
endmodule
