// transceiver_bank_dphy lane-count equivalence.
//   a: the bank from git (all four lanes)        b: working tree, DP_LANES = 4
//   c: working tree, DP_LANES = LANES_C (2)
// Same clocks, same random symbols, random link up/down and resets.
// b must equal a on everything that reaches the D-PHY and on its outputs.
// c must equal a on the common signals, the status/running outputs and the
// D-PHY lanes that carry DP lanes below LANES_C; its other D-PHY lanes must
// have every enable low and data 0.
`timescale 1ps/1ps
module tb;
    parameter REVERSE = 1;
    parameter [7:0] MAP = 8'h00;
    parameter [3:0] POL = 4'h0;
    parameter LANES_C = 2;
    parameter REGS = 0;
    parameter longint CYCLES = 3000000;

    GSR GSR(.GSRI(1'b1));           // Gowin's SDPB model refers to it
    reg clk_sym = 0, clk_tx = 0, clk_mgmt = 0;
    always #6170 clk_sym  = ~clk_sym;     // 81 MHz
    always #4936 clk_tx   = ~clk_tx;      // 101.25 MHz: exactly 5/4 of clk_sym, as on the one VCO
    always #5000 clk_mgmt = ~clk_mgmt;

    reg         reset = 1'b1;
    reg  [3:0]  powerup = 4'h0;
    reg  [79:0] tx_symbols = 80'd0;
    wire [3:0]  run_a, run_b, run_c;
    wire [7:0]  st_a, st_b, st_c;
    wire        sa, sb, sc;
    wire [3:0] pa, na, pb, nb, pc, nc; wire cpa, cna, cpb, cnb, cpc, cnc;

    `define BANK(M, NAME, EXTRA, RUN, ST, SC, CP, CN, DP, DN) \
        M #(.REVERSE_LANES(REVERSE), .LANE_MAP(MAP), .POL_INV(POL), .PROBE(0), \
            .DRV_SETTLE_CYCLES(20'd37), .HS_SETTLE_CYCLES(20'd41), .FIFO_REGS(REGS) EXTRA) NAME ( \
            .mgmt_clk(clk_mgmt), .clk_dphy_ref(1'b0), .clk_md(1'b0), .reset(reset), \
            .powerup_channel(powerup), .tx_running(RUN), .tx_symbol_clk(SC), .tx_symbols(tx_symbols), \
            .status(ST), .tx_clk_out(), .dphy_ck_p(CP), .dphy_ck_n(CN), .dphy_d_p(DP), .dphy_d_n(DN));
    `BANK(transceiver_bank_dphy_old, a, , run_a, st_a, sa, cpa, cna, pa, na)
    `BANK(transceiver_bank_dphy, b, `COMMA .DP_LANES(4), run_b, st_b, sb, cpb, cnb, pb, nb)
    `BANK(transceiver_bank_dphy, c, `COMMA .DP_LANES(LANES_C), run_c, st_c, sc, cpc, cnc, pc, nc)

    // the DP lane each D-PHY lane carries, as the bank computes it
    function automatic integer dp_lane_of(input integer k);
        dp_lane_of = (MAP != 8'h00) ? MAP[2*k +: 2] : REVERSE ? (3 - k) : k;
    endfunction

    wire [21:0] la [0:3], lb [0:3], lc [0:3];
    assign la[0]=a.u_dphy.ln0; assign la[1]=a.u_dphy.ln1; assign la[2]=a.u_dphy.ln2; assign la[3]=a.u_dphy.ln3;
    assign lb[0]=b.u_dphy.ln0; assign lb[1]=b.u_dphy.ln1; assign lb[2]=b.u_dphy.ln2; assign lb[3]=b.u_dphy.ln3;
    assign lc[0]=c.u_dphy.ln0; assign lc[1]=c.u_dphy.ln1; assign lc[2]=c.u_dphy.ln2; assign lc[3]=c.u_dphy.ln3;

    longint n = 0, mism = 0, act = 0, words = 0, offchk = 0;
    integer ups = 0;
    task automatic bad(input string what);
        mism++;
        if (mism <= 10) $display("MISMATCH %s at tx clk %0d", what, n);
    endtask
    integer k;
    always @(negedge clk_tx) begin
        n++;
        if (a.u_dphy.common !== b.u_dphy.common) bad("b common");
        if (a.u_dphy.common !== c.u_dphy.common) bad("c common");
        if (st_a !== st_b || run_a !== run_b) bad("b status/running");
        if (st_a !== st_c || run_a !== run_c) bad("c status/running");
        for (k = 0; k < 4; k++) begin
            if (la[k] !== lb[k]) bad($sformatf("b lane %0d", k));
            if (dp_lane_of(k) < LANES_C) begin
                if (la[k] !== lc[k]) bad($sformatf("c live lane %0d", k));
            end else begin
                offchk++;
                if (lc[k] !== 22'd0) bad($sformatf("c off lane %0d not quiet", k));
            end
        end
        if (a.u_dphy.common[0]) begin act++; if (la[3][15:0] != 16'd0) words++; end
    end
    reg was_act = 0;
    always @(posedge clk_tx) begin
        was_act <= a.u_dphy.common[0];
        if (a.u_dphy.common[0] && !was_act) ups++;
    end

    // random symbols every symbol clock, all four DP lanes (the a2p25 link
    // layer leaves lanes 2/3 at whatever it emits; here they are random too)
    always @(posedge clk_sym) begin
        tx_symbols <= {$urandom, $urandom, $urandom};
    end
    // link up/down and occasional reset
    integer hold;
    initial begin
        #200000 reset = 1'b0;
        forever begin
            hold = 20000 + ($urandom % 60000);
            repeat (hold) @(posedge clk_mgmt);
            case ($urandom % 8)
                0: begin powerup <= 4'h0; end
                1: begin reset = 1'b1; repeat (5) @(posedge clk_mgmt); reset = 1'b0; end
                2: begin powerup <= 4'h3; end
                default: begin powerup <= 4'hF; end
            endcase
        end
    end
    initial begin
        #100000 powerup = 4'hF;
        wait (n >= CYCLES);
        $display("FINAL rev=%0d map=%02x pol=%x lanes_c=%0d regs=%0d clocks=%0d active=%0d starts=%0d nonzero_words=%0d off_checks=%0d status=%b mismatches=%0d",
                 REVERSE, MAP, POL, LANES_C, REGS, n, act, ups, words, offchk, st_a, mism);
        if (mism == 0 && act > CYCLES/4 && ups >= 3 && words > act/2 && !st_a[6] && !st_a[5])
            $display("DPHY LANES RESULT: PASS");
        else
            $display("DPHY LANES RESULT: FAIL");
        $finish;
    end
endmodule
