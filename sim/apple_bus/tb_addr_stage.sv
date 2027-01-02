// apple_bus ADDR_FABRIC_STAGE: three copies of the bus sampler on the same
// pins - the file from a git revision (apple_bus_old), the working tree with
// the parameter 0, and with it 1.
//   parameter 0: every output and every a2bus_if signal identical each clock
//   parameter 1: addr / rw_n / m2sel_n are the old ones one clock later;
//                everything else identical each clock; and at every clock a
//                consumer can act on (any PHI edge strobe, any clock of PHI0,
//                the data strobe) the three match the old ones exactly.
// Pins: 14.318 MHz-derived PHI1 / Q3 / 7M with a long cycle every 65th,
// against an unrelated 54 MHz clock; address, R/W and /M2SEL change 30-250 ns
// into PHI1 (sometimes again after the sample), data in PHI0, M2B0 pulses,
// and $C029 read-modify-write pairs so the GS detector fires mid-run.
`timescale 1ns / 1ps
module tb_addr_stage;
    logic clk = 1'b0;
    always #9.2595 clk = ~clk;

    // ---- Apple side
    logic phi1 = 1'b1, q3 = 1'b1, c7m = 1'b0;
    logic [15:0] a = 16'h0; logic [7:0] d = 8'h0; logic rw_n = 1'b1, m2sel_n = 1'b1, mb20 = 1'b0;
    logic sw_gs = 1'b0, slotcap_clr = 1'b0;
    int seed, cyc = 0, ncyc = 200000;
    real T14 = 69.8413;
    logic [31:0] lfsr = 32'h1;
    function automatic logic [31:0] rnd();
        lfsr ^= lfsr << 13; lfsr ^= lfsr >> 17; lfsr ^= lfsr << 5;
        return lfsr;
    endfunction
    always #(T14/2.0) c7m = ~c7m;    // "7M" pin: any free-running square wave will do here

    task automatic phase(input bit is_phi1, input int n14);
        real tq3 = 4.0 * T14, tend = n14 * T14, t_a, t_late;
        phi1 = is_phi1; q3 = 1'b1;
        if (is_phi1) begin
            t_a = 30.0 + (rnd() % 220);
            fork
                begin #(t_a);
                    if (cyc % 97 == 5)       begin a = 16'hC029; rw_n = (cyc % 194 == 5); m2sel_n = 1'b0; end
                    else if (cyc % 97 == 6)  begin a = 16'hC029; rw_n = 1'b0; m2sel_n = 1'b0; end
                    else begin
                        a = (rnd() % 4 == 0) ? 16'h2000 + (rnd() % 16'h8000) : rnd();
                        rw_n = rnd(); m2sel_n = (rnd() % 4 == 0);
                    end
                end
                begin #(tq3); q3 = 1'b0; end
                begin #(40.0 + (rnd() % 300)); mb20 = (rnd() % 3 == 0); #(140.0); mb20 = 1'b0; end
            join_none
            #(tend);
        end else begin
            fork
                begin #(tq3); q3 = 1'b0; end
                begin #(60.0 + (rnd() % 150)); d = rnd(); end
                // sometimes the address, R/W or /M2SEL moves after the address sample
                begin if (rnd() % 23 == 0) begin #(20.0 + (rnd() % 200));
                          case (rnd() % 3) 0: a = a ^ 16'h0101; 1: rw_n = 1'b0; default: m2sel_n = 1'b0; endcase end end
            join_none
            #(tend);
        end
    endtask

    initial begin
        if (!$value$plusargs("seed=%d", seed)) seed = 1;
        void'($value$plusargs("gs=%d", sw_gs));
        void'($value$plusargs("cycles=%d", ncyc));
        lfsr = 32'h9E3779B9 ^ seed; repeat (8) void'(rnd());
        #(seed * 3.7);
        for (cyc = 0; cyc < ncyc; cyc++) begin
            if (cyc % 4001 == 4000) begin @(posedge clk); slotcap_clr = 1'b1; @(posedge clk); slotcap_clr = 1'b0; end
            phase(1'b1, 7);
            phase(1'b0, (cyc % 65 == 64) ? 9 : 7);
        end
        $display("FINAL cycles=%0d clocks=%0d p0_mism=%0d p1_mism=%0d  addr-differs-clocks=%0d (stale-at-use=%0d)  gs_detected=%0d",
                 ncyc, nclk, mism0, mism1, ndiff, nstale, i_old.sw_gs);
        if (mism0 == 0 && mism1 == 0 && nstale == 0 && ndiff > ncyc/2 && ndiff <= ncyc + 8) $display("ADDR STAGE RESULT: PASS");
        else $display("ADDR STAGE RESULT: FAIL");
        $finish;
    end

    // ---- three samplers
    a2bus_if i_old (), i_p0 (), i_p1 ();
    wire [199:0] o_old, o_p0, o_p1;
`define BUS_INST(MOD, PARAMS, NAME, IFC, O) \
    MOD PARAMS NAME ( \
        .clk_logic_i(clk), .clk_pixel_i(clk), .system_reset_n_i(1'b1), .device_reset_n_i(rst_n), \
        .a2_phi1_i(phi1), .a2_q3_i(q3), .a2_7M_i(c7m), .sw_gs_i(sw_gs), \
        .gs_status_o(O[7:0]), .sync_lock_o(O[8]), .a2bus_if(IFC), \
        .a2_a_i(a), .a2_d_i(d), .a2_rw_n_i(rw_n), \
        .a2_inh_n(1'b1), .a2_rdy_n(1'b1), .a2_dma_n(1'b1), .a2_nmi_n(1'b1), .a2_reset_n(1'b1), \
        .a2_mb20(mb20), .a2_sync_n(1'b1), .a2_m2sel_n(m2sel_n), \
        .a2_res_out_n(O[9]), .a2_int_out_n(O[10]), .a2_int_in_n(1'b1), .a2_dma_out_n(O[11]), .a2_dma_in_n(1'b1), \
        .irq_n_i(1'b1), .reset_hold_i(1'b0), .sleep_o(O[12]), \
        .slotcap_clr_i(slotcap_clr), .m2b0_mode_i(1'b0), .m2b0_count_i(6'd0), \
        .cycle_stamp_o(O[28:13]), .dbg_wr_nosel_cnt_o(O[52:29]), .dbg_wr_late_cnt_o(O[76:53]), \
        .dbg_wr_nosel_b1_cnt_o(O[100:77]), .dbg_rw_late_cnt_o(O[124:101]), .dbg_addr_moved_cnt_o(O[148:125]), \
        .cyc_evt_o(O[149]), .cyc_addr_o(O[165:150]), .cyc_wr_o(O[166]), .cyc_m2sel_n_a_o(O[167]), \
        .cyc_m2sel_n_d_o(O[168]), .cyc_m2b0_q_o(O[169]), .cyc_m2b0_d_o(O[170]), .cyc_data_o(O[178:171]), \
        .dbg_raw_at_data_o(O[180:179]) ); \
    assign O[199:181] = '0;
    logic rst_n = 1'b0;
    initial begin repeat (4) @(posedge clk); rst_n = 1'b1; end
    `BUS_INST(apple_bus_old, #(.M2B0_PHASE_SAMPLE(0), .M2B0_COUNT(12)), u_old, i_old, o_old)
    `BUS_INST(apple_bus, #(.M2B0_PHASE_SAMPLE(0), .M2B0_COUNT(12), .ADDR_FABRIC_STAGE(0)), u_p0, i_p0, o_p0)
    `BUS_INST(apple_bus, #(.M2B0_PHASE_SAMPLE(0), .M2B0_COUNT(12), .ADDR_FABRIC_STAGE(1)), u_p1, i_p1, o_p1)

    // everything on the interface except addr / rw_n / m2sel_n
    function automatic logic [63:0] rest(input logic phi0, phi0p, phi0n, phi1_, phi1p, phi1n, q, qp, qn, m7, m7p, m7n, m14p,
                                         input logic [7:0] data, input logic dstb, gs, ext, m2b0);
        return {phi0, phi0p, phi0n, phi1_, phi1p, phi1n, q, qp, qn, m7, m7p, m7n, m14p, data, dstb, gs, ext, m2b0};
    endfunction
`define REST(I) rest(I.phi0, I.phi0_posedge, I.phi0_negedge, I.phi1, I.phi1_posedge, I.phi1_negedge, I.clk_q3, \
                     I.clk_q3_posedge, I.clk_q3_negedge, I.clk_7M, I.clk_7M_posedge, I.clk_7M_negedge, I.clk_14M_posedge, \
                     I.data, I.data_in_strobe, I.sw_gs, I.extended_cycle, I.m2b0)

    int nclk = 0, mism0 = 0, mism1 = 0, ndiff = 0, nstale = 0;
    logic [15:0] old_a_d; logic old_rw_d, old_m2_raw_d; logic seen = 1'b0;
    always @(posedge clk) begin
        nclk++;
        old_a_d <= i_old.addr; old_rw_d <= i_old.rw_n; old_m2_raw_d <= u_old.m2sel_n_r;
        seen <= rst_n && (seen || i_old.phi0_negedge);        // compare once every register has loaded
        if (seen && nclk > 400) begin
            // parameter 0: identical
            if (o_p0 !== o_old || `REST(i_p0) !== `REST(i_old) ||
                {i_p0.addr, i_p0.rw_n, i_p0.m2sel_n} !== {i_old.addr, i_old.rw_n, i_old.m2sel_n}) begin
                mism0++; if (mism0 <= 5) $display("MISMATCH p0 at %0t", $time);
            end
            // parameter 1: the three one clock later, everything else identical
            if (o_p1 !== o_old || `REST(i_p1) !== `REST(i_old) ||
                i_p1.addr !== old_a_d || i_p1.rw_n !== old_rw_d ||
                i_p1.m2sel_n !== (i_p1.sw_gs ? old_m2_raw_d : 1'b0)) begin
                mism1++; if (mism1 <= 5) $display("MISMATCH p1 at %0t  o %0d rest %0d addr %h/%h", $time, o_p1 !== o_old, `REST(i_p1) !== `REST(i_old), i_p1.addr, old_a_d);
            end
            // where the two views differ, and whether a consumer could be looking
            if ({i_p1.addr, i_p1.rw_n, i_p1.m2sel_n} !== {i_old.addr, i_old.rw_n, i_old.m2sel_n}) begin
                ndiff++;
                if (i_old.phi0 || i_old.phi0_posedge || i_old.phi0_negedge || i_old.phi1_posedge || i_old.phi1_negedge ||
                    i_old.data_in_strobe) begin
                    nstale++; if (nstale <= 5) $display("STALE AT USE at %0t", $time);
                end
            end
        end
    end
endmodule
