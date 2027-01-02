// Lockstep check for hyperram_ctrl's SHORT_ENABLES.
//
// Three controllers run side by side on the same user requests and the same
// device response:
//   u_old  hyperram_ctrl_old   the controller from a git revision (run.sh)
//   u_z    hyperram_ctrl       working tree, SHORT_ENABLES = 0
//   u_n    hyperram_ctrl       working tree, SHORT_ENABLES = 1
// Every user-side output and every PHY-side drive signal is compared on
// every clk_mem cycle. The device is not a HyperRAM model: it is a random
// responder (RWDS level during the command, a strobe train that starts at a
// random cycle or never, random data), so the latency sample goes both
// ways, the 2x fallback and the read timeout fire, and calibration fails.
// That is the point: the three must agree on any input, not only on a
// well-behaved device. The vendor-model benches are boards/a2p25/tests.
`timescale 1ns/1ps
module tb_short_enables_equiv;
    parameter PROTOCOL   = 0;
    parameter CAL_ENABLE = 1;
    parameter HS_RETIME  = 0;
    parameter WBUF_WORDS = 16;
    parameter NCYC       = 3_000_000;

    logic clk_mem = 0, clk = 0;
    always #4.63 clk_mem = ~clk_mem;
    always @(posedge clk_mem) clk <= ~clk;       // 54 MHz, edges aligned to clk_mem
    logic rst_n = 0;

    // shared device response (read by the PHY stub)
    logic [7:0] g_dq_r = 0, g_dq_f = 0;
    logic       g_rwds_r = 0, g_rwds_f = 0;

    // user side
    logic        req = 0, we = 0, wbuf_we = 0, recal = 0, cfg_wr = 0;
    logic [20:0] addr = 0;
    logic [4:0]  len = 1;
    logic [31:0] wdata = 0, wbuf_data = 0;
    logic [3:0]  wbe = 0, wbuf_idx = 0, wbuf_be = 0;
    logic [15:0] cfg_cr0 = 16'h8F1F;

`define PORTS(P) \
        .clk(clk), .clk_mem(clk_mem), .clk_mem_90(1'b0), .clk_cap(clk_mem), .rst_n(rst_n), \
        .ready(P``ready), .init_done(P``init_done), .req(req), .we(we), .addr(addr), .len(len), \
        .wdata(wdata), .wbe(wbe), .wbuf_we(wbuf_we), .wbuf_idx(wbuf_idx), .wbuf_data(wbuf_data), \
        .wbuf_be(wbuf_be), .rvalid(P``rvalid), .rdata(P``rdata), .done(P``done), .rd_err(P``rd_err), \
        .xfer_lat2x(P``lat2x), .recal(recal), .cfg_cr0(cfg_cr0), .cfg_cr0_write(cfg_wr), \
        .cr0_active(P``cr0), .dly_force(1'b0), .dly_force_code(8'd0), .dly_code(P``dly), \
        .cal_tap(P``tap), .cal_map(P``map), .cal_ok(P``cal_ok), .rd_arrival(P``arr), \
        .stat_xfers(P``sx), .stat_lat2x(P``s2), .stat_rd_timeouts(P``st), .stat_lat_mismatch(P``sm), \
        .proto_xccela(P``px), .dev_id(P``id), .det_fail(P``df), \
        .hr_ck(), .hr_cs_n(), .hr_rwds(), .hr_dq()
`define DECL(P) \
    wire P``ready, P``init_done, P``rvalid, P``done, P``rd_err, P``lat2x, P``cal_ok, P``px, P``df; \
    wire [31:0] P``rdata, P``map, P``sx, P``s2, P``st, P``sm; \
    wire [15:0] P``cr0, P``id; wire [7:0] P``dly, P``tap; wire [4:0] P``arr;
`define VEC(P, U) {P``ready, P``init_done, P``rvalid, P``done, P``rd_err, P``lat2x, P``cal_ok, P``px, P``df, \
        P``rdata, P``map, P``sx, P``s2, P``st, P``sm, P``cr0, P``id, P``dly, P``tap, P``arr, \
        U.p_cs_n, U.p_ck_en, U.p_dq_oe, U.p_dq_r, U.p_dq_f, U.p_rwds_oe, U.p_rwds_r, U.p_rwds_f}

    `DECL(o_) `DECL(z_) `DECL(n_)
    hyperram_ctrl_old #(.PROTOCOL(PROTOCOL), .CAL_ENABLE(CAL_ENABLE), .HS_RETIME(HS_RETIME),
                        .WBUF_WORDS(WBUF_WORDS)) u_old (`PORTS(o_));
    hyperram_ctrl #(.PROTOCOL(PROTOCOL), .CAL_ENABLE(CAL_ENABLE), .HS_RETIME(HS_RETIME),
                    .WBUF_WORDS(WBUF_WORDS), .SHORT_ENABLES(0)) u_z (`PORTS(z_));
    hyperram_ctrl #(.PROTOCOL(PROTOCOL), .CAL_ENABLE(CAL_ENABLE), .HS_RETIME(HS_RETIME),
                    .WBUF_WORDS(WBUF_WORDS), .SHORT_ENABLES(1)) u_n (`PORTS(n_));

    // ---- device responder (follows the old controller's CS#) ----
    int unsigned t = 0, tail = 0, d_start = 0, hi_len = 0;
    bit lat_hi, never, mode_b, started;
    logic cs_q = 1;
    always @(posedge clk_mem) begin
        cs_q <= u_old.p_cs_n;
        if (cs_q && !u_old.p_cs_n) begin
            t       <= 0;
            lat_hi  <= $urandom_range(0, 1);
            never   <= ($urandom_range(0, 15) == 0);
            mode_b  <= $urandom_range(0, 1);
            d_start <= $urandom_range(6, 44);
            hi_len  <= $urandom_range(3, 16);
            started <= 0;
            tail    <= 14;
        end else begin
            t <= t + 1;
        end
        if (!u_old.p_cs_n || tail != 0) begin
            if (u_old.p_cs_n && tail != 0) tail <= tail - 1;
            g_dq_r <= 8'($urandom);
            g_dq_f <= 8'($urandom);
            if (t < d_start || never) begin
                g_rwds_r <= lat_hi && (t < hi_len);
                g_rwds_f <= lat_hi && (t < hi_len);
            end else begin
                bit gap;
                gap = ($urandom_range(0, 11) == 0);
                started  <= 1;
                g_rwds_r <= mode_b ? (started && !gap) : !gap;
                g_rwds_f <= mode_b ? !gap : 1'b0;
            end
        end else begin
            g_rwds_r <= 0; g_rwds_f <= 0;
        end
    end

    // ---- user requests ----
    int unsigned idle_n = 0, load_i = 0;
    bit busy = 0, loading = 0;
    always @(posedge clk) begin
        req <= 0; wbuf_we <= 0; recal <= 0; cfg_wr <= 0;
        if (!rst_n) begin
            busy <= 0; loading <= 0;
        end else if (busy) begin
            if (o_done) begin busy <= 0; idle_n <= $urandom_range(0, 6); end
        end else if (o_ready && !req) begin
            if (idle_n != 0) idle_n <= idle_n - 1;
            else if (loading) begin
                if (load_i < len) begin
                    wbuf_we <= 1; wbuf_idx <= 4'(load_i); wbuf_data <= $urandom; wbuf_be <= 4'($urandom);
                    load_i  <= load_i + 1;
                end else begin
                    req <= 1; busy <= 1; loading <= 0;
                end
            end else begin
                int unsigned k;
                k = $urandom_range(0, 399);
                if (k == 0)      recal  <= 1;
                else if (k == 1) begin cfg_cr0 <= {8'h8F, 4'($urandom_range(0, 2)), 1'($urandom), 3'b111}; cfg_wr <= 1; end
                else begin
                    we    <= $urandom_range(0, 2) == 0;
                    addr  <= 21'($urandom);
                    len   <= 5'($urandom_range(1, WBUF_WORDS));
                    wdata <= $urandom; wbe <= 4'($urandom);
                    load_i <= 1; loading <= 1;
                end
            end
        end
    end

    // ---- compare ----
    longint unsigned cyc = 0, mism_z = 0, mism_n = 0, c_done = 0, c_rv = 0, c_err = 0, c_2x = 0;
    always @(negedge clk_mem) begin
        cyc <= cyc + 1;
        if (cyc == 20) rst_n <= 1;
        // a reset in the middle of the run, mid-transaction
        if (cyc == NCYC / 2)      rst_n <= 0;
        if (cyc == NCYC / 2 + 40) rst_n <= 1;
        if (`VEC(o_, u_old) !== `VEC(z_, u_z)) begin
            if (mism_z < 5) $display("MISMATCH old/ST0 at cyc %0d", cyc);
            mism_z <= mism_z + 1;
        end
        if (`VEC(o_, u_old) !== `VEC(n_, u_n)) begin
            if (mism_n < 5) $display("MISMATCH old/ST1 at cyc %0d", cyc);
            mism_n <= mism_n + 1;
        end
        if (cyc == NCYC) begin
            $display("FINAL proto=%0d cal=%0d rt=%0d cycles=%0d xfers=%0d done=%0d rvalid=%0d rd_err=%0d lat2x_done=%0d stat_lat2x=%0d timeouts=%0d lat_mismatch=%0d mism_st0=%0d mism_st1=%0d",
                     PROTOCOL, CAL_ENABLE, HS_RETIME, cyc, o_sx, c_done, c_rv, c_err, c_2x, o_s2, o_st, o_sm, mism_z, mism_n);
            if (mism_z == 0 && mism_n == 0 && c_done > 5000 && c_rv > 20000 && c_err > 100 && c_2x > 100 && c_done > c_2x + 100)
                $display("SHORT ENABLES EQUIV RESULT: PASS");
            else
                $display("SHORT ENABLES EQUIV RESULT: FAIL");
            $finish;
        end
    end
    always @(posedge clk) begin
        if (o_done)             c_done <= c_done + 1;
        if (o_rvalid)           c_rv   <= c_rv + 1;
        if (o_done && o_rd_err) c_err  <= c_err + 1;
        if (o_done && o_lat2x)  c_2x   <= c_2x + 1;
    end
endmodule
