// tb_hdd_direct.sv — hdd.sv DIRECT_BUF = 1 (one sector buffer shared with the
// MCU, esp32_ospi_connector HDD_DIRECT) against DIRECT_BUF = 0 (own buffer,
// copied to and from a 32-bit window).
//
// Two cards on one 6502 bus, each with an MCU model that serves requests the
// way the ESP32 firmware does (serve_hdd in disk.c): on a READ it writes the
// block into SPACE 5, reads it back, acknowledges; on a WRITE it reads SPACE
// 5 and acknowledges. Card A's SPACE 5 is the connector's 32-bit window; card
// B's is hdd_block_buf, cut out of the connector source, with the connector's
// "writes only while a read is pending" gate.
//
// Random READ / WRITE / STATUS on both units, whole and partial blocks,
// unmounted and read-only units, requests the MCU never answers (the card
// times out) followed by the MCU's late block, and Apple resets mid-request.
// Checked on every access: the two cards return the same byte on the 6502
// bus; and per request: same result code, same block number at the MCU, the
// MCU of each card received exactly the buffer the 6502 built, and the 6502
// read exactly the block the MCU supplied.
//
// Run: sim/disk/run_direct.sh (Verilator --binary --timing).
`timescale 1ns / 1ps

module mcu_model #(parameter DIRECT = 0) (
    input  wire        clk,
    input  wire [1:0]  rd, wr,
    input  wire [31:0] lba,
    output reg  [1:0]  ack = 2'b00,
    // DIRECT = 0: the 32-bit window (the card is the client)
    input  wire [20:0] w_addr, input wire [31:0] w_data, input wire w_rd, w_wr,
    output wire [31:0] w_q, output wire w_ready,
    // DIRECT = 1: the MCU's byte port of the shared buffer
    output reg         e_we = 1'b0, output reg [8:0] e_addr = 9'd0,
    output reg  [7:0]  e_wdata = 8'd0, input wire [7:0] e_q,
    // bench control
    input  wire [1:0]  mode,          // 0 serve, 1 never answer, 2 answer late (block, no ack)
    input  wire [15:0] delay,
    input  wire [15:0] late_delay
);
    reg [31:0] win [0:255];
    reg [31:0] q_r; reg ready_r = 1'b0;
    always @(posedge clk) begin
        ready_r <= w_rd | w_wr;
        if (w_wr) win[w_addr[7:0]] <= w_data;
        if (w_rd) q_r <= win[w_addr[7:0]];
    end
    assign w_q = q_r; assign w_ready = ready_r;

    reg [7:0] cap [0:511];            // last block received on a WRITE
    reg [7:0] sup [0:511];            // last block supplied on a READ
    reg [31:0] last_lba = 0; reg last_unit = 0;
    integer n_rd = 0, n_wr = 0, n_late = 0, rb_bad = 0, serial = 0;

    function automatic [7:0] blk(input [31:0] l, input u, input integer s, input integer i);
        blk = 8'(i * 7) ^ 8'(i >> 8) ^ 8'(l * 13) ^ 8'(s * 29) ^ (u ? 8'hA5 : 8'h00);
    endfunction

    task automatic sp_write(input u, input integer i, input [7:0] d);
        if (DIRECT) begin
            // driven on the falling edge, sampled by the buffer on the rising one
            @(negedge clk); e_addr = 9'(i); e_wdata = d; e_we = 1'b1;
            @(negedge clk); e_we = 1'b0;
            if (($urandom % 4) == 0) @(negedge clk);
        end else begin
            win[{u, 7'(i >> 2)}][8*(i & 3) +: 8] = d;
        end
    endtask
    task automatic sp_read(input u, input integer i, output [7:0] d);
        if (DIRECT) begin
            @(negedge clk); e_addr = 9'(i); @(negedge clk); d = e_q;
        end else begin
            d = win[{u, 7'(i >> 2)}][8*(i & 3) +: 8];
        end
    endtask

    integer i; reg u; reg [7:0] b; reg is_wr; reg [31:0] l;
    integer lost, rb_withdrawn = 0; reg gone = 1'b0, serving = 1'b0;
    always @(posedge clk) if (serving && !((|rd) || (|wr))) gone <= 1'b1; else if (!serving) gone <= 1'b0;
    always begin
        @(posedge clk);
        if ((|rd) || (|wr)) begin
            u = rd[1] | wr[1]; is_wr = |wr; l = lba; serial = serial + 1;
            last_lba = l; last_unit = u;
            if (mode == 2'd1) begin
                wait (!((|rd) || (|wr)));
            end else if (mode == 2'd2) begin
                wait (!((|rd) || (|wr)));          // the card gave up
                repeat (late_delay) @(posedge clk);
                if (!is_wr) for (i = 0; i < 512; i = i + 1) sp_write(u, i, ~blk(l, u, serial, i));
                n_late = n_late + 1;
            end else begin
                serving = 1'b1;
                repeat (delay) @(posedge clk);
                if (is_wr) begin
                    for (i = 0; i < 512; i = i + 1) begin sp_read(u, i, b); cap[i] = b; end
                    n_wr = n_wr + 1;
                end else begin
                    for (i = 0; i < 512; i = i + 1) begin
                        sup[i] = blk(l, u, serial, i); sp_write(u, i, sup[i]);
                    end
                    lost = 0;
                    for (i = 0; i < 512; i = i + 1) begin
                        sp_read(u, i, b); if (b !== sup[i]) lost = lost + 1;
                    end
                    // A request withdrawn meanwhile (Apple reset) is not an
                    // error: the firmware checks, and does not acknowledge.
                    if ((|rd) && !gone) rb_bad = rb_bad + lost;
                    else if (lost != 0) rb_withdrawn = rb_withdrawn + 1;
                    n_rd = n_rd + 1;
                end
                if (((|rd) || (|wr)) && !gone) begin
                    ack[u] <= 1'b1; @(posedge clk); ack[u] <= 1'b0;
                end
                wait (!((|rd) || (|wr)));
                serving = 1'b0; @(posedge clk);
            end
        end
    end
endmodule

module tb_hdd_direct;
    parameter integer OPS = 400;
    localparam [7:0] CARD_ID = 8'd6;
    localparam [2:0] SLOT    = 3'd7;
    localparam TO_BITS = 13;                    // card gives up after 8192 clocks

    reg clk = 1'b0;
    always #9.26 clk = ~clk;

    a2bus_if a2bus_if ();
    slot_if  slot_if ();
    mem_port_if #(.PORT_ADDR_WIDTH(21), .DATA_WIDTH(32), .DQM_WIDTH(4), .PORT_OUTPUT_WIDTH(32)) ram_a ();
    mem_port_if #(.PORT_ADDR_WIDTH(21), .DATA_WIDTH(32), .DQM_WIDTH(4), .PORT_OUTPUT_WIDTH(32)) ram_b ();
    drive_volume_if vol_a[2] ();
    drive_volume_if vol_b[2] ();
    wire [7:0] do_a, do_b; wire oe_a, oe_b;

    HDD #(.ID(CARD_ID), .ENABLE(1'b1), .ACK_TIMEOUT_BITS(TO_BITS), .DIRECT_BUF(1'b0)) card_a (
        .a2bus_if(a2bus_if), .slot_if(slot_if), .data_o(do_a), .rd_en_o(oe_a),
        .ram_hdd_if(ram_a), .volumes(vol_a), .storage_settled_i(1'b1), .smartport_en_i(1'b0));
    HDD #(.ID(CARD_ID), .ENABLE(1'b1), .ACK_TIMEOUT_BITS(TO_BITS), .DIRECT_BUF(1'b1)) card_b (
        .a2bus_if(a2bus_if), .slot_if(slot_if), .data_o(do_b), .rd_en_o(oe_b),
        .ram_hdd_if(ram_b), .volumes(vol_b), .storage_settled_i(1'b1), .smartport_en_i(1'b0));

    // ---- volumes: same state on both cards --------------------------------
    reg [1:0] mounted = 2'b11, readonly = 2'b00;
    reg [1:0] mode = 2'd0; reg [15:0] delay = 16'd100, late_delay = 16'd50;
    wire [1:0] ack_a, ack_b;
    wire [1:0] rd_a = {vol_a[1].rd, vol_a[0].rd}, wr_a = {vol_a[1].wr, vol_a[0].wr};
    wire [1:0] rd_b = {vol_b[1].rd, vol_b[0].rd}, wr_b = {vol_b[1].wr, vol_b[0].wr};
    genvar g;
    generate for (g = 0; g < 2; g = g + 1) begin : g_vol
        assign vol_a[g].ready = 1'b1;           assign vol_b[g].ready = 1'b1;
        assign vol_a[g].mounted = mounted[g];   assign vol_b[g].mounted = mounted[g];
        assign vol_a[g].readonly = readonly[g]; assign vol_b[g].readonly = readonly[g];
        assign vol_a[g].size = 32'd1600;        assign vol_b[g].size = 32'd1600;
        assign vol_a[g].ack = ack_a[g];         assign vol_b[g].ack = ack_b[g];
    end endgenerate

    // ---- card A: window; card B: the connector's shared buffer -------------
    wire e_we; wire [8:0] e_addr; wire [7:0] e_wdata, e_q, card_q;
    mcu_model #(.DIRECT(0)) mcu_a (.clk(clk), .rd(rd_a), .wr(wr_a), .lba(vol_a[0].lba), .ack(ack_a),
        .w_addr(ram_a.addr), .w_data(ram_a.data), .w_rd(ram_a.rd), .w_wr(ram_a.wr),
        .w_q(ram_a.q), .w_ready(ram_a.ready),
        .e_we(), .e_addr(), .e_wdata(), .e_q(8'h00), .mode(mode), .delay(delay), .late_delay(late_delay));
    assign ram_a.available = 1'b1;
    mcu_model #(.DIRECT(1)) mcu_b (.clk(clk), .rd(rd_b), .wr(wr_b), .lba(vol_b[0].lba), .ack(ack_b),
        .w_addr(21'd0), .w_data(32'd0), .w_rd(1'b0), .w_wr(1'b0), .w_q(), .w_ready(),
        .e_we(e_we), .e_addr(e_addr), .e_wdata(e_wdata), .e_q(e_q),
        .mode(mode), .delay(delay), .late_delay(late_delay));
    // as esp32_ospi_connector g_hdd_direct wires it
    hdd_block_buf u_buf (.clk(clk),
        .esp_we(e_we && (|rd_b)), .esp_addr(e_addr), .esp_wdata(e_wdata), .esp_q(e_q),
        .card_we(ram_b.wr), .card_addr(ram_b.addr[8:0]), .card_wdata(ram_b.data[7:0]), .card_q(card_q));
    assign ram_b.q = {24'b0, card_q};
    assign ram_b.available = 1'b1;
    reg ready_b = 1'b0;
    always @(posedge clk) ready_b <= ram_b.rd | ram_b.wr;
    assign ram_b.ready = ready_b;

    // ---- bus interface defaults -------------------------------------------
    reg reset_n = 1'b0;
    assign a2bus_if.clk_logic = clk;  assign a2bus_if.clk_pixel = clk;
    assign a2bus_if.system_reset_n = reset_n; assign a2bus_if.device_reset_n = reset_n;
    reg phi0 = 1'b0; reg [15:0] addr = 16'h0000; reg rw_n = 1'b1; reg [7:0] data = 8'h00;
    assign a2bus_if.phi0 = phi0; assign a2bus_if.phi1 = ~phi0; assign a2bus_if.addr = addr;
    assign a2bus_if.rw_n = rw_n; assign a2bus_if.data = data;
    assign a2bus_if.phi0_posedge = 1'b0; assign a2bus_if.phi0_negedge = 1'b0;
    assign a2bus_if.phi1_posedge = 1'b0; assign a2bus_if.phi1_negedge = 1'b0;
    assign a2bus_if.clk_q3 = 1'b0; assign a2bus_if.clk_q3_posedge = 1'b0; assign a2bus_if.clk_q3_negedge = 1'b0;
    assign a2bus_if.clk_7M = 1'b0; assign a2bus_if.clk_7M_posedge = 1'b0; assign a2bus_if.clk_7M_negedge = 1'b0;
    assign a2bus_if.clk_14M_posedge = 1'b0; assign a2bus_if.m2sel_n = 1'b1; assign a2bus_if.m2b0 = 1'b0;
    assign a2bus_if.data_in_strobe = 1'b0; assign a2bus_if.sw_gs = 1'b0; assign a2bus_if.extended_cycle = 1'b0;
    assign a2bus_if.control_inh_n = 1'b1; assign a2bus_if.control_irq_n = 1'b1; assign a2bus_if.control_rdy_n = 1'b1;
    assign a2bus_if.control_dma_n = 1'b1; assign a2bus_if.control_nmi_n = 1'b1; assign a2bus_if.control_reset_n = reset_n;
    reg dev_select_n = 1'b1, config_select_n = 1'b1, card_enable = 1'b0;
    assign slot_if.slot = SLOT; assign slot_if.card_id = CARD_ID; assign slot_if.io_select_n = 1'b1;
    assign slot_if.dev_select_n = dev_select_n; assign slot_if.io_strobe_n = 1'b1;
    assign slot_if.config_select_n = config_select_n; assign slot_if.card_config = 32'd0;
    assign slot_if.card_enable = card_enable;

    integer errors = 0, reads_cmp = 0;
    task automatic bad(input string s);
        errors = errors + 1;
        if (errors <= 12) $display("FAIL: %s (t=%0t)", s, $time);
    endtask

    task automatic cpu_write(input [3:0] reg_a, input [7:0] d);
        addr = 16'hC080 | {8'h00, SLOT, 1'b0, 4'h0} | {12'h0, reg_a};
        rw_n = 1'b0; data = d; dev_select_n = 1'b0;
        repeat (27) @(posedge clk); phi0 = 1'b1;
        repeat (27) @(posedge clk); phi0 = 1'b0;
        dev_select_n = 1'b1; rw_n = 1'b1; addr = 16'h0000;
        repeat (20) @(posedge clk);
    endtask
    // both cards must put the same byte on the bus (except the busy bit,
    // which the caller compares after both have finished)
    task automatic cpu_read(input [3:0] reg_a, output [7:0] da, output [7:0] db);
        addr = 16'hC080 | {12'h0, reg_a};
        rw_n = 1'b1; dev_select_n = 1'b0;
        repeat (27) @(posedge clk); phi0 = 1'b1;
        repeat (26) @(posedge clk);
        da = do_a; db = do_b;
        if (oe_a !== oe_b) bad("rd_en differs");
        @(posedge clk); phi0 = 1'b0;
        dev_select_n = 1'b1; addr = 16'h0000;
        repeat (20) @(posedge clk);
    endtask
    task automatic rd_same(input [3:0] reg_a, output [7:0] d);
        reg [7:0] da, db;
        cpu_read(reg_a, da, db); reads_cmp = reads_cmp + 1;
        if (da !== db) bad($sformatf("reg %h: A=%02x B=%02x", reg_a, da, db));
        d = da;
    endtask
    task automatic wait_done(output [7:0] st);
        reg [7:0] sa, sb; integer k;
        k = 0;
        do begin cpu_read(4'h1, sa, sb); k = k + 1; end while ((sa[7] || sb[7]) && k < 4000);
        if (sa[7] || sb[7]) bad("never completed");
        if (sa !== sb) bad($sformatf("status A=%02x B=%02x", sa, sb));
        st = sa;
    endtask

    reg [7:0] bm [0:511];             // what the sector buffer must hold
    integer op, i, n, kind, n_rd_ok = 0, n_wr_ok = 0, n_err = 0, n_to = 0, n_rst = 0, n_part = 0;
    reg [7:0] st, res, rb; reg u; reg [15:0] blkno; reg known;

    initial begin
        for (i = 0; i < 512; i = i + 1) bm[i] = 8'h00;
        known = 1'b0;                 // buffer contents unknown until first whole fill
        repeat (4) @(posedge clk); reset_n = 1'b1; repeat (4) @(posedge clk);
        card_enable = 1'b1; config_select_n = 1'b0; repeat (2) @(posedge clk);
        config_select_n = 1'b1; repeat (4) @(posedge clk);

        for (op = 0; op < OPS; op = op + 1) begin
            kind = $urandom % 16;
            u = $urandom & 1; blkno = 16'($urandom);
            mounted  = (($urandom % 12) == 0) ? 2'($urandom) : 2'b11;
            readonly = (($urandom % 10) == 0) ? 2'($urandom) : 2'b00;
            delay    = 16'(($urandom % 3) == 0 ? ($urandom % 8) : 50 + ($urandom % 3000));
            late_delay = 16'($urandom % 400);
            mode     = (($urandom % 9) == 0) ? 2'd1 + 2'($urandom & 1) : 2'd0;
            cpu_write(4'h3, {u, 7'h00});
            cpu_write(4'h6, blkno[7:0]); cpu_write(4'h7, blkno[15:8]);
            if (kind == 0) begin
                // STATUS
                cpu_write(4'h2, 8'h00); rd_same(4'h0, rb); wait_done(st); rd_same(4'hB, res);
            end else if (kind < 8) begin
                // READ
                cpu_write(4'h2, 8'h01); rd_same(4'h0, rb);
                if (kind == 7 && mode == 2'd0 && mounted[u]) begin
                    // Apple reset while the request is up
                    repeat (30 + ($urandom % 2000)) @(posedge clk);
                    reset_n = 1'b0; repeat (6) @(posedge clk); reset_n = 1'b1; n_rst = n_rst + 1;
                    repeat (3000) @(posedge clk);
                    wait (mcu_a.rd == 0 && mcu_b.rd == 0); repeat (1200) @(posedge clk);
                    known = 1'b0;
                    card_enable = 1'b1; config_select_n = 1'b0; repeat (2) @(posedge clk);
                    config_select_n = 1'b1; repeat (4) @(posedge clk);
                end else begin
                    wait_done(st); rd_same(4'hB, res);
                    if (!st[0]) begin
                        if (mcu_a.last_lba !== {16'd0, blkno} || mcu_b.last_lba !== {16'd0, blkno}) bad("read lba");
                        if (mcu_a.last_unit !== u || mcu_b.last_unit !== u) bad("read unit");
                        for (i = 0; i < 512; i = i + 1) begin
                            if (mcu_a.sup[i] !== mcu_b.sup[i]) bad("supplied blocks differ");
                            bm[i] = mcu_b.sup[i];
                        end
                        known = 1'b1; n_rd_ok = n_rd_ok + 1;
                        cpu_write(4'h2, 8'h01);                 // pointer back to 0, as the ROM does
                        n = (($urandom % 4) == 0) ? ($urandom % 512) : 512;
                        for (i = 0; i < n; i = i + 1) begin
                            rd_same(4'h8, rb);
                            if (rb !== bm[i]) bad($sformatf("read byte %0d = %02x, block has %02x", i, rb, bm[i]));
                        end
                    end else begin
                        n_err = n_err + 1;
                        if (mode != 2'd0 && mounted[u]) begin
                            n_to = n_to + 1;
                            repeat (600 * 3 + 500) @(posedge clk);   // let a late block arrive
                        end
                    end
                end
            end else begin
                // WRITE (a partial fill leaves the rest of the buffer as it was)
                cpu_write(4'h2, 8'h02);
                n = (($urandom % 4) == 0 && known) ? ($urandom % 512) : 512;
                if (n != 512) n_part = n_part + 1;
                for (i = 0; i < n; i = i + 1) begin
                    rb = 8'($urandom); cpu_write(4'h8, rb); bm[i] = rb;
                end
                if (n == 512) known = 1'b1;
                rd_same(4'h0, rb); wait_done(st); rd_same(4'hB, res);
                if (!st[0]) begin
                    if (mcu_a.last_lba !== {16'd0, blkno} || mcu_b.last_lba !== {16'd0, blkno}) bad("write lba");
                    if (mcu_a.last_unit !== u || mcu_b.last_unit !== u) bad("write unit");
                    for (i = 0; i < 512; i = i + 1) begin
                        if (mcu_a.cap[i] !== bm[i]) bad($sformatf("card A: MCU got byte %0d = %02x, buffer %02x", i, mcu_a.cap[i], bm[i]));
                        if (mcu_b.cap[i] !== bm[i]) bad($sformatf("card B: MCU got byte %0d = %02x, buffer %02x", i, mcu_b.cap[i], bm[i]));
                    end
                    n_wr_ok = n_wr_ok + 1;
                end else begin
                    n_err = n_err + 1;
                    if (mode != 2'd0 && mounted[u] && !readonly[u]) n_to = n_to + 1;
                end
                // read the buffer back through NEXTBYTE: still what the 6502 built
                if (known && ($urandom % 3) == 0) begin
                    cpu_write(4'h2, 8'h02);
                    for (i = 0; i < 64; i = i + 1) begin
                        rd_same(4'h8, rb);
                        if (rb !== bm[i]) bad($sformatf("buffer byte %0d = %02x, expected %02x", i, rb, bm[i]));
                    end
                end
            end
        end
        $display("FINAL ops=%0d reads_ok=%0d writes_ok=%0d partial=%0d errors_returned=%0d timeouts=%0d late_blocks=%0d/%0d resets=%0d bus_reads_compared=%0d readback_bad=%0d/%0d withdrawn_blocks_not_landed=%0d mismatches=%0d",
                 OPS, n_rd_ok, n_wr_ok, n_part, n_err, n_to, mcu_a.n_late, mcu_b.n_late, n_rst, reads_cmp,
                 mcu_a.rb_bad, mcu_b.rb_bad, mcu_b.rb_withdrawn, errors);
        if (errors == 0 && n_rd_ok > OPS/8 && n_wr_ok > OPS/8 && n_to > 3 && n_rst > 2 &&
            mcu_a.rb_bad == 0 && mcu_b.rb_bad == 0)
            $display("HDD DIRECT RESULT: PASS");
        else
            $display("HDD DIRECT RESULT: FAIL");
        $finish;
    end
endmodule
