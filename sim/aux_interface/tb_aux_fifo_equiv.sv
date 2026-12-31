// Lockstep check for aux_interface's FIFO_IN_BSRAM.
//
// Three interfaces run side by side on the same inputs:
//   u_old  aux_interface_old   the file from a git revision (run.sh)
//   u_ff   aux_interface       working tree, FIFO_IN_BSRAM = 0
//   u_ram  aux_interface       working tree, FIFO_IN_BSRAM = 1 (dpb_behav.sv)
// and every output is compared on every clock.
//
// Stimulus: messages of 1..20 bytes pushed into the TX FIFO (back to back or
// with gaps; mostly when idle, sometimes at any moment, sometimes into a
// full FIFO), and a sink that answers on aux_in with a Manchester reply
// after a random delay: prompt, after the reply timeout (a late reply that
// is still arriving while the next request is pushed and sent), truncated,
// or never; plus line noise. RX_GATED = 1 drives rx_rd_en as aux_channel
// does (!busy && !rx_empty); 0 pops at random, which FIFO_IN_BSRAM does not
// claim to support and is reported, not required. ABORTS = 1 adds abort
// pulses (aux_channel ties abort low).
`timescale 1ns/1ps
module tb_aux_fifo_equiv;
    parameter RX_GATED = 1;
    parameter ABORTS   = 0;
    parameter NCYC     = 40_000_000;
    localparam HB = 25;                       // clocks per half-bit at 50 MHz

    logic clk = 0;
    always #10 clk = ~clk;

    logic       aux_in = 0, tx_wr_en = 0, abort = 0;
    logic [7:0] tx_data = 0;
    wire        rx_rd_en;

`define AIF(NAME, MOD, EXTRA) \
    wire NAME``_out, NAME``_tri, NAME``_full, NAME``_empty, NAME``_busy, NAME``_to; \
    wire [7:0] NAME``_rxd; wire [5:0] NAME``_st; wire [15:0] NAME``_dbg; \
    MOD #(.REPLY_TIMEOUT_TICKS(16'd399), .MGMT_DIV_LOG2(1) EXTRA) u_``NAME ( \
        .clk(clk), .debug_pmod(NAME``_dbg), .aux_in(aux_in), .aux_out(NAME``_out), .aux_tri(NAME``_tri), \
        .tx_wr_en(tx_wr_en), .tx_data(tx_data), .tx_full(NAME``_full), \
        .rx_rd_en(rx_rd_en), .rx_data(NAME``_rxd), .rx_empty(NAME``_empty), \
        .busy(NAME``_busy), .abort(abort), .timeout(NAME``_to), .debug_state(NAME``_st));
`define VEC(NAME) {NAME``_out, NAME``_tri, NAME``_full, NAME``_empty, NAME``_busy, NAME``_to, NAME``_rxd, NAME``_st, NAME``_dbg}
    `AIF(old, aux_interface_old, )
`define P_FF  , .FIFO_IN_BSRAM(0)
`define P_RAM , .FIFO_IN_BSRAM(1)
    `AIF(ff,  aux_interface, `P_FF)
    `AIF(ram, aux_interface, `P_RAM)

    logic rnd_pop = 0;
    assign rx_rd_en = (RX_GATED != 0) ? (!old_busy && !old_empty) : rnd_pop;

    // ---- TX side: messages ----
    int unsigned m_left = 0, m_wait = 0;
    bit m_gaps;
    always @(posedge clk) begin
        tx_wr_en <= 0;
        rnd_pop  <= ($urandom_range(0, 40) == 0);
        abort    <= (ABORTS != 0) && ($urandom_range(0, 200000) == 0);
        if (m_left != 0) begin
            if (!m_gaps || $urandom_range(0, 2) == 0) begin
                tx_wr_en <= 1; tx_data <= 8'($urandom); m_left <= m_left - 1;
            end
        end else if (m_wait != 0) begin
            m_wait <= m_wait - 1;
        end else if (!old_busy || $urandom_range(0, 19999) == 0) begin
            m_left <= ($urandom_range(0, 30) == 0) ? 40 : $urandom_range(1, 20);
            m_gaps <= $urandom_range(0, 3) == 0;
            // usually the next request follows at once; sometimes after a while
            m_wait <= ($urandom_range(0, 2) == 0) ? $urandom_range(1, 30000) : $urandom_range(0, 40);
        end
    end

    // ---- sink: reply as half-bits on aux_in ----
    bit        hb_q [$];
    int unsigned hb_cnt = 0, r_delay = 0;
    bit        r_armed = 0, tri_q = 1, noise = 0;
    task automatic queue_reply();
        int unsigned n, k; bit [7:0] b;
        for (k = 0; k < 12; k++) begin hb_q.push_back(0); hb_q.push_back(1); end       // sync
        repeat (4) hb_q.push_back(1);
        repeat (4) hb_q.push_back(0);                                                 // start
        n = $urandom_range(1, 18);
        for (k = 0; k < n; k++) begin
            b = 8'($urandom);
            for (int i = 7; i >= 0; i--) begin hb_q.push_back(b[i]); hb_q.push_back(!b[i]); end
        end
        if ($urandom_range(0, 9) != 0) begin                                          // stop (or truncated)
            repeat (4) hb_q.push_back(1);
            repeat (4) hb_q.push_back(0);
        end
    endtask
    always @(posedge clk) begin
        tri_q <= old_tri;
        if (!tri_q && old_tri) begin              // the source released the line
            int unsigned k;
            k = $urandom_range(0, 9);
            r_armed <= (k != 0);                  // 1 in 10: no reply
            // prompt, or after the 400-tick (200 us) reply timeout
            r_delay <= (k <= 6) ? $urandom_range(20, 4000) : $urandom_range(9000, 16000);
            noise   <= ($urandom_range(0, 5) == 0);
        end
        if (r_armed) begin
            if (r_delay != 0) r_delay <= r_delay - 1;
            else begin r_armed <= 0; queue_reply(); end
        end
        if (hb_q.size() != 0) begin
            if (hb_cnt == 0) begin aux_in <= hb_q.pop_front(); hb_cnt <= HB - 1; end
            else hb_cnt <= hb_cnt - 1;
        end else begin
            hb_cnt <= 0;
            aux_in <= noise ? ($urandom_range(0, 30) == 0 ? !aux_in : aux_in) : 1'b0;
        end
    end

    // ---- compare ----
    longint unsigned cyc = 0, mm_ff = 0, mm_ram = 0;
    longint unsigned c_push = 0, c_tpop = 0, c_rpush = 0, c_rpop = 0, c_to = 0, c_late = 0,
                     c_ahold = 0, c_bhold = 0, c_full = 0, c_viol = 0;
    always @(negedge clk) begin
        cyc <= cyc + 1;
        if (`VEC(old) !== `VEC(ff))  begin if (mm_ff  < 5) $display("MISMATCH old/ff at %0d", cyc);  mm_ff  <= mm_ff + 1;  end
        if (`VEC(old) !== `VEC(ram)) begin if (mm_ram < 5) $display("MISMATCH old/ram at %0d: old rxd=%h ram rxd=%h out %b %b", cyc, old_rxd, ram_rxd, old_out, ram_out); mm_ram <= mm_ram + 1; end
        if (u_ram.tx_push) c_push  <= c_push + 1;
        if (u_ram.tx_pop)  c_tpop  <= c_tpop + 1;
        if (u_ram.rx_push) c_rpush <= c_rpush + 1;
        if (u_ram.rx_pop)  c_rpop  <= c_rpop + 1;
        if (old_to)        c_to    <= c_to + 1;
        if (u_ram.rx_push && u_ram.tx_state != 3'b110) c_late <= c_late + 1;
        if (u_ram.g_fifo_ram.a_hold_v) c_ahold <= c_ahold + 1;
        if (u_ram.g_fifo_ram.b_hold_v) c_bhold <= c_bhold + 1;
        if (tx_wr_en && old_full) c_full <= c_full + 1;
        if (rx_rd_en && old_busy) c_viol <= c_viol + 1;
        if (cyc == NCYC) begin
            $display("FINAL gated=%0d aborts=%0d tx_push=%0d tx_pop=%0d rx_push=%0d rx_pop=%0d timeouts=%0d late_rx=%0d a_hold=%0d b_hold=%0d push_when_full=%0d rd_while_busy=%0d mism_ff=%0d mism_ram=%0d",
                     RX_GATED, ABORTS, c_push, c_tpop, c_rpush, c_rpop, c_to, c_late, c_ahold, c_bhold, c_full, c_viol, mm_ff, mm_ram);
            if (mm_ff == 0 && mm_ram == 0 && c_tpop > 20000 && c_rpop > 4000 && c_to > 300 && c_late > 200 && c_bhold > 50)
                $display("AUX FIFO EQUIV RESULT: PASS");
            else
                $display("AUX FIFO EQUIV RESULT: FAIL");
            $finish;
        end
    end
endmodule
