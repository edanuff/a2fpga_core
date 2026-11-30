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
    wire [191:0] tl_fail, tl_ref;
    wire [1:0] raw_at_data;
    wire [7:0] text_ss, drop_cnt, rd_state;

    apple_bus #(.GS(1), .GS_AUTODETECT(0), .CLOCK_SPEED_HZ(54_000_000)) u_bus (
        .clk_logic_i(clk), .clk_pixel_i(clk), .system_reset_n_i(rst_n), .device_reset_n_i(rst_n),
        .a2_phi1_i(phi1), .a2_q3_i(q3), .a2_7M_i(m7), .sw_gs_i(1'b1), .gs_status_o(),
        .a2bus_if(a2bus_if), .a2_a_i(a_bus), .a2_d_i(d_bus), .a2_rw_n_i(rw_n),
        .a2_inh_n(1'b1), .a2_rdy_n(1'b1), .a2_dma_n(1'b1), .a2_nmi_n(1'b1), .a2_reset_n(1'b1),
        .a2_mb20(m2b0), .a2_sync_n(1'b1), .a2_m2sel_n(m2sel_n), .a2_res_out_n(), .a2_int_out_n(),
        .a2_int_in_n(1'b1), .a2_dma_out_n(), .a2_dma_in_n(1'b1), .irq_n_i(1'b1), .reset_hold_i(1'b0), .sleep_o(),
        .slotcap_clr_i(slotcap_clr), .dbg_wr_nosel_cnt_o(nosel_cnt), .dbg_wr_late_cnt_o(late_cnt),
        .dbg_wr_nosel_b1_cnt_o(nosel_b1_cnt), .dbg_nosel_b1_first_o(nosel_b1_first),
        .dbg_tl_fail_o(tl_fail), .dbg_tl_ref_o(tl_ref), .dbg_wr_nosel_last_o(nosel_last), .dbg_raw_at_data_o(raw_at_data));

    apple_memory #(.VGC_MEMORY(1)) u_mem (
        .a2bus_if(a2bus_if), .a2mem_if(a2mem_if), .main_mem_if(main_if), .video_mem_if(video_if),
        .video_address_i(16'h0), .video_bank_i(1'b0), .video_rd_i(1'b0), .video_data_o(), .video_ready_o(),
        .vgc_active_i(1'b0), .vgc_address_i(13'h0), .vgc_rd_i(1'b0), .vgc_data_o(), .vgc_ready_o(),
        .dbg_shadow_drop_o(drop_cnt), .dbg_rd_state_o(rd_state),
        .slotcap_clr_i(slotcap_clr), .raw_at_data_i(raw_at_data), .dbg_wr_sel_cnt_o(sel_cnt),
        .dbg_wr_e1_cnt_o(e1_cnt), .dbg_wr_push_cnt_o(push_cnt), .dbg_wr_noe1_hi_cnt_o(noe1_hi_cnt),
        .dbg_wr_noe1_last_o(noe1_last), .dbg_text_ss_o(text_ss));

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
    real c_sel_a = -1.0, c_sel_b = -1.0, c_b0_a = -1.0, c_b0_b = -1.0;
    initial forever begin
        @(posedge phi1);
        if (c_go) begin #(60.0); a_bus = c_addr; rw_n = 1'b0; #(T_PHASE - 60.0 + 30.0); d_bus = c_data; end
    end
    initial forever begin
        @(posedge phi1);
        if (c_go && c_sel_a >= 0.0) begin #(c_sel_a); m2sel_n = 1'b0; #(c_sel_b - c_sel_a); m2sel_n = 1'b1; end
    end
    initial forever begin
        @(posedge phi1);
        if (c_go && c_b0_a >= 0.0) begin #(c_b0_a); m2b0 = 1'b1; #(c_b0_b - c_b0_a); m2b0 = 1'b0; end
    end
    task automatic slot_write(input [15:0] addr, input [7:0] data, input real sel_a, input real sel_b, input real b0_a, input real b0_b);
        c_addr = addr; c_data = data; c_sel_a = sel_a; c_sel_b = sel_b; c_b0_a = b0_a; c_b0_b = b0_b; c_go = 1'b1;
        @(posedge phi1); #5; c_go = 1'b0;           // the drivers have the command
        @(posedge phi1); #1;                       // the cycle is over: idle the bus
        a_bus = 16'h0000; d_bus = 8'h00; rw_n = 1'b1; m2sel_n = 1'b1; m2b0 = 1'b0;
        repeat (40) @(posedge clk);                 // let the FIFO drain and the counters settle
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
    function automatic string bits64(input [63:0] v);
        return $sformatf("%b", v);
    endfunction
    task automatic show_tl(input string name, input [191:0] tl);
        $display("  %s PHI0  %s", name, bits64(tl[191:128]));
        $display("  %s M2B0  %s", name, bits64(tl[127:64]));
        $display("  %s M2SELn %s   (one clk_logic per bit, oldest left, bit 0 = the DATA_COUNT clk at the right)", name, bits64(tl[63:0]));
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
        if (tl_ref == 192'd0) begin errors++; $display("ERROR T1 reference timeline not captured"); end
        show_tl("ref ", tl_ref);
        $display("---- T2 /M2SEL asserted late and short: after the address sample (~400 ns raw: ADDR_COUNT 18 clks + the 2-clk synchroniser), gone before DATA_COUNT");
        clear();
        slot_write(16'h7801, 8'hDD, 440.0, T_PHASE + 150.0, Q3_FALL - 70.0, Q3_FALL + 70.0);
        expect_u("T2 SEL", sel_cnt, 0); expect_u("T2 NOSEL", nosel_cnt, 1); expect_u("T2 LATE", late_cnt, 0);
        expect_u("T2 NOSEL_B1", nosel_b1_cnt, 1);
        expect_u("T2 first record addr", nosel_b1_first[15:0], 16'h7801); expect_u("T2 first record flags[7:6]", nosel_b1_first[31:30], 2'b11);
        show_tl("fail", tl_fail);
        $display("---- T3 /M2SEL asserted late and held to DATA_COUNT: NOSEL + LATE");
        clear();
        slot_write(16'h7802, 8'hDD, 440.0, 2.0*T_PHASE - 20.0, Q3_FALL - 70.0, Q3_FALL + 70.0);
        expect_u("T3 NOSEL", nosel_cnt, 1); expect_u("T3 LATE", late_cnt, 1); expect_u("T3 NOSEL_B1", nosel_b1_cnt, 1);
        expect_u("T3 SEL", sel_cnt, 0);
        show_tl("fail", tl_fail);
        $display("---- T4 /M2SEL early and short: before ADDR_COUNT only");
        clear();
        slot_write(16'h7803, 8'hDD, 20.0, 250.0, Q3_FALL - 70.0, Q3_FALL + 70.0);
        expect_u("T4 NOSEL", nosel_cnt, 1); expect_u("T4 LATE", late_cnt, 0); expect_u("T4 NOSEL_B1", nosel_b1_cnt, 1); expect_u("T4 SEL", sel_cnt, 0);
        show_tl("fail", tl_fail);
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
        show_tl("fail", tl_fail);
        $display("---- T7 bank-00 unshadowed write seen with /M2SEL high and no M2B0: NOSEL but not NOSEL_B1, no record");
        clear();
        slot_write(16'h6000, 8'h11, -1.0, -1.0, -1.0, -1.0);
        expect_u("T7 NOSEL", nosel_cnt, 1); expect_u("T7 NOSEL_B1", nosel_b1_cnt, 0); expect_u("T7 first record valid", nosel_b1_first[31], 0);
        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule
