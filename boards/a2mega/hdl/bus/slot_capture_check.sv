// slot_capture_check - cross-check the accelerator's socket writes against the slot capture.
//
// Both ends live in this FPGA: the accelerator (clk_gs) puts a posted write (a shadowed
// bank-00/01 store the FPI forwards into E0/E1) or a direct E0/E1 write on the IIgs socket,
// the FPI drives it on the slot bus as a Mega II cycle, and apple_bus / apple_memory
// (clk_logic) capture it into the video shadow.  Every socket write the capture should see
// (banks 00/01 posted, E0/E1 direct; $0400-$0BFF or $2000-$9FFF) is queued here at its PHI2
// fall and compared, in order, with the slot writes apple_memory decodes:
//   MATCH          same address, same E1 side, same data
//   DATA_MISMATCH  same address and side, other data (a stale data sample stores the previous bus byte)
//   BANK_MISMATCH  same address, the other side: posted to bank 01/E1, captured as not-E1 (M2B0 read 0 - the
//                  capture then DROPS a $6000-$9FFF byte, which is the dashes' shape), or the reverse
//   MISS           the head was never captured: a capture for a later write arrived (up to 4 heads popped
//                  per capture), or the head is older than TIMEOUT_CLKS with no capture at all (MISS_TO)
//   EXTRA          a capture with nothing queued (a write the socket did not issue, or a queue desync)
// The first MISS after a clear freezes apple_bus's raw-pin timeline (tl_trig_o) and holds its
// record: the lost write {E1, addr, data} and what the capture had decoded at that moment.
// 2026-11-29, the GS/OS desktop dashes: 11 posted 0xDD writes of ~76000 lost in one launcher
// transition with every slot-side counter clean - this names the lost cycle.
module slot_capture_check #(
    parameter int TIMEOUT_CLKS = 432          // 8 us at 54 MHz: no capture for that long = the head is lost
) (
    // socket side (clk_gs)
    input  wire        clk_gs,
    input  wire        rst_gs_n,
    input  wire        sock_wr_evt_i,        // one clk: a write cycle ended on the socket
    input  wire        sock_wr_pw_i,         // it was the broker's posted write (else a direct write)
    input  wire [23:0] sock_wr_addr_i,
    input  wire [7:0]  sock_wr_data_i,
    input  wire [2:0]  sock_wr_prev_i,        // {class[1:0], bank0} of the socket cycle before it (gs_accel)
    // capture side (clk_logic)
    input  wire        clk,
    input  wire        rst_n,
    input  wire        clr_i,                // window-58 clear: counters, records, trigger
    input  wire        cap_evt_i,            // one clk: apple_memory decoded a slot write in range
    input  wire        cap_e1_i,
    input  wire [15:0] cap_addr_i,
    input  wire [7:0]  cap_data_i,
    input  wire        cap_rw_n_i,           // the capture's latched R/W, /M2SEL, M2B0 at that moment (for the record)
    input  wire        cap_m2sel_n_i,
    input  wire        cap_m2b0_i,
    input  wire [15:0] stamp_i,              // apple_bus's PH1-rise counter: the records' time stamp
    output reg  [23:0] match_cnt_o,
    output reg  [23:0] miss_cnt_o,
    output reg  [23:0] miss_to_cnt_o,
    output reg  [23:0] dmism_cnt_o,
    output reg  [23:0] bmism_e1_cnt_o,       // BANK_MISMATCH posted 01/E1, captured not-E1 (M2B0 read 0: the dashes' shape)
    output reg  [23:0] bmism_e0_cnt_o,       // BANK_MISMATCH posted 00/E0, captured E1 (M2B0 read 1 on a ridge)
    // the first 8 faults (MISS, MISS_TO, either BANK_MISMATCH) after a clear, 64 bits each:
    // {cap flags {valid, e1, rw_n, m2sel_n, m2b0, 000}, cap data, stamp[15:0], lost flags {valid, kind[1:0], posted e1,
    //  captured e1, 000}, lost data, lost addr}; kind 0 MISS, 1 MISS_TO (no capture: cap bytes 0), 2 BANK E1->E0, 3 BANK E0->E1
    output reg  [511:0] fault_rec_o,
    output reg  [3:0]   fault_n_o,           // records held (0-8)
    output reg  [15:0]  first_match_stamp_o, // the stamp of the first MATCH after a clear (0xFFFF = none yet)
    output reg  [63:0]  match_prev_o,        // MATCHes by the predecessor's class, 16 bits each: {posted, sync write, sync read, park}
    output reg  [23:0] extra_cnt_o,
    output reg  [31:0] dmism_rec_o,          // last DATA_MISMATCH: {captured data, posted data, addr}
    output reg  [31:0] extra_rec_o,          // last EXTRA: {flags, data, addr}
    output reg         tl_trig_o,            // one clk at the first MISS after a clear
    output wire [3:0]  fifo_level_o
);
    // ---- socket -> capture: a 16-deep async FIFO (gray pointers, two-flop synchronisers)
    localparam int W = 3 + 1 + 1 + 16 + 8;   // {prev, posted, e1 side, addr, data}
    wire        in_range_w = (sock_wr_addr_i[15:10] inside {6'b000001, 6'b000010}) ||      // $0400-$0BFF
                             (sock_wr_addr_i[15:13] inside {3'b001, 3'b010, 3'b011, 3'b100}); // $2000-$9FFF
    wire        bank01_w   = sock_wr_addr_i[23:17] == 7'h00;    // banks 00/01
    wire        banke_w    = sock_wr_addr_i[23:17] == 7'h70;    // banks E0/E1
    wire        push_w     = sock_wr_evt_i && in_range_w && ((sock_wr_pw_i && bank01_w) || (!sock_wr_pw_i && banke_w));
    wire [W-1:0] push_d_w  = {sock_wr_prev_i, sock_wr_pw_i, sock_wr_addr_i[16], sock_wr_addr_i[15:0], sock_wr_data_i};

    reg [W-1:0] mem [0:15];
    reg [4:0]   wptr_g = 5'd0, wptr_b = 5'd0;              // gray / binary write pointers (clk_gs)
    reg [4:0]   rptr_g = 5'd0, rptr_b = 5'd0;              // (clk)
    reg [4:0]   wptr_g_s0 = 5'd0, wptr_g_s1 = 5'd0;        // write pointer into clk
    reg [4:0]   rptr_g_s0 = 5'd0, rptr_g_s1 = 5'd0;        // read pointer into clk_gs
    function automatic [4:0] bin2gray(input [4:0] b); bin2gray = b ^ (b >> 1); endfunction
    function automatic [4:0] gray2bin(input [4:0] g); gray2bin = g ^ (g >> 1) ^ (g >> 2) ^ (g >> 3) ^ (g >> 4); endfunction
    wire [4:0] rptr_b_gs_w = gray2bin(rptr_g_s1);
    wire       full_w      = (wptr_b[3:0] == rptr_b_gs_w[3:0]) && (wptr_b[4] != rptr_b_gs_w[4]);
    // the push decision is registered (the address decode + the full compare fed 16 x 29 write enables in one clk)
    reg          push_q = 1'b0;
    reg [W-1:0]  push_d_q = '0;
    always @(posedge clk_gs or negedge rst_gs_n) begin
        if (!rst_gs_n) begin
            wptr_b <= 5'd0; wptr_g <= 5'd0; rptr_g_s0 <= 5'd0; rptr_g_s1 <= 5'd0; push_q <= 1'b0; push_d_q <= '0;
        end else begin
            rptr_g_s0 <= rptr_g; rptr_g_s1 <= rptr_g_s0;
            push_q   <= push_w && !full_w;
            push_d_q <= push_d_w;
            if (push_q) begin
                mem[wptr_b[3:0]] <= push_d_q;
                wptr_b <= wptr_b + 5'd1;
                wptr_g <= bin2gray(wptr_b + 5'd1);
            end
        end
    end
    wire [4:0] wptr_b_lg_w = gray2bin(wptr_g_s1);
    wire       empty_w     = (wptr_b_lg_w == rptr_b);
    wire [3:0] level_w     = wptr_b_lg_w[3:0] - rptr_b[3:0];
    assign fifo_level_o = level_w;
    wire [W-1:0] head_w    = mem[rptr_b[3:0]];
    wire [2:0]   head_prev_w = head_w[W-1:W-3];
    wire         head_pw_w = head_w[W-4];
    wire         head_e1_w = head_w[W-5];
    wire [15:0]  head_a_w  = head_w[23:8];
    wire [7:0]   head_d_w  = head_w[7:0];

    // ---- the matcher (clk)
    reg        pend_r;                 // a capture waits to be matched
    reg        pend_e1_r;
    reg [15:0] pend_a_r;
    reg [7:0]  pend_d_r;
    reg [2:0]  pend_flags_r;           // {rw_n, m2sel_n, m2b0} as decoded
    reg [2:0]  pops_r;                 // heads popped for this capture
    reg [9:0]  age_r;                  // clks since the last pop or capture while the FIFO is not empty
    reg        pop_r;
    wire head_same_w = !empty_w && (head_a_w == pend_a_r) && (head_e1_w == pend_e1_r);
    wire head_bank_w = !empty_w && (head_a_w == pend_a_r) && (head_e1_w != pend_e1_r);
    // one fault record: {cap flags, cap data, stamp, lost flags, lost data, lost addr}
    reg         rec_we_q = 1'b0;          // the record write, a clk after the decision
    reg [2:0]   rec_idx_q = 3'd0;
    reg [63:0]  rec_d_q = '0;
    reg [3:0]   mp_inc_q = 4'd0;          // one-hot: the MATCH's predecessor class, a clk after
    function automatic [63:0] rec(input [1:0] kind, input has_cap);
        rec = {has_cap, pend_e1_r & has_cap, pend_flags_r & {3{has_cap}}, 3'b0, pend_d_r & {8{has_cap}}, stamp_i,
               1'b1, kind, head_e1_w, pend_e1_r & has_cap, head_prev_w, head_d_w, head_a_w};
    endfunction
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rptr_b <= 5'd0; rptr_g <= 5'd0; wptr_g_s0 <= 5'd0; wptr_g_s1 <= 5'd0;
            pend_r <= 1'b0; pops_r <= 3'd0; age_r <= 10'd0; pop_r <= 1'b0; tl_trig_o <= 1'b0;
            pend_e1_r <= 1'b0; pend_a_r <= '0; pend_d_r <= '0; pend_flags_r <= '0;
            match_cnt_o <= '0; miss_cnt_o <= '0; miss_to_cnt_o <= '0; dmism_cnt_o <= '0; extra_cnt_o <= '0;
            bmism_e1_cnt_o <= '0; bmism_e0_cnt_o <= '0; dmism_rec_o <= '0; extra_rec_o <= '0;
            fault_rec_o <= '0; fault_n_o <= 4'd0; first_match_stamp_o <= 16'hFFFF; match_prev_o <= '0;
        end else begin
            wptr_g_s0 <= wptr_g; wptr_g_s1 <= wptr_g_s0;
            pop_r <= 1'b0; tl_trig_o <= 1'b0; rec_we_q <= 1'b0; mp_inc_q <= 4'd0;
            if (pop_r) begin rptr_b <= rptr_b + 5'd1; rptr_g <= bin2gray(rptr_b + 5'd1); end
            if (rec_we_q) fault_rec_o[64*rec_idx_q +: 64] <= rec_d_q;
            if (mp_inc_q[0]) match_prev_o[15:0]  <= match_prev_o[15:0]  + 16'd1;
            if (mp_inc_q[1]) match_prev_o[31:16] <= match_prev_o[31:16] + 16'd1;
            if (mp_inc_q[2]) match_prev_o[47:32] <= match_prev_o[47:32] + 16'd1;
            if (mp_inc_q[3]) match_prev_o[63:48] <= match_prev_o[63:48] + 16'd1;
            if (clr_i) begin
                match_cnt_o <= '0; miss_cnt_o <= '0; miss_to_cnt_o <= '0; dmism_cnt_o <= '0; extra_cnt_o <= '0;
                bmism_e1_cnt_o <= '0; bmism_e0_cnt_o <= '0; dmism_rec_o <= '0; extra_rec_o <= '0;
                fault_rec_o <= '0; fault_n_o <= 4'd0; first_match_stamp_o <= 16'hFFFF; match_prev_o <= '0;
            end
            // a new capture: latch it (one at a time; a second one while pending is counted EXTRA)
            if (cap_evt_i) begin
                if (pend_r) begin
                    extra_cnt_o <= extra_cnt_o + 24'd1;
                    extra_rec_o <= {5'b10000, cap_rw_n_i, cap_m2sel_n_i, cap_m2b0_i, cap_data_i, cap_addr_i};
                end else begin
                    pend_r <= 1'b1; pend_e1_r <= cap_e1_i; pend_a_r <= cap_addr_i; pend_d_r <= cap_data_i;
                    pend_flags_r <= {cap_rw_n_i, cap_m2sel_n_i, cap_m2b0_i}; pops_r <= 3'd0;
                end
                age_r <= 10'd0;
            end else if (pend_r && !pop_r) begin
                if (empty_w) begin
                    extra_cnt_o <= extra_cnt_o + 24'd1;
                    extra_rec_o <= {5'b10000, pend_flags_r, pend_d_r, pend_a_r};
                    pend_r <= 1'b0;
                end else if (head_same_w) begin
                    if (head_d_w == pend_d_r) begin
                        match_cnt_o <= match_cnt_o + 24'd1;
                        if (first_match_stamp_o == 16'hFFFF) first_match_stamp_o <= stamp_i;
                        mp_inc_q <= 4'b0001 << head_prev_w[2:1];
                    end else begin
                        dmism_cnt_o <= dmism_cnt_o + 24'd1;
                        dmism_rec_o <= {pend_d_r, head_d_w, pend_a_r};
                    end
                    pop_r <= 1'b1; pend_r <= 1'b0;
                end else if (head_bank_w) begin
                    if (head_e1_w) bmism_e1_cnt_o <= bmism_e1_cnt_o + 24'd1; else bmism_e0_cnt_o <= bmism_e0_cnt_o + 24'd1;
                    if (fault_n_o == 4'd0) tl_trig_o <= 1'b1;        // the timeline: the first fault of any kind
                    if (fault_n_o < 4'd8) begin
                        rec_we_q <= 1'b1; rec_idx_q <= fault_n_o[2:0]; rec_d_q <= rec(head_e1_w ? 2'd2 : 2'd3, 1'b1);
                        fault_n_o <= fault_n_o + 4'd1;
                    end
                    pop_r <= 1'b1; pend_r <= 1'b0;
                end else if (pops_r == 3'd4) begin
                    // nothing within four heads: the capture is the odd one out, keep the queue
                    extra_cnt_o <= extra_cnt_o + 24'd1;
                    extra_rec_o <= {5'b10000, pend_flags_r, pend_d_r, pend_a_r};
                    pend_r <= 1'b0;
                end else begin
                    // the head was never captured
                    miss_cnt_o <= miss_cnt_o + 24'd1;
                    if (fault_n_o == 4'd0) tl_trig_o <= 1'b1;
                    if (fault_n_o < 4'd8) begin
                        rec_we_q <= 1'b1; rec_idx_q <= fault_n_o[2:0]; rec_d_q <= rec(2'd0, 1'b1);
                        fault_n_o <= fault_n_o + 4'd1;
                    end
                    pop_r <= 1'b1; pops_r <= pops_r + 3'd1;
                end
            end else if (!pend_r && !empty_w && !pop_r) begin
                // nothing captured for TIMEOUT_CLKS while a write waits: it is lost
                if (age_r == TIMEOUT_CLKS[9:0]) begin
                    miss_to_cnt_o <= miss_to_cnt_o + 24'd1;
                    if (fault_n_o == 4'd0) tl_trig_o <= 1'b1;
                    if (fault_n_o < 4'd8) begin
                        rec_we_q <= 1'b1; rec_idx_q <= fault_n_o[2:0]; rec_d_q <= rec(2'd1, 1'b0);
                        fault_n_o <= fault_n_o + 4'd1;
                    end
                    pop_r <= 1'b1; age_r <= 10'd0;
                end else age_r <= age_r + 10'd1;
            end else if (empty_w) age_r <= 10'd0;
        end
    end
endmodule
