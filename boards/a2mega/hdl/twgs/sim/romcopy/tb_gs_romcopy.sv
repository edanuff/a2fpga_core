// Bench - gs_accel_romcopy's reading of the machine's ROM version (2026-12-26).
//
// A broker's hold and idle reads are modelled as the module's contract has them:
// held a few clks after hold, then one read of idle_a_o completed every few clks
// (the address sampled when the read is issued, no sooner than the clk after the
// last one's strobe; the strobe when it completes).
// The "machine" is a 16 MB map with a ROM whose identification bytes the test
// sets: banks FE/FF always, banks FC/FD on a ROM 3; a ROM 01's FC/FD read FF.
//
// Checked for each case: rom3_o, ver_o, id_ok_o; that every image byte written is
// the machine's byte of the address it was read from; the first address and the
// count of the image's reads (128 KB from FE0000, or 256 KB from FC0000); that
// rom3_o moves only while the core is held; and the sum.
//
// Run: ./run_gs_romcopy_sim.sh
`timescale 1ns/1ps
module tb_gs_romcopy;
    logic clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    logic        start = 0, ready = 1;
    logic [7:0]  mach [0:(1<<18)-1];         // FC0000-FFFFFF as the machine reads
    logic [7:0]  img_lo [0:(1<<18)-1], img_no [0:(1<<18)-1];
    bit          wr_lo [0:(1<<18)-1], wr_no [0:(1<<18)-1];
    int          errors = 0;

    // two instances on the same machine: an image with room for FC/FD, and one without
    logic        hold [2], held [2], stb [2], flush [2], we [2], busy [2], valid [2], usable [2], rom3 [2], idok [2];
    logic [23:0] ia [2];
    logic [7:0]  idd [2], wd [2], ver [2], copies [2];
    logic [17:0] wa [2];
    logic [15:0] sum [2];
    logic [13:0] fidx [2];
    for (genvar g = 0; g < 2; g++) begin : g_i
        gs_accel_romcopy #(.ROM_LO(g == 0)) u (
            .clk(clk), .rst_n(rst_n), .start_i(start), .ready_i(ready),
            .hold_o(hold[g]), .idle_a_o(ia[g]), .held_i(held[g]), .idle_stb_i(stb[g]), .wbusy_i(1'b0),
            .idle_d_i(idd[g]), .nm_flush_o(flush[g]), .nm_flush_idx_o(fidx[g]),
            .rom_we_o(we[g]), .rom_wa_o(wa[g]), .rom_wd_o(wd[g]),
            .busy_o(busy[g]), .valid_o(valid[g]), .usable_o(usable[g]),
            .rom3_o(rom3[g]), .ver_o(ver[g]), .id_ok_o(idok[g]), .sum_o(sum[g]), .copies_o(copies[g]));
        // the broker: held three clks after hold; a read issued, completed four clks later
        int          hc, rc;
        logic [23:0] ra;
        int          n_rd;
        logic [23:0] first_a;
        logic        rom3_q;
        always_ff @(posedge clk) begin
            stb[g] <= 1'b0;
            rom3_q <= rom3[g];
            if (rom3_q !== rom3[g] && !(held[g] & hold[g])) begin $display("ERROR: rom3_o moved outside a hold (%0d)", g); errors++; end
            if (!hold[g]) begin hc <= 0; held[g] <= 1'b0; rc <= 0; end
            else begin
                if (hc < 3) hc <= hc + 1; else held[g] <= 1'b1;
                if (held[g]) begin
                    if (rc == 2) begin ra <= ia[g]; rc <= 3; end            // issue (two clks after a strobe at the soonest: the PHY's issue point)
                    else if (rc == 4) begin                                   // complete
                        stb[g] <= 1'b1; idd[g] <= (ra[23:18] == 6'h3F) ? mach[ra[17:0]] : 8'hEE; rc <= 0;
                        if (ra[23:18] != 6'h3F) begin $display("ERROR: a read outside the ROM banks: %06h", ra); errors++; end
                        if (n_rd == 4) first_a <= ra;
                        if (!flush[g]) n_rd <= n_rd + 1;      // (while the near memory is emptied the reads go on, unused)
                    end else rc <= rc + 1;
                end
            end
            if (start) n_rd <= 0;
        end
    end
    always_ff @(posedge clk) begin
        if (we[0]) begin img_lo[wa[0]] <= wd[0]; wr_lo[wa[0]] <= 1; end
        if (we[1]) begin img_no[wa[1]] <= wd[1]; wr_no[wa[1]] <= 1; end
    end

    task automatic one(input string name, input logic [7:0] b3, input logic [7:0] c0, input logic [7:0] v,
                       input bit want3);
        int bad;
        logic [15:0] s128, s256;
        for (int i = 0; i < (1<<18); i++) begin
            mach[i] = (i < (1<<17) && !want3) ? 8'hFF : 8'((i * 7) ^ (i >> 9) ^ 8'h5A);
            wr_lo[i] = 0; wr_no[i] = 0; img_lo[i] = 8'hxx; img_no[i] = 8'hxx;
        end
        mach[18'h3FBB3] = b3; mach[18'h3FBC0] = c0; mach[18'h3FB59] = v;
        s128 = 0; s256 = 0;
        for (int i = 0; i < (1<<18); i++) begin s256 += mach[i]; if (i >= (1<<17)) s128 += mach[i]; end
        @(posedge clk); start <= 1; @(posedge clk); start <= 0;
        wait (busy[0] && busy[1]); wait (!busy[0] && !busy[1]); @(posedge clk);
        for (int g = 0; g < 2; g++) begin
            if (!valid[g]) begin $display("ERROR %s/%0d: not valid", name, g); errors++; end
            if (rom3[g] !== want3 || ver[g] !== v || idok[g] !== (b3 == 8'h06 && c0 == 8'hE0)) begin
                $display("ERROR %s/%0d: rom3 %b (want %b) ver %02h id_ok %b", name, g, rom3[g], want3, ver[g], idok[g]); errors++;
            end
        end
        // instance 0: 256 KB for a ROM 3, 128 KB otherwise; instance 1: 128 KB always
        bad = 0;
        for (int i = 0; i < (1<<18); i++) begin
            bit w0 = want3 || (i >= (1<<17)), w1 = (i >= (1<<17));
            if (wr_lo[i] != w0 || (w0 && img_lo[i] !== mach[i])) bad++;
            if (wr_no[i] != w1 || (w1 && img_no[i] !== mach[i])) bad++;
        end
        if (bad) begin $display("ERROR %s: %0d image bytes wrong or misplaced", name, bad); errors++; end
        if (g_i[0].n_rd != 4 + (want3 ? (1<<18) : (1<<17)) || g_i[0].first_a != (want3 ? 24'hFC0000 : 24'hFE0000)) begin
            $display("ERROR %s/0: %0d reads, the image's first at %06h", name, g_i[0].n_rd, g_i[0].first_a); errors++; end
        if (g_i[1].n_rd != 4 + (1<<17) || g_i[1].first_a != 24'hFE0000) begin
            $display("ERROR %s/1: %0d reads, the image's first at %06h", name, g_i[1].n_rd, g_i[1].first_a); errors++; end
        if (sum[0] !== (want3 ? s256 : s128) || sum[1] !== s128) begin
            $display("ERROR %s: sum %04h / %04h, want %04h / %04h", name, sum[0], sum[1], want3 ? s256 : s128, s128); errors++; end
        $display("%-22s rom3 %b/%b ver %02h id_ok %b reads %0d/%0d", name, rom3[0], rom3[1], ver[0], idok[0], g_i[0].n_rd, g_i[1].n_rd);
    endtask

    initial begin
        repeat (4) @(posedge clk); rst_n = 1; repeat (2) @(posedge clk);
        if (rom3[0] !== 1'b0 || rom3[1] !== 1'b0) begin $display("ERROR: rom3_o out of reset"); errors++; end
        one("ROM 01",              8'h06, 8'hE0, 8'h01, 0);
        one("ROM 3",               8'h06, 8'hE0, 8'h03, 1);
        one("ROM 01 after a ROM 3", 8'h06, 8'hE0, 8'h01, 0);
        one("ROM 00",              8'h06, 8'hE0, 8'h00, 0);
        one("version 03, FBB3 bad", 8'h38, 8'hE0, 8'h03, 0);
        one("version 03, FBC0 bad", 8'h06, 8'h00, 8'h03, 0);
        one("floating bus (FF)",   8'hFF, 8'hFF, 8'hFF, 0);
        one("version 04",          8'h06, 8'hE0, 8'h04, 0);
        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule
