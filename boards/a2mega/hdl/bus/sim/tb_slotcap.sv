// tb_slotcap.sv - the a2mega slot capture (apple_bus + apple_memory) against synthetic
// IIgs slot cycles whose /M2SEL and M2B0 windows are placed freely in the cycle, to see
// what the window-58 counters and the raw-pin timelines say for each placement.
// 2026-11-29: the GS/OS desktop dashes are posted bank-01 writes the card's shadow lacks
// while the motherboard's E1 has them; the first dirty launcher transition's last NOSEL
// record was a bank-01 write with /M2SEL high at both samples.
//
// Timing model (54 MHz clk_logic, PHI0 ~1.023 MHz): PHI1 high 489 ns then PHI0 high 489 ns
// (a2bus_timing derives PHI0 = ~PHI1); 7M square; Q3 a 2 MHz square with its first fall
// ~280 ns into PHI1 (where apple_bus samples M2B0). ADDR_COUNT 18 clks = 333 ns into PHI1,
// DATA_COUNT 15 clks = 278 ns into PHI0 (sampled on the clk_logic edge after the
// synchroniser's two-clk delay). Address/RW/data are driven as a IIgs slot cycle would.
`timescale 1ns/1ps
module tb_slotcap;
    localparam real T_CLK = 18.5185;      // 54 MHz
    localparam real T_PHASE = 489.0;      // PHI1 high, then PHI0 high
    logic clk = 0;  always #(T_CLK/2) clk = ~clk;
    logic phi1 = 0, q3 = 0, m7 = 0;
    logic rst_n = 0;
    logic [15:0] a_bus = 16'h0000;  logic [7:0] d_bus = 8'h00;  logic rw_n = 1'b1;
    logic m2sel_n = 1'b1, m2b0 = 1'b0;

    a2bus_if a2bus_if();
    a2mem_if a2mem_if();
    mem_port_if #(.PORT_ADDR_WIDTH(21), .DATA_WIDTH(32), .DQM_WIDTH(4), .PORT_OUTPUT_WIDTH(32)) main_if();
    mem_port_if #(.PORT_ADDR_WIDTH(21), .DATA_WIDTH(32), .DQM_WIDTH(4), .PORT_OUTPUT_WIDTH(32)) video_if();
    assign main_if.available = 1'b1;  assign main_if.ready = 1'b0;  assign main_if.q = '0;
    assign video_if.available = 1'b1; assign video_if.ready = 1'b0; assign video_if.q = '0;

    logic slotcap_clr = 1'b0;
    wire [23:0] nosel_cnt, late_cnt, nosel_b1_cnt, sel_cnt, e1_cnt, push_cnt, noe1_hi_cnt;
    wire [31:0] nosel_last, nosel_b1_first, noe1_last;
    wire [639:0] tl_fail;
    logic m2b0_mode = 1'b0; logic [5:0] m2b0_count = 6'd0;   // window 60
    wire [15:0] stamp;
    wire [23:0] rw_late_cnt, addr_moved_cnt;
    wire [31:0] rw_late_last, addr_moved_last;
    // the check: its socket side is driven by the bench (clk_gs 105 MHz)
    logic clk_gs = 0; always #(4.76) clk_gs = ~clk_gs;
    logic sw_evt = 0, sw_pw = 0; logic [23:0] sw_addr = '0; logic [7:0] sw_data = '0; logic [2:0] sw_prev = 3'b110; wire [63:0] chk_match_prev;
    wire cap_evt, cap_e1; wire [15:0] cap_addr; wire [7:0] cap_data;
    wire [23:0] chk_match, chk_miss, chk_miss_to, chk_dmism, chk_extra;
    wire [511:0] chk_fault_rec; wire [3:0] chk_fault_n; wire [15:0] chk_first_match;
    wire [31:0] chk_dmism_rec, chk_extra_rec; wire [23:0] chk_bmism_e1, chk_bmism_e0; wire [3:0] chk_level; wire chk_trig;
    wire [1:0] raw_at_data;
    wire [7:0] text_ss, drop_cnt, rd_state;

    apple_bus #(.GS(1), .GS_AUTODETECT(0), .CLOCK_SPEED_HZ(54_000_000)) u_bus (
        .clk_logic_i(clk), .clk_pixel_i(clk), .system_reset_n_i(rst_n), .device_reset_n_i(rst_n),
        .a2_phi1_i(phi1), .a2_q3_i(q3), .a2_7M_i(m7), .sw_gs_i(1'b1), .gs_status_o(),
        .a2bus_if(a2bus_if), .a2_a_i(a_bus), .a2_d_i(d_bus), .a2_rw_n_i(rw_n),
        .a2_inh_n(1'b1), .a2_rdy_n(1'b1), .a2_dma_n(1'b1), .a2_nmi_n(1'b1), .a2_reset_n(1'b1),
        .a2_mb20(m2b0), .a2_sync_n(1'b1), .a2_m2sel_n(m2sel_n), .a2_res_out_n(), .a2_int_out_n(),
        .a2_int_in_n(1'b1), .a2_dma_out_n(), .a2_dma_in_n(1'b1), .irq_n_i(1'b1), .reset_hold_i(1'b0), .sleep_o(),
        .slotcap_clr_i(slotcap_clr), .m2b0_mode_i(m2b0_mode), .m2b0_count_i(m2b0_count), .cycle_stamp_o(stamp),
        .dbg_wr_nosel_cnt_o(nosel_cnt), .dbg_wr_late_cnt_o(late_cnt),
        .dbg_wr_nosel_b1_cnt_o(nosel_b1_cnt), .dbg_nosel_b1_first_o(nosel_b1_first),
        .tl_trig_i(chk_trig), .dbg_tl_fail_o(tl_fail),
        .dbg_rw_late_cnt_o(rw_late_cnt), .dbg_rw_late_last_o(rw_late_last),
        .dbg_addr_moved_cnt_o(addr_moved_cnt), .dbg_addr_moved_last_o(addr_moved_last),
        .dbg_wr_nosel_last_o(nosel_last), .dbg_raw_at_data_o(raw_at_data));

    apple_memory #(.VGC_MEMORY(1)) u_mem (
        .a2bus_if(a2bus_if), .a2mem_if(a2mem_if), .main_mem_if(main_if), .video_mem_if(video_if),
        .video_address_i(16'h0), .video_bank_i(1'b0), .video_rd_i(1'b0), .video_data_o(), .video_ready_o(),
        .vgc_active_i(1'b0), .vgc_address_i(13'h0), .vgc_rd_i(1'b0), .vgc_data_o(), .vgc_ready_o(),
        .dbg_shadow_drop_o(drop_cnt), .dbg_rd_state_o(rd_state),
        .slotcap_clr_i(slotcap_clr), .raw_at_data_i(raw_at_data), .dbg_wr_sel_cnt_o(sel_cnt),
        .dbg_wr_e1_cnt_o(e1_cnt), .dbg_wr_push_cnt_o(push_cnt), .dbg_wr_noe1_hi_cnt_o(noe1_hi_cnt),
        .dbg_wr_noe1_last_o(noe1_last), .dbg_text_ss_o(text_ss),
        .cap_evt_o(cap_evt), .cap_e1_o(cap_e1), .cap_addr_o(cap_addr), .cap_data_o(cap_data));

    slot_capture_check #(.TIMEOUT_CLKS(432)) u_chk (
        .clk_gs(clk_gs), .rst_gs_n(rst_n), .sock_wr_evt_i(sw_evt), .sock_wr_pw_i(sw_pw), .sock_wr_addr_i(sw_addr), .sock_wr_data_i(sw_data), .sock_wr_prev_i(sw_prev),
        .clk(clk), .rst_n(rst_n), .clr_i(slotcap_clr), .cap_evt_i(cap_evt), .cap_e1_i(cap_e1), .cap_addr_i(cap_addr), .cap_data_i(cap_data),
        .cap_rw_n_i(a2bus_if.rw_n), .cap_m2sel_n_i(a2bus_if.m2sel_n), .cap_m2b0_i(a2bus_if.m2b0), .stamp_i(stamp),
        .match_cnt_o(chk_match), .miss_cnt_o(chk_miss), .miss_to_cnt_o(chk_miss_to), .dmism_cnt_o(chk_dmism), .extra_cnt_o(chk_extra),
        .bmism_e1_cnt_o(chk_bmism_e1), .bmism_e0_cnt_o(chk_bmism_e0), .fault_rec_o(chk_fault_rec), .fault_n_o(chk_fault_n),
        .first_match_stamp_o(chk_first_match), .match_prev_o(chk_match_prev), .dmism_rec_o(chk_dmism_rec), .extra_rec_o(chk_extra_rec),
        .tl_trig_o(chk_trig), .fifo_level_o(chk_level));

    // ---- free-running slot clocks: PHI1/PHI0, 7M, Q3 (its first fall at Q3_FALL ns into PHI1)
    localparam real Q3_FALL = 280.0;
    real t_phi1_rise = 0.0;
    initial begin
        forever begin
            phi1 = 1; t_phi1_rise = $realtime; #(T_PHASE); phi1 = 0; #(T_PHASE);
        end
    end
    initial forever #(T_PHASE/7.0) m7 = ~m7;
    initial begin   // Q3: high for 210 ns, low for 280 ns (2 MHz), phased so a fall lands at Q3_FALL in PHI1
        #(Q3_FALL - 210.0);
        forever begin q3 = 1; #(210.0); q3 = 0; #(279.0); end
    end

    // ---- one slot write cycle: windows in ns from the PHI1 rise (negative = none)
    //      sel_a/sel_b: /M2SEL low from sel_a to sel_b; b0_a/b0_b: M2B0 high from b0_a to b0_b.
    //      Three free-running drivers pick the command up at the next PHI1 rise (a fork with
    //      real delays inside a task crashed the simulator build, so none is used).
    int errors = 0;
    logic [15:0] c_addr = 16'h0; logic [7:0] c_data = 8'h0; logic c_go = 1'b0;
    logic c_rw_late = 1'b0, c_data_late = 1'b0, c_addr_move = 1'b0, c_b0_shape = 1'b0;
    real c_sel_a = -1.0, c_sel_b = -1.0, c_b0_a = -1.0, c_b0_b = -1.0;
    initial forever begin
        @(posedge phi1);
        if (c_go) begin
            #(60.0); a_bus = c_addr; rw_n = c_rw_late ? 1'b1 : 1'b0;
            if (c_rw_late) begin #(400.0); rw_n = 1'b0; #(T_PHASE - 460.0 + 30.0); end else #(T_PHASE - 60.0 + 30.0);
            if (c_addr_move) a_bus = c_addr + 16'd1;
            if (c_data_late) begin d_bus = 8'h00; #(420.0); d_bus = c_data; end else d_bus = c_data;
        end
    end
    initial forever begin
        @(posedge phi1);
        if (c_go && c_sel_a >= 0.0) begin #(c_sel_a); m2sel_n = 1'b0; #(c_sel_b - c_sel_a); m2sel_n = 1'b1; end
    end
    initial forever begin
        @(posedge phi1);
        if (c_go && c_b0_a >= 0.0) begin
            #(c_b0_a); m2b0 = 1'b1;
            if (c_b0_shape) begin #(20.0); m2b0 = 1'b0; #(c_b0_b - c_b0_a - 40.0); m2b0 = 1'b1; #(20.0); m2b0 = 1'b0; end
            else begin #(c_b0_b - c_b0_a); m2b0 = 1'b0; end
        end
    end
    task automatic slot_write(input [15:0] addr, input [7:0] data, input real sel_a, input real sel_b, input real b0_a, input real b0_b);
        c_addr = addr; c_data = data; c_sel_a = sel_a; c_sel_b = sel_b; c_b0_a = b0_a; c_b0_b = b0_b; c_go = 1'b1;
        @(posedge phi1); #5; c_go = 1'b0;           // the drivers have the command
        @(posedge phi1); #1;                       // the cycle is over: idle the bus
        a_bus = 16'h0000; d_bus = 8'h00; rw_n = 1'b1; m2sel_n = 1'b1; m2b0 = 1'b0;
        repeat (40) @(posedge clk);                 // let the FIFO drain and the counters settle
    endtask
    task automatic post(input [23:0] addr, input [7:0] data, input bit pw);   // a socket write ended (clk_gs)
        @(posedge clk_gs); sw_addr = addr; sw_data = data; sw_pw = pw; sw_evt = 1'b1; @(posedge clk_gs); sw_evt = 1'b0;
    endtask
    task automatic settle_timeout();   // longer than TIMEOUT_CLKS of clk_logic
        repeat (520) @(posedge clk);
    endtask
    task automatic idle_cycles(input int n);
        repeat (n) begin @(posedge phi1); end
    endtask
    task automatic clear();
        @(posedge clk); slotcap_clr = 1'b1; @(posedge clk); slotcap_clr = 1'b0; repeat (4) @(posedge clk);
    endtask
    task automatic expect_u(input string what, input int got, input int want);
        if (got !== want) begin errors++; $display("ERROR %s = %0d, want %0d", what, got, want); end
    endtask
    function automatic string bits128(input [127:0] v);
        return $sformatf("%b", v);
    endfunction
    task automatic show_tl(input string name, input [639:0] tl);
        $display("  %s LATCH %s", name, bits128(tl[639:512]));
        $display("  %s RWn   %s", name, bits128(tl[511:384]));
        $display("  %s PHI0  %s", name, bits128(tl[383:256]));
        $display("  %s M2B0  %s", name, bits128(tl[255:128]));
        $display("  %s M2SELn %s   (one clk_logic per bit, oldest left, bit 0 = the clk of the MISS at the right)", name, bits128(tl[127:0]));
    endtask

    initial begin
        #(200); rst_n = 1'b1;
        idle_cycles(4);
        // the soft switches apple_memory decodes E1 from: none set -> E1 = M2B0 only
        $display("---- T1 captured posted bank-01 write: /M2SEL low whole cycle, M2B0 140 ns around the Q3 fall");
        clear();
        slot_write(16'h7800, 8'hDD, 40.0, 2.0*T_PHASE - 20.0, Q3_FALL - 70.0, Q3_FALL + 70.0);
        expect_u("T1 SEL", sel_cnt, 1); expect_u("T1 E1", e1_cnt, 1); expect_u("T1 PUSH", push_cnt, 1);
        expect_u("T1 NOSEL", nosel_cnt, 0); expect_u("T1 LATE", late_cnt, 0); expect_u("T1 NOSEL_B1", nosel_b1_cnt, 0);
        expect_u("T1 NOE1_HI", noe1_hi_cnt, 0);
        $display("---- T2 /M2SEL asserted late and short: after the address sample (~400 ns raw: ADDR_COUNT 18 clks + the 2-clk synchroniser), gone before DATA_COUNT");
        clear();
        slot_write(16'h7801, 8'hDD, 440.0, T_PHASE + 150.0, Q3_FALL - 70.0, Q3_FALL + 70.0);
        expect_u("T2 SEL", sel_cnt, 0); expect_u("T2 NOSEL", nosel_cnt, 1); expect_u("T2 LATE", late_cnt, 0);
        expect_u("T2 NOSEL_B1", nosel_b1_cnt, 1);
        expect_u("T2 first record addr", nosel_b1_first[15:0], 16'h7801); expect_u("T2 first record flags[7:6]", nosel_b1_first[31:30], 2'b11);
        $display("---- T3 /M2SEL asserted late and held to DATA_COUNT: NOSEL + LATE");
        clear();
        slot_write(16'h7802, 8'hDD, 440.0, 2.0*T_PHASE - 20.0, Q3_FALL - 70.0, Q3_FALL + 70.0);
        expect_u("T3 NOSEL", nosel_cnt, 1); expect_u("T3 LATE", late_cnt, 1); expect_u("T3 NOSEL_B1", nosel_b1_cnt, 1);
        expect_u("T3 SEL", sel_cnt, 0);
        $display("---- T4 /M2SEL early and short: before ADDR_COUNT only");
        clear();
        slot_write(16'h7803, 8'hDD, 20.0, 250.0, Q3_FALL - 70.0, Q3_FALL + 70.0);
        expect_u("T4 NOSEL", nosel_cnt, 1); expect_u("T4 LATE", late_cnt, 0); expect_u("T4 NOSEL_B1", nosel_b1_cnt, 1); expect_u("T4 SEL", sel_cnt, 0);
        $display("---- T5 M2B0 pulse missed (140 ns pulse well after the Q3 fall), /M2SEL fine: SEL but not E1");
        clear();
        slot_write(16'h7804, 8'hDD, 40.0, 2.0*T_PHASE - 20.0, Q3_FALL + 150.0, Q3_FALL + 290.0);
        expect_u("T5 SEL", sel_cnt, 1); expect_u("T5 E1", e1_cnt, 0); expect_u("T5 PUSH", push_cnt, 0);
        expect_u("T5 NOE1_HI", noe1_hi_cnt, 1); expect_u("T5 noe1 record addr", noe1_last[15:0], 16'h7804);
        expect_u("T5 noe1 record valid", noe1_last[31], 1); expect_u("T5 noe1 record m2b0", noe1_last[30], 0);
        $display("---- T6 the fix's case (T31): /M2SEL low only between the two samples (440 ns PHI1 .. 200 ns PHI0)");
        clear();
        slot_write(16'h7805, 8'hDD, 440.0, T_PHASE + 200.0, Q3_FALL - 70.0, Q3_FALL + 70.0);
        $display("  T6 with the two-point sample: SEL %0d NOSEL %0d LATE %0d NOSEL_B1 %0d (a sticky-OR /M2SEL would make this SEL 1 / E1 1)",
                 sel_cnt, nosel_cnt, late_cnt, nosel_b1_cnt);
`ifdef M2SEL_STICKY
        expect_u("T6 SEL (sticky)", sel_cnt, 1); expect_u("T6 E1 (sticky)", e1_cnt, 1);
`else
        expect_u("T6 NOSEL (two-point)", nosel_cnt, 1); expect_u("T6 NOSEL_B1 (two-point)", nosel_b1_cnt, 1);
`endif
        $display("---- T7 bank-00 unshadowed write seen with /M2SEL high and no M2B0: NOSEL but not NOSEL_B1, no record");
        clear();
        slot_write(16'h6000, 8'h11, -1.0, -1.0, -1.0, -1.0);
        expect_u("T7 NOSEL", nosel_cnt, 1); expect_u("T7 NOSEL_B1", nosel_b1_cnt, 0); expect_u("T7 first record valid", nosel_b1_first[31], 0);
        $display("---- T8 the check: a posted bank-01 write, captured: MATCH");
        clear();
        post(24'h017800, 8'hDD, 1);
        slot_write(16'h7800, 8'hDD, 40.0, 2.0*T_PHASE - 20.0, Q3_FALL - 70.0, Q3_FALL + 70.0);
        expect_u("T8 MATCH", chk_match, 1); expect_u("T8 MISS", chk_miss, 0); expect_u("T8 EXTRA", chk_extra, 0); expect_u("T8 level", chk_level, 0);
        $display("---- T9 (T31) R/W falling after the address sample: latched as a read, in no counter; the check times it out as MISS_TO, RW_LATE counts it");
        clear();
        post(24'h017801, 8'hDD, 1);
        c_rw_late = 1'b1;
        slot_write(16'h7801, 8'hDD, 40.0, 2.0*T_PHASE - 20.0, Q3_FALL - 70.0, Q3_FALL + 70.0);
        c_rw_late = 1'b0;
        settle_timeout();
        expect_u("T9 SEL", sel_cnt, 0); expect_u("T9 NOSEL", nosel_cnt, 0); expect_u("T9 RW_LATE", rw_late_cnt, 1);
        expect_u("T9 RW_LATE last addr", rw_late_last[15:0], 16'h7801);
        expect_u("T9 MISS_TO", chk_miss_to, 1); expect_u("T9 MATCH", chk_match, 0);
        expect_u("T9 rec0 lost addr", chk_fault_rec[15:0], 16'h7801); expect_u("T9 rec0 kind", chk_fault_rec[30:29], 1); expect_u("T9 records", chk_fault_n, 1);
        if (tl_fail == 640'd0) begin errors++; $display("ERROR T9 timeline not frozen at the MISS"); end
        show_tl("miss", tl_fail);
        $display("---- T10 stale data: the bus still holds the previous byte (00) at the data sample: DATA_MISMATCH");
        clear();
        post(24'h017802, 8'hDD, 1);
        c_data_late = 1'b1;
        slot_write(16'h7802, 8'hDD, 40.0, 2.0*T_PHASE - 20.0, Q3_FALL - 70.0, Q3_FALL + 70.0);
        c_data_late = 1'b0;
        expect_u("T10 DMISM", chk_dmism, 1); expect_u("T10 dmism rec posted", chk_dmism_rec[23:16], 8'hDD); expect_u("T10 dmism rec captured", chk_dmism_rec[31:24], 8'h00);
        $display("---- T11 /M2SEL only between the samples: NOSEL on the slot side, MISS_TO in the check");
        clear();
        post(24'h017803, 8'hDD, 1);
        slot_write(16'h7803, 8'hDD, 440.0, T_PHASE + 200.0, Q3_FALL - 70.0, Q3_FALL + 70.0);
        settle_timeout();
        expect_u("T11 NOSEL", nosel_cnt, 1); expect_u("T11 MISS_TO", chk_miss_to, 1);
        $display("---- T12 a lost write followed by a captured one: MISS by the next capture, then MATCH");
        clear();
        post(24'h017804, 8'hDD, 1);
        post(24'h017805, 8'hDD, 1);
        slot_write(16'h7805, 8'hDD, 40.0, 2.0*T_PHASE - 20.0, Q3_FALL - 70.0, Q3_FALL + 70.0);
        expect_u("T12 MISS", chk_miss, 1); expect_u("T12 MATCH", chk_match, 1); expect_u("T12 rec0 lost addr", chk_fault_rec[15:0], 16'h7804);
        expect_u("T12 rec0 kind", chk_fault_rec[30:29], 0); expect_u("T12 rec0 cap data", chk_fault_rec[55:48], 8'hDD);
        if (chk_first_match == 16'hFFFF) begin errors++; $display("ERROR T12 first-match stamp not set"); end
        $display("---- T13 a capture nothing posted (a direct E1 write the socket side did not report): EXTRA");
        clear();
        slot_write(16'h7806, 8'hDD, 40.0, 2.0*T_PHASE - 20.0, Q3_FALL - 70.0, Q3_FALL + 70.0);
        expect_u("T13 EXTRA", chk_extra, 1); expect_u("T13 extra rec addr", chk_extra_rec[15:0], 16'h7806);
        $display("---- T14 a direct E1 write reported and captured; a posted bank-00 (E0) write reported and captured");
        clear();
        post(24'hE17807, 8'h11, 0);
        slot_write(16'h7807, 8'h11, 40.0, 2.0*T_PHASE - 20.0, Q3_FALL - 70.0, Q3_FALL + 70.0);
        post(24'h002800, 8'h22, 1);
        slot_write(16'h2800, 8'h22, 40.0, 2.0*T_PHASE - 20.0, -1.0, -1.0);
        expect_u("T14 MATCH", chk_match, 2); expect_u("T14 MISS", chk_miss, 0); expect_u("T14 EXTRA", chk_extra, 0);
        $display("---- T15 address pins moved by the data sample: ADDR_MOVED");
        clear();
        post(24'h017808, 8'hDD, 1);
        c_addr_move = 1'b1;
        slot_write(16'h7808, 8'hDD, 40.0, 2.0*T_PHASE - 20.0, Q3_FALL - 70.0, Q3_FALL + 70.0);
        c_addr_move = 1'b0;
        expect_u("T15 ADDR_MOVED", addr_moved_cnt, 1); expect_u("T15 last latched", addr_moved_last[15:0], 16'h7808); expect_u("T15 last pins", addr_moved_last[31:16], 16'h7809);
        $display("---- T16 M2B0 read 0 on a posted bank-01 $6000-$9FFF write: the capture drops it; the check says BANK_MISMATCH, NOE1_HI counts it");
        clear();
        post(24'h017809, 8'hDD, 1);
        slot_write(16'h7809, 8'hDD, 40.0, 2.0*T_PHASE - 20.0, Q3_FALL + 150.0, Q3_FALL + 290.0);
        expect_u("T16 BANK_MISMATCH E1->E0", chk_bmism_e1, 1); expect_u("T16 BANK E0->E1", chk_bmism_e0, 0); expect_u("T16 MISS", chk_miss, 0); expect_u("T16 EXTRA", chk_extra, 0);
        expect_u("T16 rec0 addr", chk_fault_rec[15:0], 16'h7809); expect_u("T16 rec0 kind", chk_fault_rec[30:29], 2); expect_u("T16 rec0 prev", chk_fault_rec[26:24], 3'b110); expect_u("T16 rec0 posted e1", chk_fault_rec[28], 1); expect_u("T16 rec0 captured e1", chk_fault_rec[27], 0);
        expect_u("T16 NOE1_HI", noe1_hi_cnt, 1); expect_u("T16 PUSH", push_cnt, 0);
        if (tl_fail == 640'd0) begin errors++; $display("ERROR T16 timeline not frozen at the BANK_MISMATCH"); end
        show_tl("bank", tl_fail);
        // ---- the M2B0 sample sweep (window 60: count mode). The pulse sits at 210-350 ns of raw PH1 time;
        //      in count mode a count N latches the 2FF-synchronised pin, i.e. the pin as it was ~(N-2) clks
        //      (18.5 ns each) after the synchronised PH1 rise, itself ~2 clks after the pin edge: raw time ~ N x 18.5 ns.
        //      true 1 = a solid 140 ns pulse; true 0 = 20 ns ridges at 210 and 330 ns around a low.
        m2b0_mode = 1'b1;
        $display("---- T17 count mode, sample BEFORE the pulse (count 6 ~ 110 ns): a true 1 reads 0 -> BANK E1->E0, dropped");
        m2b0_count = 6'd6; clear();
        post(24'h01780A, 8'hDD, 1);
        slot_write(16'h780A, 8'hDD, 40.0, 2.0*T_PHASE - 20.0, 210.0, 350.0);
        expect_u("T17 BANK E1->E0", chk_bmism_e1, 1); expect_u("T17 E1", e1_cnt, 0);
        $display("---- T18 count mode, sample in the CENTRE (count 15 ~ 280 ns): a true 1 reads 1, a true 0 reads 0");
        m2b0_count = 6'd15; clear();
        post(24'h01780B, 8'hDD, 1);
        slot_write(16'h780B, 8'hDD, 40.0, 2.0*T_PHASE - 20.0, 210.0, 350.0);
        c_b0_shape = 1'b1;
        post(24'h00280B, 8'h22, 1);
        slot_write(16'h280B, 8'h22, 40.0, 2.0*T_PHASE - 20.0, 210.0, 350.0);
        c_b0_shape = 1'b0;
        expect_u("T18 MATCH", chk_match, 2); expect_u("T18 BANK E1->E0", chk_bmism_e1, 0); expect_u("T18 BANK E0->E1", chk_bmism_e0, 0);
        $display("---- T19 count mode, sample on the LEADING ridge (count 12 ~ 220 ns): a true 0 reads 1 -> BANK E0->E1");
        m2b0_count = 6'd12; clear();
        c_b0_shape = 1'b1;
        post(24'h00280C, 8'h22, 1);
        slot_write(16'h280C, 8'h22, 40.0, 2.0*T_PHASE - 20.0, 210.0, 350.0);
        c_b0_shape = 1'b0;
        $display("  T19 BANK E0->E1 %0d MATCH %0d (ridge 20 ns wide: a sample of 18.5 ns may miss it - reported, not asserted)", chk_bmism_e0, chk_match);
        $display("---- T20 count mode, sample AFTER the pulse (count 24 ~ 445 ns): a true 1 reads 0 -> BANK E1->E0");
        m2b0_count = 6'd24; clear();
        post(24'h01780D, 8'hDD, 1);
        slot_write(16'h780D, 8'hDD, 40.0, 2.0*T_PHASE - 20.0, 210.0, 350.0);
        expect_u("T20 BANK E1->E0", chk_bmism_e1, 1);
        if (tl_fail == 640'd0) begin errors++; $display("ERROR T20 timeline not frozen"); end
        show_tl("late", tl_fail);
        $display("---- T21 back to the Q3-edge sample (window 60 = 0): the T1 case again");
        m2b0_mode = 1'b0; m2b0_count = 6'd0; clear();
        post(24'h01780E, 8'hDD, 1);
        slot_write(16'h780E, 8'hDD, 40.0, 2.0*T_PHASE - 20.0, Q3_FALL - 70.0, Q3_FALL + 70.0);
        expect_u("T21 MATCH", chk_match, 1); expect_u("T21 E1", e1_cnt, 1); expect_u("T21 match by predecessor posted", chk_match_prev[63:48], 1);
        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule
