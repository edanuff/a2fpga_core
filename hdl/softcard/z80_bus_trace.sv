//
// Bus trace for the Z80 SoftCard (z80_softcard.sv): a diagnostic, built only
// when a board's profile asks for it.
//
// Records 256 consecutive Apple cycles around the moment the Z80 is given
// the machine: what the card drove, what the Z80 asked for and what the
// FPGA's own pins read. It answers one question about a bad write in RAM:
// did the card put R/W low, or was R/W high at the FPGA's pin?
// It cannot see the slot side of the board's level shifters.
//
// Armed at power-up and by arm_i. The trigger is the first cycle that writes
// $CNxx or touches $CN00 (N = TRIG_SLOT). PRE cycles before the trigger are
// kept. Not cleared by the Apple II's RESET, so a hung machine can be reset
// first and the trace read afterwards.
//
// rd_data_o for rd_idx_i (0 = oldest, PRE = the trigger cycle), valid two
// clocks after the index changes and only once status_o[1] (done) is set:
//   [15:0]  address the FPGA sampled from the pins in PHI1
//   [23:16] data pins just before PHI0 fell
//   [24] card cycle (the card held /DMA)      [25] Z80 memory access carried
//   [26] Z80 /WR                              [27] Z80 /M1
//   [28] R/W the card's output register had at the end of the cycle
//   [29] R/W pin at the address sample        [30] R/W pin at the data sample
//   [31] R/W pin high for the whole of PHI0
//   [32] /DMA pin at the data sample          [33] RDY pin at the data sample
//   [34] Z80 has the machine                  [35] the card saw a toggle write
// rd_taps_o, same index: the data pins at the card's eight sample points,
// tap 0 (latest) in [7:0]. [23:16] above is the one the Z80 was given.
//
module z80_bus_trace #(
    parameter bit ENABLE = 1'b1,
    parameter bit [2:0] TRIG_SLOT = 3'd4,
    parameter int PRE = 16
) (
    input         clk,
    input         rst_n,           // power-on reset only
    input         arm_i,           // one clock: start again

    input         phi0_i,
    input         phi1_posedge_i,
    input         data_in_strobe_i,
    input  [15:0] addr_i,          // a2bus_if.addr
    input         rw_n_i,          // a2bus_if.rw_n
    input         card_rw_n_i,     // the card's R/W output
    input  [13:0] card_dbg_i,      // z80_softcard dbg_o
    input  [63:0] card_taps_i,     // z80_softcard dbg_taps_o
    input         pin_rw_n_i,      // raw pads
    input         pin_dma_n_i,
    input         pin_rdy_n_i,

    input  [7:0]  rd_idx_i,
    output [35:0] rd_data_o,
    output [63:0] rd_taps_o,
    output [1:0]  status_o,        // {done, triggered}
    output [7:0]  toggles_o        // toggle writes the card saw since arming (sticks at 255)
);
    generate if (ENABLE) begin : g_trace

        reg [1:0] rw_s_r, dma_s_r, rdy_s_r;
        always @(posedge clk) begin
            rw_s_r  <= {rw_s_r[0], pin_rw_n_i};
            dma_s_r <= {dma_s_r[0], pin_dma_n_i};
            rdy_s_r <= {rdy_s_r[0], pin_rdy_n_i};
        end

        // Pins during the cycle. phi0_i trails the pad by about as much as
        // the synchronizer does; its first and last ticks are left out.
        reg rw_data_r, dma_data_r, rdy_data_r, rw_high_r;
        reg [2:0] phi0_d_r;
        reg seen_strobe_r;
        always @(posedge clk) begin
            phi0_d_r <= {phi0_d_r[1:0], phi0_i};
            if (data_in_strobe_i) begin
                rw_data_r  <= rw_s_r[1];
                dma_data_r <= dma_s_r[1];
                rdy_data_r <= rdy_s_r[1];
            end
            // the samples stop at the data strobe: the card may already be
            // releasing R/W when phi0_i falls
            if (!phi0_i) rw_high_r <= 1'b1;
            else if (phi0_d_r[2] && !seen_strobe_r && !rw_s_r[1]) rw_high_r <= 1'b0;
        end
        always @(posedge clk) begin
            if (!phi0_i) seen_strobe_r <= 1'b0;
            else if (data_in_strobe_i) seen_strobe_r <= 1'b1;
        end

        // One entry per cycle. The card latches the read data on the same
        // strobe, so the entry is completed one clock later.
        reg [35:0] ent_r;
        reg        ent_v_r;
        reg [63:0] taps_r;
        reg        trig_r;
        wire trig_w = addr_i[15:8] == {4'hC, 1'b0, TRIG_SLOT} && (!rw_n_i || addr_i[7:0] == 8'h00);
        always @(posedge clk) begin
            ent_v_r <= phi1_posedge_i;
            if (phi1_posedge_i) begin
                trig_r <= trig_w;
                taps_r <= card_taps_i;
                ent_r  <= {card_dbg_i[13], card_dbg_i[12], rdy_data_r, dma_data_r,
                           rw_high_r, rw_data_r, rw_n_i, card_rw_n_i,
                           card_dbg_i[11:8], 8'h00, addr_i};
            end
        end
        wire [35:0] wr_data_w = {ent_r[35:24], card_dbg_i[7:0], ent_r[15:0]};

        reg [7:0] wptr_r;
        reg [7:0] post_r;
        reg       triggered_r;
        reg       done_r;
        reg [7:0] toggles_r;
        wire we_w = ent_v_r && !done_r;
        always @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                wptr_r <= 8'd0; post_r <= 8'd0; triggered_r <= 1'b0; done_r <= 1'b0; toggles_r <= 8'd0;
            end else if (arm_i) begin
                post_r <= 8'd0; triggered_r <= 1'b0; done_r <= 1'b0; toggles_r <= 8'd0;
            end else begin
                if (ent_v_r && ent_r[35] && toggles_r != 8'hFF) toggles_r <= toggles_r + 8'd1;
                if (we_w) begin
                    wptr_r <= wptr_r + 8'd1;
                    if (triggered_r || trig_r) begin
                        triggered_r <= 1'b1;
                        post_r <= post_r + 8'd1;
                        if (post_r == 8'(255 - PRE)) done_r <= 1'b1;
                    end
                end
            end
        end

        reg [35:0] mem_r [0:255] /* synthesis syn_ramstyle = "block_ram" */;
        reg [7:0]  raddr_r;
        reg [35:0] rd_r;
        reg [63:0] tmem_r [0:255] /* synthesis syn_ramstyle = "block_ram" */;
        reg [63:0] trd_r;
        always @(posedge clk) if (we_w) mem_r[wptr_r] <= wr_data_w;
        always @(posedge clk) if (we_w) tmem_r[wptr_r] <= taps_r;
        always @(posedge clk) begin
            raddr_r <= wptr_r + rd_idx_i;
            rd_r    <= mem_r[raddr_r];
            trd_r   <= tmem_r[raddr_r];
        end

        assign rd_data_o = rd_r;
        assign rd_taps_o = trd_r;
        assign status_o  = {done_r, triggered_r};
        assign toggles_o = toggles_r;

    end else begin : g_no_trace
        assign rd_data_o = 36'd0;
        assign rd_taps_o = 64'd0;
        assign status_o  = 2'd0;
        assign toggles_o = 8'd0;
    end endgenerate
endmodule
