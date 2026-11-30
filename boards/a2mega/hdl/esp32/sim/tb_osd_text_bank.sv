//
// The ESP32's menu/console text through the Apple II text renderer by the
// video-bank mechanism (a2mega PSRAM-spine cores).
//
// Real RTL: osd_text_bank_writer, ddr3_debug_reader, apple_memory (a2mega),
// hyperram_ports_if / hyperram_ports with the a2mega 7-port map, and
// apple_video_gen with a video_control_if carrying the connector's reset
// defaults. Around them: a model of the connector's text RAM (XFER SPACE 1),
// an Apple II bus driver, framebuffer / DOC load generators, the scan timing
// of scan_timer + framebuffer_writer, and hr_ctrl_model as the memory.
//
// Cases (every one ends in a full compare of the memory with a software
// model of the Apple's writes and of the ESP32's page):
//   1  the Apple writes its text screen; first copier pass after reset
//   2  the ESP32 writes a full 960-byte page at link rate
//   3  takeover off: the renderer fetches bank 0 and shows the Apple's text
//   4  takeover on: the renderer fetches bank 1 and shows the ESP32's text
//   5  single-character and partial-row writes (putchar / flush_line)
//   6  SHR on: bank-1 fetches stay real reads, bank-0 fetches are dummies
//   7  slot write storm, copier idle (control)
//   8  slot write storm while the ESP32 repaints the page without pause
//   9  the same at 1.1 times the Apple's bus rate, without and with the ESP32
//  10  debug reader on the shared port during a copy
//
// Run: boards/a2mega/hdl/esp32/sim/run_osd_text_bank_sim.sh
//
`timescale 1ns / 1ps

module tb_osd_text_bank;
    localparam NP = 7;
    localparam [20:0] FB_WORD_BASE      = 21'h000000;
    localparam [20:0] SHADOW_WORD_BASE  = 21'h050000;
    localparam [20:0] ENSONIQ_WORD_BASE = 21'h080000;
    localparam [20:0] BANK1_BASE        = SHADOW_WORD_BASE + 21'h008000;
    localparam [20:0] UNIFIED_BASE      = SHADOW_WORD_BASE + 21'h010000;

    localparam LINE_CLKS = 3432;    // 63.5 us at 54 MHz
    localparam BUS_CLKS  = 54;      // 1 MHz bus cycle
    localparam ESP_CLKS  = 14;      // one byte per SCLK at 4 MHz (13.5 clk)
    localparam FAST_CLKS = 48;      // margin case: slot writes at 1.125 MHz

    logic clk = 1'b0;
    always #9.259 clk = ~clk;
    logic rst_n = 1'b0;             // device reset
    logic sys_rst_n = 1'b0;         // device reset & Apple /RESET

    integer errors = 0, checks = 0;
    task automatic fail(input string msg);
        errors = errors + 1;
        if (errors <= 30) $display("[%0t] ERROR %s", $time, msg);
    endtask
    task automatic check(input bit ok, input string msg);
        checks = checks + 1;
        if (!ok) fail(msg);
    endtask

    // ---------------------------------------------------------------------
    // Apple II bus
    // ---------------------------------------------------------------------
    a2bus_if a2bus ();
    a2mem_if a2mem ();
    logic [15:0] bus_addr = 16'h0;
    logic [7:0]  bus_data = 8'h0;
    logic        bus_rw_n = 1'b1, bus_m2b0 = 1'b0, bus_strobe = 1'b0, bus_phi1_pe = 1'b0;
    assign a2bus.clk_logic      = clk;
    assign a2bus.system_reset_n = sys_rst_n;
    assign a2bus.device_reset_n = rst_n;
    assign a2bus.addr           = bus_addr;
    assign a2bus.data           = bus_data;
    assign a2bus.rw_n           = bus_rw_n;
    assign a2bus.m2sel_n        = 1'b0;
    assign a2bus.m2b0           = bus_m2b0;
    assign a2bus.data_in_strobe = bus_strobe;
    assign a2bus.phi1_posedge   = bus_phi1_pe;
    assign a2bus.sw_gs          = 1'b1;

    // ---------------------------------------------------------------------
    // Video control: the connector's reset defaults (esp32_ospi_connector
    // video_mode_r = TEXT | AN3, colours 15 / 2 / 2, flags 0) + reg 0x10
    // ---------------------------------------------------------------------
    video_control_if vctl ();
    logic osd_en = 1'b0;
    assign vctl.enable                 = osd_en;
    assign vctl.TEXT_MODE              = 1'b1;
    assign vctl.MIXED_MODE             = 1'b0;
    assign vctl.PAGE2                  = 1'b0;
    assign vctl.HIRES_MODE             = 1'b0;
    assign vctl.AN3                    = 1'b1;
    assign vctl.STORE80                = 1'b0;
    assign vctl.COL80                  = 1'b0;
    assign vctl.ALTCHAR                = 1'b0;
    assign vctl.TEXT_COLOR             = 4'd15;
    assign vctl.BACKGROUND_COLOR       = 4'd2;
    assign vctl.BORDER_COLOR           = 4'd2;
    assign vctl.MONOCHROME_MODE        = 1'b0;
    assign vctl.MONOCHROME_DHIRES_MODE = 1'b0;
    assign vctl.SHRG_MODE              = 1'b0;

    // ---------------------------------------------------------------------
    // Memory spine: a2mega port map (top.sv HR_PORT_BASES_7)
    // ---------------------------------------------------------------------
    mem_port_if #(.PORT_ADDR_WIDTH(21), .DATA_WIDTH(32), .DQM_WIDTH(4), .PORT_OUTPUT_WIDTH(32))
        ports [0:NP-1] ();

    wire        hr_ready, hr_init_done, hr_req, hr_we, hr_rvalid, hr_done, hr_wbuf_we;
    wire [20:0] hr_addr;
    wire [4:0]  hr_len;
    wire [31:0] hr_wdata, hr_wbuf_data, hr_rdata;
    wire [3:0]  hr_wbe, hr_wbuf_idx, hr_wbuf_be;
    wire [NP-1:0] hr_pending;

    hr_ctrl_model u_hr (
        .clk (clk), .rst_n (rst_n),
        .ready (hr_ready), .init_done (hr_init_done),
        .req (hr_req), .we (hr_we), .addr (hr_addr), .len (hr_len),
        .wdata (hr_wdata), .wbe (hr_wbe),
        .wbuf_we (hr_wbuf_we), .wbuf_idx (hr_wbuf_idx), .wbuf_data (hr_wbuf_data), .wbuf_be (hr_wbuf_be),
        .rvalid (hr_rvalid), .rdata (hr_rdata), .done (hr_done)
    );

    hyperram_ports_if #(
        .NUM_PORTS        (NP),
        .PORT_BASE_ADDR   ({21'd0, FB_WORD_BASE, FB_WORD_BASE, ENSONIQ_WORD_BASE,
                            SHADOW_WORD_BASE, SHADOW_WORD_BASE, ENSONIQ_WORD_BASE}),
        .PORT_BURST_WORDS ({5'd4, 5'd8, 5'd4, 5'd4, 5'd4, 5'd4, 5'd4}),
        .WIDE_WR_PORT     (4)
    ) u_ports (
        .clk (clk), .rst_n (rst_n),
        .ports (ports),
        .wide_wr_data_hi (96'h33333333_22222222_11111111),
        .hr_ready (hr_ready), .hr_init_done (hr_init_done),
        .hr_req (hr_req), .hr_we (hr_we), .hr_addr (hr_addr), .hr_len (hr_len),
        .hr_wdata (hr_wdata), .hr_wbe (hr_wbe),
        .hr_wbuf_we (hr_wbuf_we), .hr_wbuf_idx (hr_wbuf_idx), .hr_wbuf_data (hr_wbuf_data), .hr_wbuf_be (hr_wbuf_be),
        .hr_rvalid (hr_rvalid), .hr_rdata (hr_rdata), .hr_done (hr_done),
        .dbg_req_pending (hr_pending), .dbg_state ()
    );

    // ---------------------------------------------------------------------
    // Shadow memory + renderer
    // ---------------------------------------------------------------------
    wire [15:0] vaddr;
    wire        vbank, vrd, vready;
    wire [31:0] vdata;
    wire [7:0]  shadow_drop;

    apple_memory #(.VGC_MEMORY(1)) u_mem (
        .a2bus_if (a2bus), .a2mem_if (a2mem),
        .main_mem_if (ports[2]), .video_mem_if (ports[1]),
        .video_address_i (vaddr), .video_bank_i (vbank), .video_rd_i (vrd),
        .video_data_o (vdata), .video_ready_o (vready),
        .vgc_active_i (a2mem.SHRG_MODE),          // as vgc_gen drives it
        .vgc_address_i (13'd0), .vgc_rd_i (1'b0), .vgc_data_o (), .vgc_ready_o (),
        .dbg_shadow_drop_o (shadow_drop), .dbg_rd_state_o ()
    );

    pixel_stream_if ps ();
    apple_video_gen #(.VRAM_READ_LATENCY(20), .PIXEL_START_TICK(10)) u_gen (
        .clk_i (clk), .reset_n_i (sys_rst_n),
        .a2mem_if (a2mem), .video_control_if (vctl), .sw_gs_i (1'b1),
        .pixel_stream (ps),
        .video_address_o (vaddr), .video_bank_o (vbank), .video_rd_o (vrd),
        .video_data_i (vdata), .video_ready_i (vready)
    );

    // Scan timing: hsync every line, vsync with the hsync of line 0, a pixel
    // tick every 4 clk restarted at hsync (framebuffer_writer GAP_CYCLES 4)
    integer     line_clk = 0;
    logic [8:0] scanline = 9'd250;
    logic [1:0] gap = 2'd0;
    logic       hsync = 1'b0, vsync = 1'b0;
    always @(posedge clk) begin
        hsync <= 1'b0;
        vsync <= 1'b0;
        gap   <= hsync ? 2'd0 : gap + 2'd1;
        if (line_clk == LINE_CLKS - 1) begin
            line_clk <= 0;
            hsync    <= 1'b1;
            if (scanline == 9'd261) begin scanline <= 9'd0; vsync <= 1'b1; end
            else scanline <= scanline + 9'd1;
        end else
            line_clk <= line_clk + 1;
    end
    assign ps.pixel_clk_en = (gap == 2'd0);
    assign ps.hsync        = hsync;
    assign ps.vsync        = vsync;
    assign ps.scanline     = scanline;

    // ---------------------------------------------------------------------
    // The connector's text RAM (XFER SPACE 1) and its write strobe
    // ---------------------------------------------------------------------
    reg  [7:0]  osd_vram [0:2047];
    reg  [7:0]  osd_q;
    wire [10:0] osd_a;
    logic       osd_we = 1'b0;
    logic [10:0] osd_wa = 11'd0;
    logic [7:0]  osd_wd = 8'd0;
    initial for (int i = 0; i < 2048; i++) osd_vram[i] = 8'h00;
    always @(posedge clk) begin
        if (osd_we) osd_vram[osd_wa] <= osd_wd;
        osd_q <= osd_vram[osd_a];
    end

    // ---------------------------------------------------------------------
    // Port 6: debug reader + OSD text bank writer, wired as in top.sv
    // ---------------------------------------------------------------------
    logic [20:0] dbg_addr = 21'd0;
    logic        dbg_go = 1'b0;
    wire         dbg_busy, dbg_rd;
    wire  [31:0] dbg_data;
    wire  [20:0] dbg_port_addr;
    wire         osd_bank_wr, osd_busy;
    wire  [20:0] osd_bank_addr;
    wire  [31:0] osd_bank_data;

    ddr3_debug_reader u_dbg (
        .clk (clk), .rst_n (rst_n),
        .mem_rd_o (dbg_rd), .mem_addr_o (dbg_port_addr),
        .mem_available_i (ports[6].available), .mem_ready_i (ports[6].ready), .mem_q_i (ports[6].q),
        .addr_i (dbg_addr), .req_i (dbg_go), .busy_o (dbg_busy), .data_o (dbg_data)
    );

    osd_text_bank_writer #(
        .TEXT_BANK_WORD_BASE (BANK1_BASE)
    ) u_osd (
        .clk (clk), .rst_n (rst_n),
        .dirty_i (osd_we), .enable_i (osd_en),
        .vram_addr_o (osd_a), .vram_data_i (osd_q),
        .mem_wr_o (osd_bank_wr), .mem_addr_o (osd_bank_addr), .mem_data_o (osd_bank_data),
        .mem_available_i (ports[6].available && !dbg_rd),
        .busy_o (osd_busy)
    );

    assign ports[6].rd      = dbg_rd;
    assign ports[6].wr      = osd_bank_wr;
    assign ports[6].addr    = dbg_rd ? dbg_port_addr : osd_bank_addr;
    assign ports[6].data    = osd_bank_data;
    assign ports[6].byte_en = 4'b1111;
    assign ports[6].burst   = 1'b0;

    // ---------------------------------------------------------------------
    // Load on the other ports: DOC reads [0], FB wide writes [4], FB line
    // fetches [5] (40 bursts of 8 back to back per line). GLU [3] idle: a
    // bus cycle writes the shadow or the sound RAM, not both.
    // ---------------------------------------------------------------------
    logic        load_on = 1'b0;
    logic        doc_rd = 1'b0, fbw_wr = 1'b0, fbr_rd = 1'b0;
    logic [20:0] doc_addr = 21'd0, fbw_addr = 21'd0, fbr_addr = 21'h010000;
    integer      doc_t = 0, fbw_t = 0, fbw_owed = 0, fbr_left = 0;

    assign ports[0].rd = doc_rd;  assign ports[0].wr = 1'b0;   assign ports[0].burst = 1'b1;
    assign ports[0].addr = doc_addr; assign ports[0].data = 32'd0; assign ports[0].byte_en = 4'hF;
    assign ports[3].rd = 1'b0;    assign ports[3].wr = 1'b0;   assign ports[3].burst = 1'b0;
    assign ports[3].addr = 21'd0; assign ports[3].data = 32'd0; assign ports[3].byte_en = 4'hF;
    assign ports[4].rd = 1'b0;    assign ports[4].wr = fbw_wr; assign ports[4].burst = 1'b0;
    assign ports[4].addr = fbw_addr; assign ports[4].data = 32'h00000000; assign ports[4].byte_en = 4'hF;
    assign ports[5].rd = fbr_rd;  assign ports[5].wr = 1'b0;   assign ports[5].burst = 1'b1;
    assign ports[5].addr = fbr_addr; assign ports[5].data = 32'd0; assign ports[5].byte_en = 4'hF;

    always @(posedge clk) begin
        doc_rd <= 1'b0;
        fbw_wr <= 1'b0;
        fbr_rd <= 1'b0;
        if (load_on) begin
            doc_t <= (doc_t == 770) ? 0 : doc_t + 1;
            if (doc_t == 0 && ports[0].available) begin
                doc_rd   <= 1'b1;
                doc_addr <= doc_addr + 21'd4;
            end
            fbw_t <= (fbw_t == 127) ? 0 : fbw_t + 1;
            if (fbw_wr) fbw_addr <= (fbw_addr + 21'd4) & 21'h00FFFF;
            if (fbw_owed > 0 && ports[4].available && !fbw_wr) begin
                fbw_wr   <= 1'b1;
                fbw_owed <= fbw_owed - 1 + ((fbw_t == 0) ? 1 : 0);
            end else if (fbw_t == 0)
                fbw_owed <= fbw_owed + 1;
            if (fbr_rd) fbr_addr <= 21'h010000 + ((fbr_addr + 21'd8) & 21'h00FFFF);
            if (hsync)
                fbr_left <= 40;
            else if (fbr_left > 0 && ports[5].available && !fbr_rd) begin
                fbr_rd   <= 1'b1;
                fbr_left <= fbr_left - 1;
            end
        end
    end

    // ---------------------------------------------------------------------
    // Software models
    // ---------------------------------------------------------------------
    // The Apple's shadow as apple_memory lays it out (text flat, hires main
    // and aux non-linearised), per byte
    bit [31:0] a2_exp  [0:(1<<21)-1];
    bit [3:0]  a2_mask [0:(1<<21)-1];
    // The ESP32's page as the firmware holds it (fpga_screen.c s_shadow)
    bit [7:0]  page [0:959];
    bit [7:0]  rom  [0:4095];
    initial $readmemh("video.hex", rom);

    function automatic [15:0] row_addr(input int row);
        row_addr = 16'h0400 + 16'((row & 7) * 128) + 16'((row >> 3) * 40);
    endfunction

    function automatic [31:0] page_word(input int row, input int col);   // col even
        page_word = {8'hA0, page[row * 40 + col + 1], 8'hA0, page[row * 40 + col]};
    endfunction

    task automatic a2_model(input [15:0] a, input [7:0] d, input bit e1);
        logic [20:0] w;
        logic [13:0] off;
        int lane;
        if (a >= 16'h0400 && a < 16'h0C00) begin
            w    = SHADOW_WORD_BASE + 21'(a[15:1]);
            lane = int'({a[0], e1});
        end else begin
            off  = 14'(a - 16'h2000);
            w    = UNIFIED_BASE + {7'b0, off[13:2], e1 ? 2'd2 : 2'd0};
            lane = int'(off[1:0]);
        end
        a2_exp[w][lane*8 +: 8] = d;
        a2_mask[w][lane]       = 1'b1;
    endtask

    // A screen code that does not flash (the pixel compare is static)
    function automatic [7:0] no_flash(input [7:0] c);
        no_flash = (c[7:6] == 2'b01) ? {1'b1, c[6:0]} : c;
    endfunction

    // Memory compare: every byte the Apple wrote, the whole of text bank 1
    // against the ESP32's page, and nothing else written in the bank-1 half
    task automatic check_mem(input string what);
        int bad_a2 = 0, bad_b1 = 0, bad_stray = 0;
        for (int w = int'(SHADOW_WORD_BASE); w < int'(UNIFIED_BASE) + 21'h4000; w++)
            for (int l = 0; l < 4; l++)
                if (a2_mask[w][l] && u_hr.mem[w][l*8 +: 8] !== a2_exp[w][l*8 +: 8]) begin
                    bad_a2++;
                    if (bad_a2 <= 3)
                        $display("  a2 word %05x lane %0d: mem %02x want %02x", w, l,
                                 u_hr.mem[w][l*8 +: 8], a2_exp[w][l*8 +: 8]);
                end
        for (int r = 0; r < 24; r++)
            for (int c = 0; c < 40; c += 2) begin
                int w = int'(BANK1_BASE) + int'(row_addr(r) >> 1) + c / 2;
                if (u_hr.mem[w] !== page_word(r, c)) begin
                    bad_b1++;
                    if (bad_b1 <= 3)
                        $display("  bank 1 row %0d col %0d (word %05x): mem %08x want %08x",
                                 r, c, w, u_hr.mem[w], page_word(r, c));
                end
            end
        for (int w = int'(BANK1_BASE); w < int'(UNIFIED_BASE); w++)
            if (u_hr.written[w] && !(w >= int'(BANK1_BASE) + 'h200 && w < int'(BANK1_BASE) + 'h400))
                bad_stray++;
        check(bad_a2 == 0,    $sformatf("%s: %0d Apple shadow bytes wrong", what, bad_a2));
        check(bad_b1 == 0,    $sformatf("%s: %0d bank-1 text words wrong", what, bad_b1));
        check(bad_stray == 0, $sformatf("%s: %0d writes in bank 1 outside the text page", what, bad_stray));
        check(shadow_drop == 8'd0, $sformatf("%s: shadow FIFO drops = %0d", what, shadow_drop));
    endtask

    // ---------------------------------------------------------------------
    // Arbiter monitor: who writes where, queue waits, FIFO level
    // ---------------------------------------------------------------------
    integer n_osd_wr = 0, n_a2_wr = 0, n_dbg_rd = 0, n_vid_rd = 0;
    integer fire_t [0:NP-1][0:3];
    integer fire_wp [0:NP-1], fire_rp [0:NP-1];
    integer wait_max [0:NP-1];
    integer fifo_max = 0, cyc = 0;
    initial for (int p = 0; p < NP; p++) begin fire_wp[p] = 0; fire_rp[p] = 0; wait_max[p] = 0; end

    task automatic stats_clear();
        fifo_max = 0;
        for (int p = 0; p < NP; p++) wait_max[p] = 0;
    endtask

    always @(posedge clk) begin
        cyc <= cyc + 1;
        if (int'(u_mem.sw_count_w) > fifo_max) fifo_max = int'(u_mem.sw_count_w);
        for (int p = 0; p < NP; p++)
            if (u_ports.u_core.fire[p]) begin
                fire_t[p][fire_wp[p] & 3] = cyc;
                fire_wp[p] = fire_wp[p] + 1;
            end
        if (hr_req) begin
            automatic int p = int'(u_ports.u_core.active);
            automatic int w = cyc - fire_t[p][fire_rp[p] & 3];
            fire_rp[p] = fire_rp[p] + 1;
            if (w > wait_max[p]) wait_max[p] = w;
            if (p == 6 && hr_we) begin
                n_osd_wr = n_osd_wr + 1;
                if (!(hr_addr >= BANK1_BASE + 21'h200 && hr_addr < BANK1_BASE + 21'h400) ||
                    hr_len != 5'd1 || hr_wbe != 4'hF)
                    fail($sformatf("copier write addr %05x len %0d be %h", hr_addr, hr_len, hr_wbe));
            end
            if (p == 6 && !hr_we) n_dbg_rd = n_dbg_rd + 1;
            if (p == 2) begin
                n_a2_wr = n_a2_wr + 1;
                if (hr_addr >= BANK1_BASE && hr_addr < UNIFIED_BASE)
                    fail($sformatf("slot write landed in bank 1 (%05x)", hr_addr));
            end
            if (p == 1) n_vid_rd = n_vid_rd + 1;
        end
    end

    // ---------------------------------------------------------------------
    // Renderer monitors: fetched words and pixels
    // ---------------------------------------------------------------------
    // chk: 0 = none, 1 = bank 0 (the Apple's text), 2 = bank 1 (the page),
    //      3 = dummies (completion only)
    integer chk = 0;
    integer n_fetch = 0, n_fetch_b0 = 0, n_fetch_b1 = 0, n_lines = 0, n_px_bad = 0, n_word_bad = 0;
    logic [15:0] f_addr;
    logic        f_bank, f_open = 1'b0;
    integer      f_idx = 0, f_cur = 0;    // fetch number within the line

    // The renderer fetches 21 words per line: the 20 character pairs and one
    // more past the end of the row (prefetch for a chunk it never shows).
    always @(posedge clk) begin
        if (hsync) f_idx <= 0;
        if (vrd) begin
            if (f_open) fail("renderer issued a fetch before the previous one completed");
            f_addr <= vaddr; f_bank <= vbank; f_open <= 1'b1;
            f_cur  <= hsync ? 0 : f_idx;
            f_idx  <= hsync ? 1 : f_idx + 1;
        end
        if (vready) begin
            automatic int row = int'(scanline) >> 3;
            automatic int col = 2 * f_cur;
            f_open  <= 1'b0;
            n_fetch <= n_fetch + 1;
            if (f_bank) n_fetch_b1 <= n_fetch_b1 + 1; else n_fetch_b0 <= n_fetch_b0 + 1;
            if ((chk == 1 || chk == 2) && f_cur < 20) begin
                if (f_bank != (chk == 2))
                    fail($sformatf("fetch %04x carries bank %0d", f_addr, f_bank));
                else if (f_addr != row_addr(row) + 16'(col))
                    fail($sformatf("line %0d fetch %0d: address %04x", scanline, f_cur, f_addr));
                else if (chk == 2) begin
                    if (vdata !== page_word(row, col)) begin
                        n_word_bad <= n_word_bad + 1;
                        if (n_word_bad < 3)
                            $display("  bank-1 fetch %04x: %08x want %08x", f_addr, vdata, page_word(row, col));
                    end
                end else begin
                    automatic logic [20:0] w = SHADOW_WORD_BASE + 21'(f_addr[15:1]);
                    if (vdata[7:0] !== a2_exp[w][7:0] || vdata[23:16] !== a2_exp[w][23:16]) begin
                        n_word_bad <= n_word_bad + 1;
                        if (n_word_bad < 3)
                            $display("  bank-0 fetch %04x: %08x want %08x", f_addr, vdata, a2_exp[w]);
                    end
                end
            end
        end
    end

    // Pixels: a text pixel is "on" when it has the text colour (15 = white
    // in both palettes); 560 per line, glyph bit 0 leftmost, each doubled
    bit         px [0:559];
    integer     npx = 0;
    logic [8:0] px_line = 9'd0;
    logic       tick_d = 1'b0;

    function automatic bit glyph_px(input [7:0] c, input int line, input int sub);
        logic [7:0] g = ~rom[{1'b0, c[7], c[6] & c[7], c[5:0], 3'(line)}];
        glyph_px = g[sub];
    endfunction

    task automatic check_line(input int y);
        int bad = 0;
        for (int x = 0; x < 560; x++) begin
            automatic int row = y >> 3, col = x / 14;
            automatic logic [15:0] a = row_addr(row) + 16'(col);
            automatic logic [7:0] c = (chk == 2) ? page[row * 40 + col]
                                                 : a2_exp[SHADOW_WORD_BASE + 21'(a[15:1])][{a[0], 4'b0000} +: 8];
            if (px[x] != glyph_px(c, y & 7, (x % 14) >> 1)) bad++;
        end
        n_lines  = n_lines + 1;
        n_px_bad = n_px_bad + bad;
        if (bad != 0 && n_px_bad == bad)
            $display("  first bad pixel line: %0d (%0d pixels)", y, bad);
    endtask

    always @(posedge clk) begin
        tick_d <= ps.pixel_clk_en;
        if (hsync) begin
            if ((chk == 1 || chk == 2) && px_line < 9'd192) begin
                if (npx != 560) fail($sformatf("line %0d: %0d active pixels", px_line, npx));
                else check_line(int'(px_line));
            end
            npx     <= 0;
            px_line <= scanline;
        end else if (tick_d && ps.active) begin
            if (npx < 560) px[npx] = (ps.r == 8'hF0 && ps.g == 8'hF0 && ps.b == 8'hF0);
            npx <= npx + 1;
        end
    end

    // ---------------------------------------------------------------------
    // Stimulus
    // ---------------------------------------------------------------------
    task automatic bus_write(input [15:0] a, input [7:0] d, input bit e1, input int period);
        bus_addr <= a; bus_data <= d; bus_rw_n <= 1'b0; bus_m2b0 <= e1;
        repeat (period / 2) @(posedge clk);
        bus_strobe <= 1'b1;
        @(posedge clk);
        bus_strobe <= 1'b0;
        a2_model(a, d, e1);
        repeat (period - period / 2 - 1) @(posedge clk);
        bus_rw_n <= 1'b1;
    endtask

    // $C029 (NEWVIDEO) through the data strobe, as apple_memory decodes it
    task automatic newvideo(input [7:0] d);
        bus_addr <= 16'hC029; bus_data <= d; bus_rw_n <= 1'b0; bus_m2b0 <= 1'b0;
        repeat (BUS_CLKS / 2) @(posedge clk);
        bus_strobe <= 1'b1;
        @(posedge clk);
        bus_strobe <= 1'b0;
        repeat (BUS_CLKS / 2) @(posedge clk);
        bus_rw_n <= 1'b1;
    endtask

    // One XFER write into SPACE 1: n bytes from start, one per SCLK
    task automatic esp_xfer(input int start, input int n);
        for (int i = 0; i < n; i++) begin
            repeat (ESP_CLKS - 1) @(posedge clk);
            osd_wa <= 11'(start + i); osd_wd <= page[start + i]; osd_we <= 1'b1;
            @(posedge clk);
            osd_we <= 1'b0;
        end
    endtask

    integer seed = 20261130;
    task automatic page_random();
        for (int i = 0; i < 960; i++) page[i] = no_flash(8'($urandom(seed)));
    endtask

    task automatic wait_copier();
        int guard = 0;
        @(posedge clk);
        while ((osd_busy || hr_pending[6]) && guard < 2_000_000) begin @(posedge clk); guard++; end
        if (guard >= 2_000_000) begin fail("copier never finished"); $finish; end
        repeat (40) @(posedge clk);
    endtask

    task automatic wait_shadow_idle();
        int guard = 0;
        while ((!u_mem.sw_empty_w || hr_pending[2]) && guard < 100_000) begin @(posedge clk); guard++; end
        repeat (40) @(posedge clk);
    endtask

    // Run one whole frame with the renderer checks in the given mode
    task automatic frame_check(input int mode, input string what);
        int f0, l0, r0;
        @(posedge clk); while (!vsync) @(posedge clk);      // mode registers latch
        @(posedge clk); while (!vsync) @(posedge clk);      // first whole frame in the mode
        n_word_bad = 0; n_px_bad = 0; n_lines = 0;
        f0 = n_fetch; r0 = n_vid_rd;
        chk = mode;
        @(posedge clk); while (!vsync) @(posedge clk);
        @(posedge clk);
        chk = 0;
        check(n_fetch - f0 == 192 * 21, $sformatf("%s: %0d fetches in the frame (want 4032)", what, n_fetch - f0));
        if (mode == 3)
            check(n_vid_rd == r0, $sformatf("%s: %0d shadow reads issued for dummy fetches", what, n_vid_rd - r0));
        else begin
            check(n_vid_rd - r0 == 192 * 21, $sformatf("%s: %0d shadow reads (want 4032)", what, n_vid_rd - r0));
            check(n_word_bad == 0, $sformatf("%s: %0d fetched words wrong", what, n_word_bad));
            check(n_lines == 192, $sformatf("%s: %0d lines compared", what, n_lines));
            check(n_px_bad == 0, $sformatf("%s: %0d pixels wrong in %0d lines", what, n_px_bad, n_lines));
        end
        $display("  %-40s fetches %0d, lines %0d, bad words %0d, bad pixels %0d",
                 what, n_fetch - f0, n_lines, n_word_bad, n_px_bad);
    endtask

    // A slot write storm: n writes, one per period clk, across the text
    // pages (main and E1 lanes) and the hires pages (main and aux)
    task automatic storm(input int n, input int period);
        for (int i = 0; i < n; i++) begin
            automatic int sel = $urandom(seed) % 4;
            automatic logic [15:0] a = (sel < 2) ? 16'h0400 + 16'($urandom(seed) % 2048)
                                                 : 16'h2000 + 16'($urandom(seed) % 16384);
            bus_write(a, no_flash(8'($urandom(seed))), sel[0], period);
        end
    endtask

    task automatic report_stats(input string what);
        $display("  %-40s FIFO max %0d/16, drops %0d, wait max: shadow wr %0d, shadow rd %0d, copier %0d clk",
                 what, fifo_max, shadow_drop, wait_max[2], wait_max[1], wait_max[6]);
    endtask

    integer t0, n0, fifo_ctl;
    initial begin
        for (int i = 0; i < 960; i++) page[i] = 8'h00;      // the text RAM's power-up content
        repeat (10) @(posedge clk);
        rst_n = 1'b1; sys_rst_n = 1'b1;
        wait (hr_init_done);
        repeat (20) @(posedge clk);

        // ---- 1: the Apple's text screen; first pass after reset
        $display("case 1: Apple text screen, first copier pass");
        for (int a = 16'h0400; a < 16'h0800; a++)
            bus_write(16'(a), no_flash(8'(a * 7 + 3)), 1'b0, BUS_CLKS);
        wait_shadow_idle();
        wait_copier();
        check(n_osd_wr == 480, $sformatf("first pass wrote %0d words (want 480)", n_osd_wr));
        check_mem("case 1");

        // ---- 2: a full page from the ESP32 at link rate
        $display("case 2: 960-byte page write (one byte per %0d clk)", ESP_CLKS);
        page_random();
        t0 = cyc; n0 = n_osd_wr;
        esp_xfer(0, 960);
        $display("  XFER done after %0d clk, copier words so far %0d", cyc - t0, n_osd_wr - n0);
        wait_copier();
        $display("  page in bank 1 after %0d clk (%0d words written, %0d passes)", cyc - t0, n_osd_wr - n0, (n_osd_wr - n0) / 480);
        check((n_osd_wr - n0) % 480 == 0, "copier stopped in the middle of a pass");
        check_mem("case 2");

        // ---- 3 / 4: what the renderer fetches and shows
        $display("case 3: takeover off");
        frame_check(1, "bank 0, Apple text");
        $display("case 4: takeover on");
        osd_en = 1'b1;
        frame_check(2, "bank 1, ESP32 text");
        check_mem("case 4");

        // ---- 5: putchar and flush_line sized writes, checked on screen
        $display("case 5: single characters and partial rows");
        for (int k = 0; k < 40; k++) begin
            automatic int i = $urandom(seed) % 960;
            page[i] = no_flash(8'($urandom(seed)));
            esp_xfer(i, 1);
            if (k % 8 == 0) wait_copier();
        end
        for (int k = 0; k < 6; k++) begin
            automatic int r = $urandom(seed) % 24, c = $urandom(seed) % 30, n = 1 + $urandom(seed) % 10;
            for (int i = 0; i < n; i++) page[r * 40 + c + i] = no_flash(8'($urandom(seed)));
            esp_xfer(r * 40 + c, n);
        end
        wait_copier();
        check_mem("case 5");
        // a write behind the copier's position: the pass in flight has
        // already copied row 0 when it changes
        page[900] = no_flash(8'($urandom(seed)));
        esp_xfer(900, 1);
        while (u_osd.row_r < 5'd12) @(posedge clk);
        check(osd_busy, "no pass in flight");
        page[3] = ~page[3] | 8'h80;
        esp_xfer(3, 1);
        wait_copier();
        check_mem("case 5, write behind the pass");
        frame_check(2, "bank 1 after small writes");

        // ---- 6: SHR
        $display("case 6: SHR on");
        newvideo(8'h80);
        check(a2mem.SHRG_MODE == 1'b1, "SHRG did not set");
        frame_check(2, "bank 1 over an SHR screen");
        osd_en = 1'b0;
        frame_check(3, "bank 0 during SHR (dummies)");
        newvideo(8'h00);
        frame_check(1, "bank 0, Apple text again");
        osd_en = 1'b1;

        // ---- 7: write storm, copier idle
        $display("case 7: slot write storm at 1 MHz, copier idle");
        wait_copier();                  // the pass the takeover started
        load_on = 1'b1;
        repeat (4 * LINE_CLKS) @(posedge clk);
        stats_clear();
        storm(30000, BUS_CLKS);
        wait_shadow_idle();
        report_stats("storm, copier idle");
        fifo_ctl = fifo_max;
        check_mem("case 7");

        // ---- 8: the same while the ESP32 repaints without pause
        $display("case 8: slot write storm at 1 MHz, ESP32 repainting continuously");
        stats_clear();
        n0 = n_osd_wr;
        fork
            storm(30000, BUS_CLKS);
            begin
                for (int k = 0; k < 100; k++) begin page_random(); esp_xfer(0, 960); end
            end
        join
        wait_shadow_idle();
        wait_copier();
        report_stats("storm + 100 page repaints");
        $display("  copier wrote %0d words (%0d passes) during the storm", n_osd_wr - n0, (n_osd_wr - n0) / 480);
        check(n_osd_wr - n0 >= 480, "the copier never ran during the storm");
        check(fifo_max <= fifo_ctl + 1, $sformatf("FIFO level %0d with the copier against %0d without", fifo_max, fifo_ctl));
        check_mem("case 8");
        frame_check(2, "bank 1 after the storm");

        // ---- 9: margin. A write every 48 clk (1.125 MHz, no Apple II bus
        // does that) under the same load, without and with the ESP32
        $display("case 9: slot write storm at 1.125 MHz, copier idle / ESP32 repainting");
        stats_clear();
        storm(30000, FAST_CLKS);
        wait_shadow_idle();
        report_stats("1.125 MHz storm, copier idle");
        fifo_ctl = fifo_max;
        check_mem("case 9 control");
        stats_clear();
        fork
            storm(30000, FAST_CLKS);
            begin
                for (int k = 0; k < 70; k++) begin page_random(); esp_xfer(0, 960); end
            end
        join
        wait_shadow_idle();
        wait_copier();
        report_stats("1.125 MHz storm + 70 page repaints");
        check(fifo_max <= fifo_ctl + 1, $sformatf("FIFO level %0d with the copier against %0d without", fifo_max, fifo_ctl));
        check_mem("case 9");

        // ---- 10: the debug reader on the shared port, during a copy
        $display("case 10: debug reads during a copy");
        page_random();
        fork
            esp_xfer(0, 960);
            begin
                for (int k = 0; k < 200; k++) begin
                    automatic logic [20:0] a = (k[0]) ? SHADOW_WORD_BASE + 21'h200 + 21'($urandom(seed) % 512)
                                                      : UNIFIED_BASE + 21'($urandom(seed) % 4096);
                    automatic int guard = 0;
                    dbg_addr <= a; dbg_go <= 1'b1;
                    @(posedge clk);
                    dbg_go <= 1'b0;
                    @(posedge clk);
                    while (dbg_busy && guard < 100_000) begin @(posedge clk); guard++; end
                    check(!dbg_busy, "debug read never completed");
                    // these regions are static here: the Apple is quiet
                    check(dbg_data === u_hr.mem[a], $sformatf("debug read %05x: %08x want %08x", a, dbg_data, u_hr.mem[a]));
                    repeat (20 + $urandom(seed) % 60) @(posedge clk);
                end
            end
        join
        wait_copier();
        check(n_dbg_rd == 200, $sformatf("%0d debug reads reached the memory (want 200)", n_dbg_rd));
        check_mem("case 10");
        load_on = 1'b0;
        frame_check(2, "bank 1 at the end");

        $display("totals: copier words %0d, slot writes %0d, shadow reads %0d, renderer fetches %0d (bank 0 %0d, bank 1 %0d)",
                 n_osd_wr, n_a2_wr, n_vid_rd, n_fetch, n_fetch_b0, n_fetch_b1);
        if (errors == 0) $display("OSD_TEXT_BANK PASS (%0d checks)", checks);
        else             $display("OSD_TEXT_BANK FAIL (%0d errors in %0d checks)", errors, checks);
        $finish;
    end

    initial begin
        #20_000_000_000;
        $display("OSD_TEXT_BANK FAIL (timeout)");
        $finish;
    end
endmodule
