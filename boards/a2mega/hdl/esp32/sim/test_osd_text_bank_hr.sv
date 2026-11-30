//
// osd_text_bank_writer at the pins: the copier and the debug reader on port
// 6 of hyperram_ports (a2mega port map) over hyperram_ctrl as the a2mega
// builds it (PROTOCOL 2, HS_RETIME 1) + hyperram_phy_gw5a against the
// APS6408L model, through the harness of the boards/a2p25/tests suites
// (board delay, pin timing, contention).
//
// The companion bench tb_osd_text_bank.sv (Verilator) has the real
// apple_memory and renderer over a behavioural memory; this one has the
// real controller and device with stand-ins for the clients:
//   port 1  single-word reads, addressed as apple_memory's text read does
//           ({bank, addr[15:1]} from the shadow base)
//   port 2  one-lane masked writes of the Apple's text page (bank 0)
//   port 4  wide framebuffer writes      port 5  burst-8 framebuffer reads
//
// Sequence: boot and detect; first pass (bank 1 = the text RAM); a page
// write at link rate with the Apple writing its own text page and the
// framebuffer ports busy; debug reads during a copy. After each step bank 1
// is read back through port 1 and compared in the model's memory, bank 0
// lanes are compared, and nothing else in the bank-1 half may have changed.
// Last line: "OSD_TEXT_BANK_HR PASS ..." / "... FAIL ...".
//
// Run: boards/a2mega/hdl/esp32/sim/run_osd_text_bank_sim.sh hr
//
`timescale 1ns / 1ps

module test_osd_text_bank_hr;
    localparam ADDR_WIDTH = 21;
    localparam NP = 7;
    localparam [20:0] FB_WORD_BASE      = 21'h000000;
    localparam [20:0] SHADOW_WORD_BASE  = 21'h050000;
    localparam [20:0] ENSONIQ_WORD_BASE = 21'h080000;
    localparam [20:0] BANK1_BASE        = SHADOW_WORD_BASE + 21'h008000;
    localparam ESP_CLKS = 14;

    wire        clk, clk_mem, clk_mem_90;
    wire        hr_ck, hr_cs_n;
    wire [7:0]  hr_dq;
    wire        hr_rwds;
    wire [7:0]  h_dq_in;
    wire        h_rwds_in;
    wire [7:0]  f_dq_drv;
    wire        f_rwds_drv;
    integer     timing_errors, contention_errors;

    GSR GSR (.GSRI(gsr_n));
    logic gsr_n = 1'b0;
    initial #20 gsr_n = 1'b1;

    test_hyperram_harness u_h (
        .clk (clk), .clk_mem (clk_mem), .clk_mem_90 (clk_mem_90),
        .hr_ck (hr_ck), .hr_cs_n (hr_cs_n),
        .f_dq_drv (f_dq_drv), .f_rwds_drv (f_rwds_drv),
        .hr_dq_in (h_dq_in), .hr_rwds_in (h_rwds_in),
        .inj_xor (8'h00),
        .timing_errors (timing_errors), .contention_errors (contention_errors)
    );
    assign hr_dq   = h_dq_in;
    assign hr_rwds = h_rwds_in;
    pulldown (hr_rwds);
    genvar gi;
    generate
        for (gi = 0; gi < 8; gi = gi + 1) begin : g_drv
            assign f_dq_drv[gi] = u_ctrl.u_phy.dq_tri[gi] ? 1'bz : u_ctrl.u_phy.dq_out[gi];
        end
    endgenerate
    assign f_rwds_drv = u_ctrl.u_phy.rwds_tri ? 1'bz : u_ctrl.u_phy.rwds_out;

    logic rst_n = 1'b0;

    wire        hr_ready, hr_init_done, hr_req, hr_we, hr_rvalid, hr_done, hr_wbuf_we;
    wire        cal_ok, proto_xccela, det_fail;
    wire [ADDR_WIDTH-1:0] hr_addr;
    wire [4:0]  hr_len;
    wire [31:0] hr_wdata, hr_wbuf_data, hr_rdata, stat_rd_timeouts;
    wire [3:0]  hr_wbe, hr_wbuf_idx, hr_wbuf_be;

    hyperram_ctrl #(
        .CLK_HZ (54_000_000), .ADDR_WIDTH (ADDR_WIDTH), .LATENCY (6),
        .PROTOCOL (2), .DLY_DEFAULT (8'd128), .HS_RETIME (1)
    ) u_ctrl (
        .clk (clk), .clk_mem (clk_mem), .clk_mem_90 (clk_mem_90), .clk_cap (clk_mem),
        .rst_n (rst_n),
        .ready (hr_ready), .init_done (hr_init_done),
        .req (hr_req), .we (hr_we), .addr (hr_addr), .len (hr_len),
        .wdata (hr_wdata), .wbe (hr_wbe),
        .wbuf_we (hr_wbuf_we), .wbuf_idx (hr_wbuf_idx), .wbuf_data (hr_wbuf_data), .wbuf_be (hr_wbuf_be),
        .rvalid (hr_rvalid), .rdata (hr_rdata), .done (hr_done),
        .rd_err (), .xfer_lat2x (),
        .recal (1'b0), .cfg_cr0 (16'd0), .cfg_cr0_write (1'b0), .cr0_active (),
        .dly_force (1'b0), .dly_force_code (8'd0), .dly_code (), .cal_tap (), .cal_map (),
        .cal_ok (cal_ok), .rd_arrival (),
        .stat_xfers (), .stat_lat2x (), .stat_rd_timeouts (stat_rd_timeouts), .stat_lat_mismatch (),
        .proto_xccela (proto_xccela), .dev_id (), .det_fail (det_fail),
        .hr_ck (hr_ck), .hr_cs_n (hr_cs_n), .hr_rwds (hr_rwds), .hr_dq (hr_dq)
    );

    // flat client vectors (field p = port p)
    logic [NP-1:0]            c_rd = '0, c_wr = '0, c_burst = '0;
    logic [NP*ADDR_WIDTH-1:0] c_addr = '0;
    logic [NP*32-1:0]         c_data = '0;
    logic [NP*4-1:0]          c_be = {NP{4'hF}};
    wire  [NP-1:0]            c_available, c_ready, pending;
    wire  [31:0]              c_q;

    // port 6: debug reader + copier, wired as in boards/a2mega/hdl/top.sv
    logic [20:0] dbg_addr = 21'd0;
    logic        dbg_go = 1'b0;
    wire         dbg_busy, dbg_rd, osd_wr, osd_busy;
    wire  [31:0] dbg_data, osd_data;
    wire  [20:0] dbg_port_addr, osd_addr;

    wire [NP-1:0]            x_rd   = {dbg_rd, c_rd[5:0]};
    wire [NP-1:0]            x_wr   = {osd_wr, c_wr[5:0]};
    wire [NP*ADDR_WIDTH-1:0] x_addr = {dbg_rd ? dbg_port_addr : osd_addr, c_addr[6*ADDR_WIDTH-1:0]};
    wire [NP*32-1:0]         x_data = {osd_data, c_data[6*32-1:0]};

    hyperram_ports #(
        .NUM_PORTS (NP),
        .PORT_BASE_ADDR ({21'd0, FB_WORD_BASE, FB_WORD_BASE, ENSONIQ_WORD_BASE,
                          SHADOW_WORD_BASE, SHADOW_WORD_BASE, ENSONIQ_WORD_BASE}),
        .PORT_BURST_WORDS ({5'd4, 5'd8, 5'd4, 5'd4, 5'd4, 5'd4, 5'd4}),
        .WIDE_WR_PORT (4)
    ) u_ports (
        .clk (clk), .rst_n (rst_n),
        .c_rd (x_rd), .c_wr (x_wr), .c_burst (c_burst), .c_addr (x_addr),
        .c_data (x_data), .c_be (c_be), .wide_wr_data_hi (96'h33333333_22222222_11111111),
        .c_available (c_available), .c_ready (c_ready), .c_q (c_q),
        .hr_ready (hr_ready), .hr_init_done (hr_init_done),
        .hr_req (hr_req), .hr_we (hr_we), .hr_addr (hr_addr), .hr_len (hr_len),
        .hr_wdata (hr_wdata), .hr_wbe (hr_wbe),
        .hr_wbuf_we (hr_wbuf_we), .hr_wbuf_idx (hr_wbuf_idx), .hr_wbuf_data (hr_wbuf_data), .hr_wbuf_be (hr_wbuf_be),
        .hr_rvalid (hr_rvalid), .hr_rdata (hr_rdata), .hr_done (hr_done),
        .dbg_req_pending (pending), .dbg_state ()
    );

    ddr3_debug_reader u_dbg (
        .clk (clk), .rst_n (rst_n),
        .mem_rd_o (dbg_rd), .mem_addr_o (dbg_port_addr),
        .mem_available_i (c_available[6]), .mem_ready_i (c_ready[6]), .mem_q_i (c_q),
        .addr_i (dbg_addr), .req_i (dbg_go), .busy_o (dbg_busy), .data_o (dbg_data)
    );

    // the connector's text RAM
    reg  [7:0]   osd_vram [0:2047];
    reg  [7:0]   osd_q;
    wire [10:0]  osd_a;
    logic        osd_we = 1'b0;
    logic [10:0] osd_wa = 11'd0;
    logic [7:0]  osd_wd = 8'd0;
    integer ii;
    initial for (ii = 0; ii < 2048; ii = ii + 1) osd_vram[ii] = 8'h00;
    always @(posedge clk) begin
        if (osd_we) osd_vram[osd_wa] <= osd_wd;
        osd_q <= osd_vram[osd_a];
    end

    osd_text_bank_writer #(.TEXT_BANK_WORD_BASE (BANK1_BASE)) u_osd (
        .clk (clk), .rst_n (rst_n),
        .dirty_i (osd_we), .enable_i (1'b0),
        .vram_addr_o (osd_a), .vram_data_i (osd_q),
        .mem_wr_o (osd_wr), .mem_addr_o (osd_addr), .mem_data_o (osd_data),
        .mem_available_i (c_available[6] && !dbg_rd),
        .busy_o (osd_busy)
    );

    // ---------------------------------------------------------------------
    integer errors = 0, checks = 0;
    task automatic fail(input string msg);
        errors = errors + 1;
        if (errors <= 20) $display("[%0t] ERROR %s", $time, msg);
    endtask
    task automatic check(input bit ok, input string msg);
        checks = checks + 1;
        if (!ok) fail(msg);
    endtask

    bit [7:0] page  [0:959];
    bit [7:0] a2txt [0:1023];          // the Apple's main text page, by address - $0400
    bit       a2set [0:1023];
    integer seed = 20261130;

    function automatic [15:0] row_addr(input integer row);
        row_addr = 16'h0400 + (row % 8) * 128 + (row / 8) * 40;
    endfunction
    function automatic [31:0] page_word(input integer row, input integer col);
        page_word = {8'hA0, page[row * 40 + col + 1], 8'hA0, page[row * 40 + col]};
    endfunction
    function automatic [31:0] mem_word(input [20:0] w);
        mem_word = {u_h.u_xram.Mem[w * 4 + 3], u_h.u_xram.Mem[w * 4 + 2],
                    u_h.u_xram.Mem[w * 4 + 1], u_h.u_xram.Mem[w * 4 + 0]};
    endfunction

    task automatic fire(input integer p, input bit wr, input bit burst,
                        input [20:0] a, input [31:0] d, input [3:0] be);
        integer guard;
        begin
            guard = 0;
            while (!c_available[p] && guard < 20000) begin @(posedge clk); guard = guard + 1; end
            if (guard >= 20000) begin fail("port never available"); $finish; end
            @(negedge clk);
            c_wr[p] = wr; c_rd[p] = !wr; c_burst[p] = burst;
            c_addr[p*ADDR_WIDTH +: ADDR_WIDTH] = a; c_data[p*32 +: 32] = d; c_be[p*4 +: 4] = be;
            @(negedge clk);
            c_wr[p] = 0; c_rd[p] = 0;
        end
    endtask

    // port 1 read, as the renderer's text fetch
    logic [31:0] rd_q;
    logic        rd_seen = 1'b0;
    always @(posedge clk) if (c_ready[1]) begin rd_q <= c_q; rd_seen <= 1'b1; end
    task automatic text_read(input bit bank, input [15:0] a, output [31:0] q);
        integer guard;
        begin
            rd_seen = 1'b0;
            fire(1, 0, 0, {5'b0, bank, a[15:1]}, 32'd0, 4'hF);
            guard = 0;
            while (!rd_seen && guard < 20000) begin @(posedge clk); guard = guard + 1; end
            if (!rd_seen) fail("text read never completed");
            q = rd_q;
        end
    endtask

    task automatic wait_copier();
        integer guard;
        begin
            guard = 0;
            @(posedge clk);
            while ((osd_busy || pending[6]) && guard < 4_000_000) begin @(posedge clk); guard = guard + 1; end
            if (guard >= 4_000_000) begin fail("copier never finished"); $finish; end
            repeat (60) @(posedge clk);
        end
    endtask

    task automatic wait_idle();
        integer guard;
        begin
            guard = 0;
            while ((pending != 0 || u_ports.state != 0) && guard < 200000) begin @(posedge clk); guard = guard + 1; end
            repeat (60) @(posedge clk);
        end
    endtask

    task automatic esp_xfer(input integer start, input integer n);
        integer i;
        for (i = 0; i < n; i = i + 1) begin
            repeat (ESP_CLKS - 1) @(posedge clk);
            osd_wa <= start + i; osd_wd <= page[start + i]; osd_we <= 1'b1;
            @(posedge clk);
            osd_we <= 1'b0;
        end
    endtask

    // Bank 1 through port 1 and in the device, bank 0 lanes, strays
    logic [7:0] snap [0:(21'h008000*4)-1];     // the bank-1 half outside the text page, before
    task automatic snapshot();
        integer i;
        for (i = 0; i < 21'h008000 * 4; i = i + 1) snap[i] = u_h.u_xram.Mem[BANK1_BASE * 4 + i];
    endtask
    task automatic check_all(input string what);
        integer r, c, i, bad_rd, bad_mem, bad_a2, bad_stray;
        logic [31:0] q;
        logic [20:0] w;
        begin
            bad_rd = 0; bad_mem = 0; bad_a2 = 0; bad_stray = 0;
            for (r = 0; r < 24; r = r + 1)
                for (c = 0; c < 40; c = c + 2) begin
                    text_read(1'b1, row_addr(r) + c, q);
                    if (q !== page_word(r, c)) begin
                        bad_rd = bad_rd + 1;
                        if (bad_rd <= 3) $display("  bank 1 row %0d col %0d: read %08x want %08x", r, c, q, page_word(r, c));
                    end
                    w = BANK1_BASE + ((row_addr(r) + c) >> 1);
                    if (mem_word(w) !== page_word(r, c)) bad_mem = bad_mem + 1;
                end
            for (i = 0; i < 1024; i = i + 1)
                if (a2set[i]) begin
                    w = SHADOW_WORD_BASE + ((16'h0400 + i) >> 1);
                    if (u_h.u_xram.Mem[w * 4 + (i[0] ? 2 : 0)] !== a2txt[i]) bad_a2 = bad_a2 + 1;
                end
            for (i = 0; i < 21'h008000 * 4; i = i + 1)
                if ((i < 'h200 * 4 || i >= 'h400 * 4) && u_h.u_xram.Mem[BANK1_BASE * 4 + i] !== snap[i])
                    bad_stray = bad_stray + 1;
            check(bad_rd == 0,    $sformatf("%s: %0d bank-1 words wrong through the read port", what, bad_rd));
            check(bad_mem == 0,   $sformatf("%s: %0d bank-1 words wrong in the device", what, bad_mem));
            check(bad_a2 == 0,    $sformatf("%s: %0d Apple text bytes wrong", what, bad_a2));
            check(bad_stray == 0, $sformatf("%s: %0d bytes changed in bank 1 outside the text page", what, bad_stray));
            $display("  %-34s bank 1: %0d read / %0d device errors, Apple text %0d, strays %0d",
                     what, bad_rd, bad_mem, bad_a2, bad_stray);
        end
    endtask

    integer k, n_dbg;
    logic   load_on = 1'b0;
    logic [20:0] da, wa;

    // framebuffer ports: burst-8 reads and wide writes while load_on
    initial begin
        forever begin
            @(posedge clk);
            if (load_on) begin
                fire(5, 0, 1, 21'h010000 + (($urandom(seed) % 4096) & ~21'd7), 32'd0, 4'hF);
                fire(4, 1, 0, ($urandom(seed) % 4096) & ~21'd3, 32'h00000000, 4'hF);
            end
        end
    end

    initial begin
        for (k = 0; k < 960; k = k + 1) page[k] = 8'h00;
        #200 rst_n = 1'b1;
        wait (hr_init_done);
        $display("[%0t] init_done cal_ok=%0d proto_xccela=%0d det_fail=%0d", $time, cal_ok, proto_xccela, det_fail);
        check(cal_ok && proto_xccela && !det_fail, "boot: calibration / detection");
        snapshot();

        // ---- first pass after reset
        wait_copier();
        check_all("first pass");

        // ---- a page at link rate, the Apple writing its text page, FB busy
        for (k = 0; k < 960; k = k + 1) page[k] = $urandom(seed);
        load_on = 1'b1;
        fork
            esp_xfer(0, 960);
            begin
                for (k = 0; k < 1024; k = k + 1) begin
                    a2txt[k] = $urandom(seed); a2set[k] = 1'b1;
                    // one lane: {addr[0], main}
                    wa = (21'h000400 + k) >> 1;
                    fire(2, 1, 0, wa, {4{a2txt[k]}}, k[0] ? 4'b0100 : 4'b0001);
                    repeat (40) @(posedge clk);
                end
            end
        join
        load_on = 1'b0;
        wait_copier();
        wait_idle();
        check_all("page + slot writes + FB load");

        // ---- small writes, then debug reads during a copy
        for (k = 0; k < 30; k = k + 1) begin
            page[(k * 37) % 960] = $urandom(seed);
            esp_xfer((k * 37) % 960, 1);
        end
        for (k = 0; k < 960; k = k + 1) page[k] = $urandom(seed);
        n_dbg = 0;
        fork
            esp_xfer(0, 960);
            begin
                for (k = 0; k < 60; k = k + 1) begin
                    da = SHADOW_WORD_BASE + 21'h200 + ($urandom(seed) % 512);    // the Apple's text, static now
                    dbg_addr <= da; dbg_go <= 1'b1;
                    @(posedge clk);
                    dbg_go <= 1'b0;
                    @(posedge clk);
                    while (dbg_busy) @(posedge clk);
                    check(dbg_data === mem_word(da), $sformatf("debug read %05x: %08x want %08x", da, dbg_data, mem_word(da)));
                    n_dbg = n_dbg + 1;
                    repeat (150) @(posedge clk);
                end
            end
        join
        wait_copier();
        wait_idle();
        check_all("small writes + debug reads");

        check(timing_errors == 0 && contention_errors == 0,
              $sformatf("pin timing %0d / contention %0d", timing_errors, contention_errors));
        check(u_h.u_xram.timing_errors == 0, $sformatf("model timing errors %0d", u_h.u_xram.timing_errors));
        check(u_h.u_xram.undef_inst == 0 && u_h.u_xram.page_wraps == 0 && u_h.u_xram.ignored_cmds == 0,
              "model: undefined instruction / page wrap / ignored command");
        check(stat_rd_timeouts == 0, $sformatf("%0d read timeouts", stat_rd_timeouts));
        $display("device: %0d writes, %0d reads, %0d refresh pushouts; debug reads %0d",
                 u_h.u_xram.n_writes, u_h.u_xram.n_reads, u_h.u_xram.n_pushout, n_dbg);
        if (errors == 0) $display("OSD_TEXT_BANK_HR PASS (%0d checks)", checks);
        else             $display("OSD_TEXT_BANK_HR FAIL (%0d errors in %0d checks)", errors, checks);
        $finish;
    end

    initial begin
        #2_000_000_000;
        $display("OSD_TEXT_BANK_HR FAIL (timeout)");
        $finish;
    end
endmodule
