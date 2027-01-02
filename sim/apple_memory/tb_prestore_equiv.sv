// Equivalence bench for apple_memory's SHADOW_WR_PRESTORE option: two copies
// of the module, 0 and 1, get the same random bus cycles, video and VGC
// fetches and the same memory-port answers (the model answers copy A's
// requests and both copies receive the answers). Every output of the two is
// compared on every clock; the write port's address, data and byte enables
// are compared when it writes (without wr they show the FIFO slot at the read
// pointer, which with PRESTORE holds the next entry early).
// A third pair runs with coalescing off (SHADOW_WR_COALESCE = 0).
`timescale 1ns/1ps
module tb_prestore_equiv;
    parameter PRESTORE = 1;   // dut_b's options (run.sh builds every combination)
    parameter ADDR_REG = 1;
    reg clk = 0; always #9.259 clk = ~clk;
    reg rst_n = 0;
    integer seed = 7;

    // ---- shared stimulus ----
    reg        rw_n = 1, m2sel_n = 0, m2b0 = 0, strobe = 0, phi1p = 0, sw_gs = 1;
    reg [15:0] addr = 0; reg [7:0] data = 0;
    reg [15:0] v_addr = 0; reg v_bank = 0, v_rd = 0;
    reg        vgc_active = 0, vgc_rd = 0; reg [12:0] vgc_addr = 0;
    reg        slotcap_clr = 0; reg [1:0] raw_at_data = 0;
    reg        m_avail = 0;                 // write port
    reg        r_avail = 1, r_ready = 0; reg [31:0] r_q = 0;   // read port

    integer mismatches = 0, pushes = 0, pops = 0, maxfill = 0, fulls = 0, cyc = 0;

    genvar g;
    generate for (g = 0; g < 2; g = g + 1) begin : cfg      // 0: coalescing on, 1: off
        a2bus_if bus_a(), bus_b();
        a2mem_if mem_a(), mem_b();
        mem_port_if #(.PORT_ADDR_WIDTH(21), .DATA_WIDTH(32), .DQM_WIDTH(4), .PORT_OUTPUT_WIDTH(32))
            wr_a(), wr_b(), rd_a(), rd_b();
        wire [31:0] vd_a, vd_b, gd_a, gd_b; wire vr_a, vr_b, gr_a, gr_b;
        wire [7:0] drop_a, drop_b, rs_a, rs_b, ss_a, ss_b;
        wire [23:0] c0_a, c0_b, c1_a, c1_b, c2_a, c2_b, c3_a, c3_b;

`define DRIVE(B) \
        assign B.clk_logic = clk; assign B.clk_pixel = clk; \
        assign B.system_reset_n = rst_n; assign B.device_reset_n = rst_n; \
        assign B.rw_n = rw_n; assign B.addr = addr; assign B.m2sel_n = m2sel_n; assign B.m2b0 = m2b0; \
        assign B.data = data; assign B.data_in_strobe = strobe; assign B.sw_gs = sw_gs; \
        assign B.phi1_posedge = phi1p; assign B.extended_cycle = 1'b0; \
        assign B.phi0 = 0; assign B.phi0_posedge = 0; assign B.phi0_negedge = 0; \
        assign B.phi1 = 0; assign B.phi1_negedge = 0; assign B.clk_q3 = 0; \
        assign B.clk_q3_posedge = 0; assign B.clk_q3_negedge = 0; assign B.clk_7M = 0; \
        assign B.clk_7M_posedge = 0; assign B.clk_7M_negedge = 0; assign B.clk_14M_posedge = 0;
        `DRIVE(bus_a)
        `DRIVE(bus_b)
        assign wr_a.available = m_avail; assign wr_b.available = m_avail;
        assign wr_a.ready = 0; assign wr_b.ready = 0; assign wr_a.q = 0; assign wr_b.q = 0;
        assign rd_a.available = r_avail_g; assign rd_b.available = r_avail_g;
        assign rd_a.ready = r_ready_g; assign rd_b.ready = r_ready_g;
        assign rd_a.q = r_q_g; assign rd_b.q = r_q_g;

        // read-port model: answers copy A; one beat, or four on a burst
        reg r_avail_g = 1, r_ready_g = 0; reg [31:0] r_q_g = 0;
        integer beats = 0, wait_n = 0;
        always @(posedge clk) begin
            r_ready_g <= 0;
            if (rd_a.rd && r_avail_g) begin
                beats  <= rd_a.burst ? 4 : 1;
                wait_n <= 1 + ({$random(seed)} % 12);
                r_avail_g <= 0;
            end else if (beats != 0) begin
                if (wait_n != 0) wait_n <= wait_n - 1;
                else begin
                    r_ready_g <= 1; r_q_g <= $random(seed);
                    beats <= beats - 1;
                    if (beats == 1) r_avail_g <= 1;
                end
            end
        end

        // dut_a: the module from a git revision (run.sh), options off
        apple_memory_old #(.VGC_MEMORY(1), .SHADOW_WR_COALESCE(g == 0), .SHADOW_WR_HOLD(24),
                       .SHADOW_WR_PRESTORE(0)) dut_a (
            .a2bus_if(bus_a), .a2mem_if(mem_a), .main_mem_if(wr_a), .video_mem_if(rd_a),
            .video_reset_n_i(rst_n), .video_address_i(v_addr), .video_bank_i(v_bank), .video_rd_i(v_rd),
            .video_data_o(vd_a), .video_ready_o(vr_a),
            .vgc_active_i(vgc_active), .vgc_address_i(vgc_addr), .vgc_rd_i(vgc_rd),
            .vgc_data_o(gd_a), .vgc_ready_o(gr_a),
            .dbg_shadow_drop_o(drop_a), .dbg_rd_state_o(rs_a),
            .slotcap_clr_i(slotcap_clr), .raw_at_data_i(raw_at_data),
            .dbg_wr_sel_cnt_o(c0_a), .dbg_wr_e1_cnt_o(c1_a), .dbg_wr_push_cnt_o(c2_a),
            .dbg_wr_noe1_hi_cnt_o(c3_a), .dbg_text_ss_o(ss_a));
        apple_memory #(.VGC_MEMORY(1), .SHADOW_WR_COALESCE(g == 0), .SHADOW_WR_HOLD(24),
                       .SHADOW_WR_PRESTORE(PRESTORE), .SHADOW_WR_ADDR_REG(ADDR_REG)) dut_b (
            .a2bus_if(bus_b), .a2mem_if(mem_b), .main_mem_if(wr_b), .video_mem_if(rd_b),
            .video_reset_n_i(rst_n), .video_address_i(v_addr), .video_bank_i(v_bank), .video_rd_i(v_rd),
            .video_data_o(vd_b), .video_ready_o(vr_b),
            .vgc_active_i(vgc_active), .vgc_address_i(vgc_addr), .vgc_rd_i(vgc_rd),
            .vgc_data_o(gd_b), .vgc_ready_o(gr_b),
            .dbg_shadow_drop_o(drop_b), .dbg_rd_state_o(rs_b),
            .slotcap_clr_i(slotcap_clr), .raw_at_data_i(raw_at_data),
            .dbg_wr_sel_cnt_o(c0_b), .dbg_wr_e1_cnt_o(c1_b), .dbg_wr_push_cnt_o(c2_b),
            .dbg_wr_noe1_hi_cnt_o(c3_b), .dbg_text_ss_o(ss_b));

        wire [127:0] sw_a = {mem_a.TEXT_MODE, mem_a.MIXED_MODE, mem_a.PAGE2, mem_a.HIRES_MODE, mem_a.AN0, mem_a.AN1,
                             mem_a.AN2, mem_a.AN3, mem_a.STORE80, mem_a.RAMRD, mem_a.RAMWRT, mem_a.INTCXROM,
                             mem_a.ALTZP, mem_a.SLOTC3ROM, mem_a.COL80, mem_a.ALTCHAR, mem_a.INTC8ROM, mem_a.SLOTROM,
                             mem_a.TEXT_COLOR, mem_a.BACKGROUND_COLOR, mem_a.BORDER_COLOR, mem_a.MONOCHROME_MODE,
                             mem_a.MONOCHROME_DHIRES_MODE, mem_a.SHRG_MODE, mem_a.LINEARIZE_MODE, mem_a.aux_mem};
        wire [127:0] sw_b = {mem_b.TEXT_MODE, mem_b.MIXED_MODE, mem_b.PAGE2, mem_b.HIRES_MODE, mem_b.AN0, mem_b.AN1,
                             mem_b.AN2, mem_b.AN3, mem_b.STORE80, mem_b.RAMRD, mem_b.RAMWRT, mem_b.INTCXROM,
                             mem_b.ALTZP, mem_b.SLOTC3ROM, mem_b.COL80, mem_b.ALTCHAR, mem_b.INTC8ROM, mem_b.SLOTROM,
                             mem_b.TEXT_COLOR, mem_b.BACKGROUND_COLOR, mem_b.BORDER_COLOR, mem_b.MONOCHROME_MODE,
                             mem_b.MONOCHROME_DHIRES_MODE, mem_b.SHRG_MODE, mem_b.LINEARIZE_MODE, mem_b.aux_mem};

        wire bad_w =
            (wr_a.wr !== wr_b.wr) || (wr_a.rd !== wr_b.rd) || (wr_a.burst !== wr_b.burst) ||
            (wr_a.wr && ({wr_a.addr, wr_a.data, wr_a.byte_en} !== {wr_b.addr, wr_b.data, wr_b.byte_en})) ||
            ({rd_a.rd, rd_a.wr, rd_a.burst} !== {rd_b.rd, rd_b.wr, rd_b.burst}) ||
            (rd_a.rd && (rd_a.addr !== rd_b.addr)) ||
            ({vr_a, gr_a} !== {vr_b, gr_b}) || (vr_a && (vd_a !== vd_b)) || (gr_a && (gd_a !== gd_b)) ||
            ({drop_a, rs_a, ss_a, c0_a, c1_a, c2_a, c3_a} !== {drop_b, rs_b, ss_b, c0_b, c1_b, c2_b, c3_b}) ||
            (sw_a !== sw_b) || (dut_a.sw_idle_w !== dut_b.sw_idle_w) ||
            (dut_a.sw_count_w !== dut_b.sw_count_w);
        always @(posedge clk) if (rst_n) begin
            if (bad_w) begin
                if (mismatches < 10) $display("MISMATCH cfg=%0d cyc=%0d wr %b/%b addr %h/%h data %h/%h be %h/%h cnt %0d/%0d",
                    g, cyc, wr_a.wr, wr_b.wr, wr_a.addr, wr_b.addr, wr_a.data, wr_b.data, wr_a.byte_en, wr_b.byte_en,
                    dut_a.sw_count_w, dut_b.sw_count_w);
                mismatches <= mismatches + 1;
            end
            if (dut_b.sw_push_w) pushes <= pushes + 1;
            if (wr_b.wr) pops <= pops + 1;
            if (dut_b.sw_count_w > maxfill) maxfill <= dut_b.sw_count_w;
            if (dut_b.sw_full_w) fulls <= fulls + 1;
        end
    end endgenerate

    // ---- bus cycles ----
    integer k, gap, mode, r;
    task bus_cycle;
        begin
            r = $random(seed);
            case ({$random(seed)} % 16)
                0, 1, 2:    addr = 16'h0400 + ({$random(seed)} % 16'h0800);          // text pages
                3:          addr = 16'hC000 + ({$random(seed)} % 16'h0100);          // soft switches
                4:          addr = $random(seed);
                5, 6:       addr = addr + 16'd1;                                     // runs (coalescing)
                7:          addr = addr + 16'd2;
                default:    addr = 16'h2000 + ({$random(seed)} % 16'h8000);          // hires / SHR
            endcase
            data = $random(seed);
            rw_n = (mode == 2) ? 1'b0 : (({$random(seed)} % 4) == 0);
            m2sel_n = (({$random(seed)} % 16) == 0);
            m2b0 = $random(seed);
            raw_at_data = $random(seed);
            @(posedge clk); #1 phi1p = 1; @(posedge clk); #1 phi1p = 0;
            repeat (1 + ({$random(seed)} % 3)) @(posedge clk);
            #1 strobe = 1; @(posedge clk); #1 strobe = 0;
            gap = (mode == 0) ? 30 + ({$random(seed)} % 30) : (mode == 1) ? ({$random(seed)} % 8) : 0;
            repeat (gap) @(posedge clk);
        end
    endtask

    // write-port availability, video and VGC fetches: free-running random
    integer avail_pct = 50;
    always @(posedge clk) begin
        cyc <= cyc + 1;
        m_avail <= (({$random(seed)} % 100) < avail_pct);
        v_rd <= 0; vgc_rd <= 0;
        if (({$random(seed)} % 40) == 0) begin v_rd <= 1; v_addr <= $random(seed); v_bank <= 0; end
        if (({$random(seed)} % 60) == 0) begin vgc_rd <= vgc_active; vgc_addr <= $random(seed); end
        if (({$random(seed)} % 5000) == 0) vgc_active <= ~vgc_active;
        slotcap_clr <= (({$random(seed)} % 20000) == 0);
    end

    initial begin
        if ($value$plusargs("seed=%d", seed)) $display("seed %0d", seed);
        repeat (20) @(posedge clk); rst_n = 1; repeat (10) @(posedge clk);
        mode = 0; avail_pct = 80; for (k = 0; k < 4000; k = k + 1) bus_cycle();     // bus-like spacing
        mode = 1; avail_pct = 30; for (k = 0; k < 30000; k = k + 1) bus_cycle();    // fast, busy port
        mode = 2; avail_pct = 5;  for (k = 0; k < 20000; k = k + 1) bus_cycle();    // all writes, port starved: full + drops
        mode = 1; avail_pct = 95; for (k = 0; k < 20000; k = k + 1) bus_cycle();
        repeat (2000) @(posedge clk);
        $display("FINAL cycles=%0d pushes=%0d writes=%0d max_fill=%0d full_cycles=%0d mismatches=%0d",
                 cyc, pushes, pops, maxfill, fulls, mismatches);
        if (mismatches == 0 && pushes > 10000 && maxfill == 16 && fulls > 100)
            $display("PRESTORE EQUIV RESULT: PASS");
        else
            $display("PRESTORE EQUIV RESULT: FAIL");
        $finish;
    end
endmodule
