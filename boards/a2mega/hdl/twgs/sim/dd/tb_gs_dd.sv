// The deferred decimal of the fast 65C816 core (fast/F65C816.sv, "the deferred decimal"):
// a decimal ADC / SBC step loads A and N V Z C with the binary result, and a second adder
// delivers the decimal one at the edge of the next step, which is always the opcode fetch.
//
// The core is run against two references that share no source with it:
//   u_ref      the stock core (65C816/P65C816.sv and its own ALU and adders) on the same pins:
//              the same clock, step enable, RDY, reset and interrupt lines, and the same byte
//              on the data bus in every clk
//   dec_model  the 65C816's decimal ADC / SBC written out below, a digit at a time
//
// Checked in every clk (errors are counted; a run with one prints FAIL):
//   * the pins: address, R/W, VPA, VDA, VPB, MLB, RDY_OUT, I_FLAG, and the data of a write
//   * A and P through the core's architectural view (A_arch, P_arch) against the stock core's
//   * raw A and raw P against the stock core's, EXCEPT in the one step after a decimal ADC /
//     SBC - and that step is found from the stock core alone (it is at its opcode fetch, the
//     instruction that ended was an ADC or SBC opcode, its D flag is set).  There raw A may
//     differ in the bits the operation loads, raw P in N V Z C only.  A result delivered late,
//     early, to the wrong bits or not at all differs outside that step.
//   * X, Y, SP, D, PBR, DBR, PC, IR, the step counter and the interrupt sequencing
// ... and at the end of every decimal ADC / SBC: the stock core's A and N V Z C, and the fast
// core's, against dec_model.
//
// The program is made here, one case after another (no memory image; writes are kept and read
// back, every other data read is a new byte, half of them with invalid BCD digits):
//   [mode: emulation, or native with A and the index registers 8 or 16 bits wide] [LDA #]
//   [CLI] SED [SEC | CLC] <ADC or SBC, one of its fifteen addressing modes> <follower>
// with one of these at the boundary between the decimal instruction and the step after:
//   an IRQ taken there, an NMI taken there, ABORT low across it, a reset inside the step after,
//   a reset pulse narrower than a clk there, the step after refused (the step enable held back,
//   or RDY low while it is given), or nothing
// and, after an interrupt taken there, a handler that adds in decimal itself, is interrupted
// again after its own decimal instruction, and returns.
// The follower is one of the kinds listed under "followers" below or any opcode.
// Two kinds of case are made with chosen operands:
//   * the longest carry chain: A and an immediate operand whose every digit passes its carry
//     on (ADC: each pair of digits adds up to 9; SBC: each digit equal to the operand's), with
//     SEC three times out of four - the one operand class that reaches the last term of the
//     decimal carry lookahead
//   * ahead of half of the block moves: 99 (9999) plus 01, with and without a carry.  The
//     decimal result is 0000 or 0001 in C where the binary sum is 009A / 009B (999A / 999B), so
//     a block move that takes its count, or its decision to go on, from a value the decimal
//     result has not reached runs on.
//
// What was exercised is counted from the stock core's state and printed; a run in which one of
// the required counts is zero prints FAIL:
//   1  every ADC and SBC opcode, decimal, in emulation mode, native with A 8 bits and native with
//      A 16 bits, with carry in 0 and 1; and each of these with an invalid BCD digit in A and
//      with one in the operand; and the longest carry chain with a carry in, ADC and SBC, with
//      A 8 and 16 bits wide
//   2  each event above in the step after a decimal instruction, with A 8 and 16 bits wide
//   3  each kind of follower fetched in that step, with A 8 and 16 bits wide; each conditional
//      branch taken and not taken; MVN / MVP fetched there with a decimal result of 0000 and of
//      0001 in C while the binary sum is another value, with A 8 and 16 bits wide
//   4  decimal instructions in a handler entered right after a decimal instruction (by IRQ, by
//      NMI), such a handler interrupted after its own decimal instruction, and its RTI
//   and the clks in which raw A / raw P differed from the stock core's (zero: nothing was deferred)
//
// Plusargs: +seed=N  +clks=N (length, default 4000000)
//           +gap=N   up to N idle clks between steps, now and then 20 to 70 (0: a step every
//                    second clk, the board's two-clk step)
//           +every   a step in every clk (only a core built without F65C816_MCODE_ROM takes that)
//           +rdy     RDY low at random, too
//           +held    the data bus steady through a step (default: the byte is there in the
//                    step's last clk only, as on the board)
// Parameter CEX: the core's step-enable copies (8: the board).
`timescale 1ns/1ps
module tb_gs_dd;
    parameter int CEX = 8;

    logic clk = 1'b0;
    always #5 clk = ~clk;
    logic rst_r = 1'b0, rst_g = 1'b1;          // the reset, and a pulse on it between clock edges
    wire  rst_n = rst_r & rst_g;
    logic ce = 1'b0, rdy = 1'b1, irq_n = 1'b1, nmi_n = 1'b1, abort_n = 1'b1;
    logic [7:0] d_in = 8'hEA, d_good = 8'hEA;

    wire [7:0]  r_do, f_do;
    wire [23:0] r_a, f_a;
    wire        r_we, r_ro, r_vpa, r_vda, r_mlb, r_vpb, r_if;
    wire        f_we, f_ro, f_vpa, f_vda, f_mlb, f_vpb, f_if;

    P65C816 u_ref (
        .CLK(clk), .RST_N(rst_n), .CE(ce), .RDY_IN(rdy), .NMI_N(nmi_n), .IRQ_N(irq_n), .ABORT_N(abort_n),
        .D_IN(d_in), .D_OUT(r_do), .A_OUT(r_a), .WE(r_we), .RDY_OUT(r_ro), .VPA(r_vpa), .VDA(r_vda),
        .MLB(r_mlb), .VPB(r_vpb), .I_FLAG(r_if));

    F65C816 #(.CEX(CEX)) u_dut (
        .CLK(clk), .RST_N(rst_n), .CE(ce), .CE_X({CEX{ce}}), .RDY_IN(rdy), .NMI_N(nmi_n), .IRQ_N(irq_n), .ABORT_N(abort_n),
        .D_IN(d_in), .D_OUT(f_do), .A_OUT(f_a), .WE(f_we), .RDY_OUT(f_ro), .VPA(f_vpa), .VDA(f_vda),
        .MLB(f_mlb), .VPB(f_vpb), .I_FLAG(f_if), .NA_OUT(), .NST_OUT(), .NA_OUT_B());

    // ---------------------------------------------------------------- the decimal model
    // One decimal digit at a time, from the low one.  ADC: the digits and the carry are added;
    // a sum above 9 has 6 added and carries.  SBC: the digit, the other digit's complement and
    // the carry are added; without a carry out (a borrow) the digit has 6 taken off.  That is
    // also what happens to digits above 9.  V is the signed overflow of the top digit's sum
    // before its correction; N and Z are the result's; C is the top digit's carry.
    function automatic void dec_model(input logic [15:0] a, input logic [15:0] b, input logic cin,
                                      input logic sub, input logic w16,
                                      output logic [15:0] r, output logic n, output logic v,
                                      output logic z, output logic c);
        int unsigned digits = w16 ? 4 : 2;
        logic [15:0] res = 16'h0000;
        logic        carry = cin;
        logic        ov = 1'b0;
        for (int i = 0; i < digits; i++) begin
            logic [3:0] da = a[4*i +: 4];
            logic [3:0] db = sub ? ~b[4*i +: 4] : b[4*i +: 4];
            logic [5:0] s  = 6'(da) + 6'(db) + 6'(carry);
            if (i == digits - 1) ov = ~(da[3] ^ db[3]) & (da[3] ^ s[3]);
            if (!sub) begin
                if (s > 6'd9) s = s + 6'd6;
                carry = (s > 6'd15);
            end
            else begin
                carry = (s > 6'd15);
                if (!carry) s = s + 6'd10;               // six off, in four bits
            end
            res[4*i +: 4] = s[3:0];
        end
        r = w16 ? res : {a[15:8], res[7:0]};
        n = w16 ? res[15] : res[7];
        z = w16 ? (res == 16'h0000) : (res[7:0] == 8'h00);
        v = ov;
        c = carry;
    endfunction

    function automatic bit bad_digit(input logic [15:0] x, input logic w16);
        return x[3:0] > 4'd9 || x[7:4] > 4'd9 || (w16 && (x[11:8] > 4'd9 || x[15:12] > 4'd9));
    endfunction

    // the ADC and SBC opcodes: 0..14 ADC, 15..29 SBC in the order of LO; -1 for any other
    localparam logic [7:0] LO [15] = '{8'h01, 8'h03, 8'h05, 8'h07, 8'h09, 8'h0D, 8'h0F, 8'h11, 8'h12, 8'h13,
                                       8'h15, 8'h17, 8'h19, 8'h1D, 8'h1F};
    function automatic int adder_op(input logic [7:0] op);
        if (op[7:5] != 3'b011 && op[7:5] != 3'b111) return -1;
        for (int k = 0; k < 15; k++) if (op[4:0] == LO[k][4:0]) return (op[7] ? 15 : 0) + k;
        return -1;
    endfunction

    // ---------------------------------------------------------------- what is counted
    int unsigned seed = 1, gap = 0, n_err = 0;
    bit          every = 0, use_rdy = 0, late_d = 1;
    longint unsigned n_clk = 0, max_clk = 4000000, n_step = 0, n_case = 0, n_rst = 0;
    longint unsigned n_dec = 0, n_model = 0, n_bin_op = 0;
    longint unsigned c_op   [30][3][2];    // 1: opcode, {emulation, native A 8, native A 16}, carry in
    longint unsigned c_inva [30][3];       //    ... with an invalid digit in A
    longint unsigned c_invb [30][3];       //    ... with one in the operand
    longint unsigned c_deep [2][2];        //    every digit passes its carry on, carry in 1: ADC / SBC, A 8 / 16 bits
    localparam int EV_NONE = 0, EV_IRQ = 1, EV_NMI = 2, EV_ABORT = 3, EV_RESET = 4, EV_GLITCH = 5, EV_CE = 6, EV_RDY = 7, N_EV = 8;
    longint unsigned c_ev [N_EV][2];       // 2: event, A 8 / 16 bits
    longint unsigned c_fol [256][2];       // 3: the opcode fetched in the step after, A 8 / 16 bits
    longint unsigned c_br [8][2];          //    a conditional branch there: not taken / taken
    longint unsigned c_mvz [2][2];         //    MVN / MVP there, the decimal result 0000 / 0001 in C and the binary sum
                                           //    another value: A 8 / 16 bits
    longint unsigned c_bin1 = 0, c_binh = 0;   //    a binary ADC / SBC one instruction later / first in the handler
    longint unsigned c_h_dec [2], c_h_nest = 0, c_h_rti = 0, c_h_ret = 0;   // 4
    longint unsigned n_raw_a = 0, n_raw_p = 0;

    task automatic bad(input string s);
        n_err++;
        if (n_err <= 20)
            $display("ERROR clk %0d step %0d: %s (stock IR %02h STATE %0d P %03h A %04h)", n_clk, n_step, s,
                     u_ref.IR, u_ref.STATE, u_ref.P, u_ref.A);
    endtask

    // ---------------------------------------------------------------- the checks
    // the step after a decimal ADC / SBC, from the stock core alone
    wire       win     = (u_ref.STATE == 4'd0) && (adder_op(u_ref.IR) >= 0) && u_ref.P[3];
    wire       win_w16 = ~u_ref.P[8] & ~u_ref.P[5];
    wire       en      = u_ref.EN;
    logic      en_q    = 1'b0;             // a step ended at the edge before
    always @(posedge clk) en_q <= rst_n && en;
`define EQ(sig) if (u_dut.sig !== u_ref.sig) bad($sformatf("%s: stock %h, fast %h", `"sig`", u_ref.sig, u_dut.sig));

    always @(negedge clk) if (rst_n) begin
        if ({f_a, f_we, f_vpa, f_vda, f_vpb, f_mlb, f_ro, f_if} !== {r_a, r_we, r_vpa, r_vda, r_vpb, r_mlb, r_ro, r_if})
            bad($sformatf("pins: stock A %06h we %b vpa %b vda %b vpb %b mlb %b rdy %b i %b, fast A %06h we %b vpa %b vda %b vpb %b mlb %b rdy %b i %b",
                          r_a, r_we, r_vpa, r_vda, r_vpb, r_mlb, r_ro, r_if, f_a, f_we, f_vpa, f_vda, f_vpb, f_mlb, f_ro, f_if));
        if (!r_we && f_do !== r_do) bad($sformatf("write data: stock %02h, fast %02h at %06h", r_do, f_do, r_a));
        if (u_dut.A_arch !== u_ref.A) bad($sformatf("A: stock %04h, fast %04h (raw %04h)", u_ref.A, u_dut.A_arch, u_dut.A));
        if (u_dut.P_arch !== u_ref.P) bad($sformatf("P: stock %03h, fast %03h (raw %03h)", u_ref.P, u_dut.P_arch, u_dut.P));
        if (win) begin
            if (u_dut.A !== u_ref.A) n_raw_a++;
            if (u_dut.P !== u_ref.P) n_raw_p++;
            if (((u_dut.P ^ u_ref.P) & 9'b1_0011_1100) !== 9'd0)
                bad($sformatf("raw P %03h differs from the stock core's %03h in a bit no decimal result is owed to", u_dut.P, u_ref.P));
            if (!win_w16 && u_dut.A[15:8] !== u_ref.A[15:8])
                bad($sformatf("raw A %04h differs from the stock core's %04h in its high byte after an 8-bit operation", u_dut.A, u_ref.A));
        end
        else begin
            if (u_dut.A !== u_ref.A) bad($sformatf("raw A %04h differs from the stock core's %04h where no decimal result is owed", u_dut.A, u_ref.A));
            if (u_dut.P !== u_ref.P) bad($sformatf("raw P %03h differs from the stock core's %03h where no decimal result is owed", u_dut.P, u_ref.P));
        end
        // (XCE into emulation mode forces the index registers' and the stack pointer's high bytes:
        // the stock core in the first clk of that step, the fast core at the step's edge, so these
        // three are compared in the clk after a step's edge while the opcode is XCE)
        if (u_ref.IR != 8'hFB || en_q) begin `EQ(X) `EQ(Y) `EQ(SP) end
        `EQ(D) `EQ(PBR) `EQ(DBR) `EQ(PC) `EQ(IR) `EQ(STATE)
        `EQ(WAIExec) `EQ(STPExec) `EQ(GotInterrupt) `EQ(IsResetInterrupt) `EQ(IsNMIInterrupt) `EQ(IsIRQInterrupt)
        `EQ(NMI_SYNC) `EQ(NMI_ACTIVE) `EQ(IRQ_ACTIVE)
        if (n_err >= 40) finish_up();
    end

    // per step, from the stock core's state before the edge
    logic [7:0]  h0 = 8'h00, h1 = 8'h00;     // the data bus in the last two steps
    logic [15:0] a0 = 16'h0000;              // A and P when the instruction in progress was fetched
    logic [8:0]  p0 = 9'h000;
    int unsigned win_idle = 0;               // clks of the step after a decimal instruction without a step enable
    int unsigned h_depth = 0;                // handlers entered right after a decimal instruction and not left
    bit          h_kind [4];                 // ... by NMI (1) or IRQ (0)
    bit          was_win = 0, was_win2 = 0;  // the instruction before / two before was a decimal ADC / SBC, not interrupted
    bit          int_seq = 0, first_h = 0;   // an interrupt sequence entered there is running / has just ended
    bit          ret_h = 0;                  // an RTI out of such a handler has been fetched

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            h_depth <= 0; was_win <= 0; was_win2 <= 0; int_seq <= 0; first_h <= 0; ret_h <= 0; win_idle <= 0;
        end
        else begin
            if (win && !ce) win_idle <= win_idle + 1;
            if (win && ce && !rdy) begin c_ev[EV_RDY][win_w16]++; end
            if (en) begin
                n_step++;
                h1 <= h0; h0 <= d_in;
                if (u_ref.STATE == 4'd0) begin
                    int          k, md;
                    logic [15:0] b, r, bs;
                    logic        n, v, z, c, f;
                    bit          w16, chain;
                    k = adder_op(u_ref.IR);
                    a0 <= u_ref.A; p0 <= u_ref.P;
                    win_idle <= 0;
                    was_win <= 1'b0; was_win2 <= was_win; first_h <= int_seq; int_seq <= 1'b0;
                    if (k >= 0 && !u_ref.P[3]) begin
                        n_bin_op++;
                        if (was_win2) c_bin1++;
                        if (first_h) c_binh++;
                    end
                    if (win) begin
                        // ---- a decimal ADC / SBC has ended: the model, and what is counted of it
                        w16 = !p0[8] && !p0[5];
                        md  = p0[8] ? 0 : p0[5] ? 1 : 2;
                        b = w16 ? {h0, h1} : {8'h00, h0};
                        dec_model(a0, b, p0[0], u_ref.IR[7], w16, r, n, v, z, c);
                        n_dec++; n_model++;
                        if (u_ref.A !== r || {u_ref.P[7], u_ref.P[6], u_ref.P[1], u_ref.P[0]} !== {n, v, z, c})
                            bad($sformatf("the stock core and the decimal model differ: %04h %s %04h carry %b (%0d bits): stock A %04h NVZC %b%b%b%b, model %04h %b%b%b%b",
                                          a0, u_ref.IR[7] ? "-" : "+", b, p0[0], w16 ? 16 : 8, u_ref.A, u_ref.P[7], u_ref.P[6], u_ref.P[1], u_ref.P[0], r, n, v, z, c));
                        if (u_dut.A_arch !== r || {u_dut.P_arch[7], u_dut.P_arch[6], u_dut.P_arch[1], u_dut.P_arch[0]} !== {n, v, z, c})
                            bad($sformatf("the fast core and the decimal model differ: %04h %s %04h carry %b (%0d bits): fast A %04h NVZC %b%b%b%b, model %04h %b%b%b%b",
                                          a0, u_ref.IR[7] ? "-" : "+", b, p0[0], w16 ? 16 : 8, u_dut.A_arch, u_dut.P_arch[7], u_dut.P_arch[6],
                                          u_dut.P_arch[1], u_dut.P_arch[0], r, n, v, z, c));
                        c_op[k][md][p0[0]]++;
                        if (bad_digit(a0, w16)) c_inva[k][md]++;
                        if (bad_digit(b, w16))  c_invb[k][md]++;
                        // the longest carry chain: every digit passes the carry in on to the next
                        // (ADC: the two digits add up to 9; SBC: they are equal), and a carry comes in
                        chain = 1'b1;
                        for (int i = 0; i < (w16 ? 4 : 2); i++)
                            if (u_ref.IR[7] ? (a0[4*i +: 4] != b[4*i +: 4]) : (5'(a0[4*i +: 4]) + 5'(b[4*i +: 4]) != 5'd9))
                                chain = 1'b0;
                        if (chain && p0[0]) c_deep[u_ref.IR[7]][w16]++;
                        // what C would hold had the sum stayed binary
                        bs = w16 ? 16'(a0 + (u_ref.IR[7] ? ~b : b) + 16'(p0[0]))
                                 : {a0[15:8], 8'(a0[7:0] + (u_ref.IR[7] ? ~b[7:0] : b[7:0]) + 8'(p0[0]))};
                        if (h_depth != 0) c_h_dec[h_kind[h_depth - 1]]++;
                        if (ret_h) begin c_h_ret++; ret_h <= 1'b0; end
                        // ---- and the step after it, which ends now
                        if (!abort_n) c_ev[EV_ABORT][w16]++;
                        if (win_idle > (every ? 0 : 1)) c_ev[EV_CE][w16]++;
                        if (u_ref.GotInterrupt) begin
                            c_ev[u_ref.IsNMIInterrupt ? EV_NMI : EV_IRQ][w16]++;
                            if (h_depth != 0) c_h_nest++;
                            if (h_depth < 4) begin h_kind[h_depth] = u_ref.IsNMIInterrupt; h_depth <= h_depth + 1; end
                            int_seq <= 1'b1;
                        end
                        else begin
                            c_ev[EV_NONE][w16]++;
                            c_fol[d_in][w16]++;
                            was_win <= 1'b1;
                            if ((d_in == 8'h54 || d_in == 8'h44) && u_ref.A[15:1] == 15'd0 && bs !== u_ref.A)
                                c_mvz[u_ref.A[0]][w16]++;
                            if (d_in[4:0] == 5'h10) begin
                                f = (d_in[7:6] == 2'd0) ? u_ref.P[7] : (d_in[7:6] == 2'd1) ? u_ref.P[6] :
                                    (d_in[7:6] == 2'd2) ? u_ref.P[0] : u_ref.P[1];
                                c_br[d_in[7:5]][f == d_in[5]]++;
                            end
                        end
                    end
                    if (!u_ref.GotInterrupt && d_in == 8'h40 && h_depth != 0) begin
                        h_depth <= h_depth - 1; c_h_rti++; ret_h <= 1'b1;
                    end
                end
            end
        end
    end

    // ---------------------------------------------------------------- the program
    typedef struct packed {
        logic       nmi;        // NMI falls in this instruction's second step: taken after the NEXT instruction
        logic       irq;        // IRQ falls at this fetch: taken when this instruction ends
        logic       abt;        // ABORT falls at this fetch
        logic [1:0] nb;         // operand bytes given (the others are data)
        logic [7:0] b1, b0, op;
    } item_t;
    item_t       q [$];
    logic [7:0]  opq [$];                 // operand bytes of the instruction in progress
    logic [7:0]  mem [int unsigned];      // what the program wrote
    int unsigned cur_ev = 0;
    bit          nmi_arm = 0;
    int unsigned idle = 0, stall_left = 0, rst_in = 0, rst_len = 0, wai_t = 0, wai_k = 0;

    // the followers, by kind (the report counts each kind; K_* index FOL_FIRST / FOL_LAST)
    localparam int N_KIND = 30;
    localparam string KIND [N_KIND] = '{"BPL", "BMI", "BVC", "BVS", "BCC", "BCS", "BNE", "BEQ", "PHA", "PHP",
                                        "TAX", "TAY", "TCD", "TCS", "XBA", "STA", "CMP", "BIT", "ROL", "ROR",
                                        "REP", "SEP", "XCE", "PLP", "RTI", "BRK", "COP", "MVN", "MVP", "ADC/SBC"};
    localparam int N_FOL = 106;
    localparam logic [7:0] FOL [N_FOL] = '{
        8'h10, 8'h30, 8'h50, 8'h70, 8'h90, 8'hB0, 8'hD0, 8'hF0, 8'h48, 8'h08,                 // 0..9, one each
        8'hAA, 8'hA8, 8'h5B, 8'h1B, 8'hEB,                                                     // 10..14
        8'h81, 8'h83, 8'h85, 8'h87, 8'h8D, 8'h8F, 8'h91, 8'h92, 8'h93, 8'h95, 8'h97, 8'h99, 8'h9D, 8'h9F,   // 15..28 STA
        8'hC1, 8'hC3, 8'hC5, 8'hC7, 8'hC9, 8'hCD, 8'hCF, 8'hD1, 8'hD2, 8'hD3, 8'hD5, 8'hD7, 8'hD9, 8'hDD, 8'hDF,   // 29..43 CMP
        8'h24, 8'h2C, 8'h34, 8'h3C, 8'h89,                                                     // 44..48 BIT
        8'h2A, 8'h26, 8'h2E, 8'h36, 8'h3E,                                                     // 49..53 ROL
        8'h6A, 8'h66, 8'h6E, 8'h76, 8'h7E,                                                     // 54..58 ROR
        8'hC2, 8'hE2, 8'hFB, 8'h28, 8'h40, 8'h00, 8'h02, 8'h54, 8'h44,                         // 59..67
        8'h61, 8'h63, 8'h65, 8'h67, 8'h69, 8'h6D, 8'h6F, 8'h71, 8'h72, 8'h73, 8'h75, 8'h77, 8'h79, 8'h7D, 8'h7F,   // 68..82 ADC
        8'hE1, 8'hE3, 8'hE5, 8'hE7, 8'hE9, 8'hED, 8'hEF, 8'hF1, 8'hF2, 8'hF3, 8'hF5, 8'hF7, 8'hF9, 8'hFD, 8'hFF,   // 83..97 SBC
        8'hCB, 8'hDB, 8'h68, 8'hA9, 8'h0A, 8'h1A, 8'h18, 8'hB8};                               // 98..105: not counted as a kind
    localparam int FOL_FIRST [N_KIND] = '{0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 29, 44, 49, 54,
                                          59, 60, 61, 62, 63, 64, 65, 66, 67, 68};
    localparam int FOL_LAST  [N_KIND] = '{0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 28, 43, 48, 53, 58,
                                          59, 60, 61, 62, 63, 64, 65, 66, 67, 97};

    function automatic logic [7:0] data();
        int unsigned r = $urandom_range(0, 15);
        if (r == 0) return 8'h00; else if (r == 1) return 8'h99; else if (r == 2) return 8'hFF; else if (r == 3) return 8'h01;
        else if (r < 8) return {4'($urandom_range(0, 9)), 4'($urandom_range(0, 9))};     // decimal digits
        else return 8'($urandom);                                                          // anything
    endfunction
    function automatic logic [7:0] adder_opcode();
        return ($urandom_range(0, 1) ? 8'hE0 : 8'h60) | LO[$urandom_range(0, 14)];
    endfunction
    function automatic void put(input logic [7:0] op, input int unsigned nb = 0, input logic [7:0] b0 = 0,
                                input logic [7:0] b1 = 0, input logic [2:0] fl = 0);
        item_t it;
        it.nmi = fl[2]; it.irq = fl[1]; it.abt = fl[0]; it.nb = 2'(nb); it.b1 = b1; it.b0 = b0; it.op = op;
        q.push_back(it);
    endfunction
    // SED [SEC | CLC] <a decimal ADC / SBC>; ev: what is to happen when it ends; cy: 0 any carry
    // (now and then what it was), 1 SEC, 2 either of SEC and CLC
    function automatic void put_dec(input logic [7:0] dop, input int unsigned nb, input logic [7:0] b0, input logic [7:0] b1,
                                    input int unsigned ev, input int unsigned cy);
        bit carry_op = (cy != 0) || ($urandom_range(0, 3) != 0);
        logic [2:0] nmi = (ev == EV_NMI) ? 3'b100 : 3'b000;
        // (now and then CLD: the operation is then a binary one and nothing is owed after it)
        put((cy == 0 && $urandom_range(0, 19) == 0) ? 8'hD8 : 8'hF8, 0, 0, 0, carry_op ? 3'b000 : nmi);
        if (carry_op) put((cy == 1 || $urandom_range(0, 1) == 1) ? 8'h38 : 8'h18, 0, 0, 0, nmi);
        put(dop, nb, b0, b1, {1'b0, ev == EV_IRQ, ev == EV_ABORT});
    endfunction
    task automatic next_case();
        int unsigned md  = $urandom_range(0, 4);
        int unsigned fk  = $urandom_range(0, 99);
        int unsigned ek  = $urandom_range(0, 99);
        bit          a16 = (md == 2 || md == 4);
        logic [7:0]  dop = adder_opcode();
        logic [7:0]  fo;
        bit          mv, mvz, setm, pair, zero, deep;
        logic [7:0]  v0, v1;
        n_case++;
        irq_n <= 1'b1; nmi_n <= 1'b1; abort_n <= 1'b1; nmi_arm = 0;
        // the follower: a listed one, a binary ADC / SBC behind CLD or REP #$08, or any opcode
        // (a block move, WAI and STP only as listed ones)
        pair = (fk < 5);
        if (fk < 60) fo = FOL[$urandom_range(0, N_FOL - 1)];
        else begin
            fo = 8'($urandom);
            if (fo == 8'h44 || fo == 8'h54 || fo == 8'hDB || fo == 8'hCB) fo = 8'hEA;
        end
        mv = !pair && (fo == 8'h44 || fo == 8'h54);
        cur_ev = (ek < 28) ? EV_NONE : (ek < 42) ? EV_IRQ : (ek < 56) ? EV_NMI : (ek < 64) ? EV_ABORT :
                 (ek < 74) ? EV_RESET : (ek < 80) ? EV_GLITCH : (ek < 90) ? EV_CE : EV_RDY;
        if (mv && (cur_ev == EV_IRQ || cur_ev == EV_NMI)) cur_ev = EV_NONE;      // (a handler would leave another count in C)
        // a result of zero now and then, and ahead of half of the branches on Z: a number less itself
        zero = !mv && ((!pair && (fo == 8'hF0 || fo == 8'hD0)) ? ($urandom_range(0, 1) == 0) : ($urandom_range(0, 39) == 0));
        // the longest carry chain now and then; ahead of half of the block moves a decimal sum of
        // 0000 or 0001 whose binary sum is neither
        deep = !mv && !zero && ($urandom_range(0, 24) == 0);
        mvz  = mv && ($urandom_range(0, 1) == 0);
        // the mode (kept from the case before now and then; never ahead of a block move or of those)
        setm = mv || zero || deep || ($urandom_range(0, 3) != 0);
        if (setm)
            case (md)
                0: begin put(8'h38); put(8'hFB); end                                                 // emulation
                1: begin put(8'h18); put(8'hFB); put(8'hE2, 1, 8'h30); end                           // native, A 8, index 8
                2: begin put(8'h18); put(8'hFB); put(8'hC2, 1, 8'h20); put(8'hE2, 1, 8'h10); end     // native, A 16, index 8
                3: begin put(8'h18); put(8'hFB); put(8'hE2, 1, 8'h20); put(8'hC2, 1, 8'h10); end     // native, A 8, index 16
                4: begin put(8'h18); put(8'hFB); put(8'hC2, 1, 8'h30); end                           // native, A 16, index 16
            endcase
        if (mv) begin
            // a block move runs C + 1 times: a small C, so that the decimal result is a small count;
            // or 99 (9999), to which 01 is added: 0000 or 0001 in decimal, 9A or 9B in binary
            logic [7:0] n = mvz ? 8'h99 : 8'($urandom_range(3, 9));
            if (a16) put(8'hA9, 2, n, mvz ? 8'h99 : 8'h00);
            else begin put(8'hA9, 1, 8'h00); put(8'hEB); put(8'hA9, 1, n); end
            dop = (dop[7] && !mvz) ? 8'hE9 : 8'h69;
        end
        else if (deep) begin
            // decimal digits in A; the operand is made from them below
            v0 = {4'($urandom_range(0, 9)), 4'($urandom_range(0, 9))};
            v1 = {4'($urandom_range(0, 9)), 4'($urandom_range(0, 9))};
            put(8'hA9, a16 ? 2 : 1, v0, v1);
            dop = dop[7] ? 8'hE9 : 8'h69;
        end
        else if (zero) begin
            v0 = data(); v1 = data();
            put(8'hA9, a16 ? 2 : 1, v0, v1);
        end
        else if (setm && $urandom_range(0, 1) == 0) put(8'hA9, a16 ? 2 : 1, data(), data());          // A: any value
        if (cur_ev == EV_IRQ || $urandom_range(0, 7) == 0) put(8'h58);                                // CLI
        if (mv)        put_dec(dop, a16 ? 2 : 1, mvz ? 8'h01 : 8'($urandom_range(0, 2)), 8'h00, cur_ev, 2);
        else if (zero) put_dec(8'hE9, a16 ? 2 : 1, v0, v1, cur_ev, 1);
        // (SBC: the same digits; ADC: each digit's complement to 9)
        else if (deep) put_dec(dop, a16 ? 2 : 1, dop[7] ? v0 : 8'(8'h99 - v0), dop[7] ? v1 : 8'(8'h99 - v1), cur_ev,
                               ($urandom_range(0, 1) == 0) ? 1 : 2);
        else           put_dec(dop, 0, 0, 0, cur_ev, 0);
        if ((cur_ev == EV_IRQ || cur_ev == EV_NMI) && $urandom_range(0, 3) != 0) begin
            // the handler of the interrupt taken there (the sequence has cleared D): now and then a
            // binary ADC / SBC first; its own decimal instruction, after which it is interrupted
            // itself now and then; any instruction; RTI
            bit nest = ($urandom_range(0, 2) == 0);
            if ($urandom_range(0, 2) == 0) put(adder_opcode());
            put_dec(adder_opcode(), 0, 0, 0, nest ? EV_NMI : EV_NONE, 0);
            if (nest) begin
                put_dec(adder_opcode(), 0, 0, 0, EV_NONE, 0);
                put(8'h40);
            end
            if ($urandom_range(0, 1) == 0) put(FOL[$urandom_range(0, 58)]);
            put(8'h40);
            if ($urandom_range(0, 1) == 0) put_dec(adder_opcode(), 0, 0, 0, EV_NONE, 0);             // back in the program
        end
        if (pair) begin
            if ($urandom_range(0, 1) == 0) put(8'hD8); else put(8'hC2, 1, 8'h08);
            put(adder_opcode());
        end
        else put(fo);
    endtask

    // the byte of the step that begins now (the stock core's pins say what it is)
    task automatic step_data();
        if (u_ref.WAIExec || u_ref.STPExec) ;
        else if (r_vpa && r_vda) begin
            if (u_ref.GotInterrupt) d_good = 8'($urandom);               // an interrupt sequence's first step: not used
            else begin
                item_t it;
                if (q.size() == 0) next_case();
                it = q.pop_front();
                d_good = it.op;
                opq.delete();
                if (it.nb >= 1) opq.push_back(it.b0);
                if (it.nb >= 2) opq.push_back(it.b1);
                if (it.irq) irq_n <= 1'b0;
                if (it.nmi) nmi_arm = 1;
                if (it.abt) abort_n <= 1'b0;
            end
        end
        else if (r_vpa) d_good = (opq.size() != 0) ? opq.pop_front() : data();
        else if (r_vda && r_we && mem.exists(int'(r_a))) d_good = mem[int'(r_a)];
        else d_good = data();
    endtask

    always @(posedge clk) if (rst_n && en && !r_we) mem[int'(r_a)] = r_do;

    always @(negedge clk) begin
        n_clk++;
        if (!rst_r) begin
            ce <= 1'b0; idle <= 2; nmi_arm = 0; stall_left = 0; rst_in = 0;
            if (rst_len != 0) rst_len = rst_len - 1;
            else if (n_clk > 4) rst_r <= 1'b1;
        end
        else begin
            bit          begins;
            int unsigned g, t;
            begins = 0;
            if (ce) begin                                   // a step enable was given at the edge before
                g = (gap != 0) ? (($urandom_range(0, 63) == 0) ? $urandom_range(20, 70) : $urandom_range(0, gap)) : 0;
                ce <= every;
                idle <= 1 + g;
                begins = rdy;
            end
            else if (idle <= 1) ce <= 1'b1;
            else idle <= idle - 1;
            if (begins) begin
                if (nmi_arm) begin nmi_n <= 1'b0; nmi_arm = 0; end
                step_data();
                if (win) begin
                    // the step after a decimal instruction begins
                    case (cur_ev)
                        EV_CE:     if (!every) idle <= 1 + $urandom_range(1, 6);
                        EV_RDY:    stall_left = $urandom_range(3, 9);
                        EV_RESET:  rst_in = 1 + $urandom_range(0, every ? 0 : 1);
                        EV_GLITCH: begin
                            // a low pulse on the reset between two clock edges, inside this step
                            t = 1 + $urandom_range(0, 2) + (every ? 0 : 10 * $urandom_range(0, 1));
                            c_ev[EV_GLITCH][win_w16]++; n_rst++;
                            fork begin #(t) rst_g = 1'b0; #1 rst_g = 1'b1; end join_none
                        end
                        default: ;
                    endcase
                end
            end
            // the data bus: the byte in the step's last clk (garbage before it), or all step long
            if (every || !late_d) d_in <= d_good;
            else if (!ce && idle <= 1) d_in <= d_good;
            else d_in <= 8'($urandom);
            // RDY
            if (stall_left != 0) stall_left = stall_left - 1;
            if (!ce || every) rdy <= !((use_rdy && $urandom_range(0, 7) == 0) || stall_left != 0);
            // the interrupt lines are released when the sequence is under way; a WAI is ended by
            // each of the three lines in turn, a STP by a reset
            if (u_ref.GotInterrupt && !u_ref.WAIExec) begin irq_n <= 1'b1; nmi_n <= 1'b1; end
            // (ABORT stays low across the boundary: until an instruction that does not add is under way)
            if (!win && u_ref.STATE != 4'd0 && !u_ref.WAIExec && cur_ev == EV_ABORT && adder_op(u_ref.IR) < 0) abort_n <= 1'b1;
            if (u_ref.WAIExec) begin
                wai_t = wai_t + 1;
                if (wai_t > 6) case (wai_k % 3) 0: irq_n <= 1'b0; 1: nmi_n <= 1'b0; default: abort_n <= 1'b0; endcase
            end
            else if (wai_t != 0) begin
                wai_t = 0; wai_k = wai_k + 1;
                if (!u_ref.GotInterrupt) begin irq_n <= 1'b1; nmi_n <= 1'b1; end
                abort_n <= 1'b1;
            end
            // resets: the one asked for inside the step after a decimal instruction; out of STP; rare ones anywhere
            if (rst_in != 0) begin
                rst_in = rst_in - 1;
                if (rst_in == 0 && win) begin
                    rst_r <= 1'b0; rst_len = $urandom_range(0, 2); n_rst++; c_ev[EV_RESET][win_w16]++;
                end
            end
            else if ((u_ref.STPExec && $urandom_range(0, 15) == 0) || $urandom_range(0, 49999) == 0) begin
                rst_r <= 1'b0; rst_len = $urandom_range(0, 2); n_rst++;
            end
        end
    end

    // ---------------------------------------------------------------- the report
    int unsigned n_zero = 0;
    task automatic need(input longint unsigned v, input string what);
        if (v == 0) begin
            n_zero++;
            if (n_zero <= 30) $display("NOT EXERCISED: %s", what);
        end
    endtask
    task automatic finish_up();
        longint unsigned mn, t8, t16, any_min;
        int unsigned empty;
        string s;
        $display("---- dd: seed %0d gap %0d every %0d rdy %0d data %s, %0d step-enable copies: %0d clks, %0d steps, %0d cases, %0d resets",
                 seed, gap, every, use_rdy, late_d ? "late" : "held", CEX, n_clk, n_step, n_case, n_rst);
        // 1
        mn = c_op[0][0][0]; empty = 0;
        for (int k = 0; k < 30; k++) for (int m = 0; m < 3; m++) begin
            for (int c = 0; c < 2; c++) begin
                if (c_op[k][m][c] < mn) mn = c_op[k][m][c];
                if (c_op[k][m][c] == 0) empty++;
                need(c_op[k][m][c], $sformatf("decimal %s %02h, %s, carry in %0d", k < 15 ? "ADC" : "SBC",
                     (k < 15 ? 8'h60 : 8'hE0) | LO[k % 15], m == 0 ? "emulation" : m == 1 ? "native A 8" : "native A 16", c));
            end
            need(c_inva[k][m], $sformatf("an invalid digit in A, opcode %02h, mode %0d", (k < 15 ? 8'h60 : 8'hE0) | LO[k % 15], m));
            need(c_invb[k][m], $sformatf("an invalid digit in the operand, opcode %02h, mode %0d", (k < 15 ? 8'h60 : 8'hE0) | LO[k % 15], m));
            if (c_inva[k][m] == 0) empty++;
            if (c_invb[k][m] == 0) empty++;
        end
        $display("---- 1 decimal ADC / SBC: %0d, each checked against the model; 30 opcodes x (emulation, native A 8, native A 16) x carry in: least %0d; with an invalid digit in A and in the operand: every opcode and mode; empty: %0d of 360",
                 n_dec, mn, empty);
        $display("---- 1 the longest carry chain (every digit passes its carry on: ADC digit sums 9, SBC digits equal) with a carry in, A 8 / 16 bits: ADC %0d / %0d, SBC %0d / %0d",
                 c_deep[0][0], c_deep[0][1], c_deep[1][0], c_deep[1][1]);
        for (int w = 0; w < 2; w++) begin
            need(c_deep[0][w], {"a decimal ADC with every digit sum 9 and a carry in, ", w ? "A 16 bits" : "A 8 bits"});
            need(c_deep[1][w], {"a decimal SBC with every digit equal to the operand's and a carry in, ", w ? "A 16 bits" : "A 8 bits"});
        end
        // 2
        $display("---- 2 in the step after one (A 8 / 16 bits): IRQ taken %0d / %0d, NMI taken %0d / %0d, ABORT low %0d / %0d, reset %0d / %0d, reset pulse between edges %0d / %0d, step enable held back %0d / %0d, RDY low with it %0d / %0d",
                 c_ev[EV_IRQ][0], c_ev[EV_IRQ][1], c_ev[EV_NMI][0], c_ev[EV_NMI][1], c_ev[EV_ABORT][0], c_ev[EV_ABORT][1],
                 c_ev[EV_RESET][0], c_ev[EV_RESET][1], c_ev[EV_GLITCH][0], c_ev[EV_GLITCH][1], c_ev[EV_CE][0], c_ev[EV_CE][1],
                 c_ev[EV_RDY][0], c_ev[EV_RDY][1]);
        for (int w = 0; w < 2; w++) begin
            string ws = w ? "A 16 bits" : "A 8 bits";
            need(c_ev[EV_IRQ][w],    {"an IRQ taken after a decimal instruction, ", ws});
            need(c_ev[EV_NMI][w],    {"an NMI taken after a decimal instruction, ", ws});
            need(c_ev[EV_ABORT][w],  {"ABORT low after a decimal instruction, ", ws});
            need(c_ev[EV_RESET][w],  {"a reset in the step after a decimal instruction, ", ws});
            need(c_ev[EV_GLITCH][w], {"a reset pulse between edges in the step after a decimal instruction, ", ws});
            if (!every) need(c_ev[EV_CE][w], {"the step enable held back after a decimal instruction, ", ws});
            need(c_ev[EV_RDY][w],    {"RDY low with the step enable after a decimal instruction, ", ws});
        end
        // 3
        s = "";
        for (int i = 0; i < N_KIND; i++) begin
            t8 = 0; t16 = 0;
            for (int j = FOL_FIRST[i]; j <= FOL_LAST[i]; j++) begin t8 += c_fol[FOL[j]][0]; t16 += c_fol[FOL[j]][1]; end
            s = {s, $sformatf(" %s %0d/%0d", KIND[i], t8, t16)};
            need(t8,  {"follower ", KIND[i], ", A 8 bits"});
            need(t16, {"follower ", KIND[i], ", A 16 bits"});
        end
        $display("---- 3 fetched in the step after one (A 8 / 16 bits):%s", s);
        s = "";
        for (int i = 0; i < 8; i++) begin
            s = {s, $sformatf(" %s %0d/%0d", KIND[i], c_br[i][1], c_br[i][0])};
            need(c_br[i][1], {KIND[i], " taken after a decimal instruction"});
            need(c_br[i][0], {KIND[i], " not taken after a decimal instruction"});
        end
        any_min = c_fol[0][0] + c_fol[0][1];
        for (int i = 0; i < 256; i++) if (c_fol[i][0] + c_fol[i][1] < any_min) any_min = c_fol[i][0] + c_fol[i][1];
        $display("---- 3 branches there (taken / not taken):%s; every one of the 256 opcodes there at least %0d times", s, any_min);
        $display("---- 3 a binary ADC / SBC one instruction after a decimal one (behind CLD, REP, PLP ...) %0d, as the first instruction of an interrupt taken after one %0d (of %0d binary ones)",
                 c_bin1, c_binh, n_bin_op);
        $display("---- 3 MVN / MVP fetched there with a decimal result in C that the binary sum is not (A 8 / 16 bits): 0000 %0d / %0d, 0001 %0d / %0d",
                 c_mvz[0][0], c_mvz[0][1], c_mvz[1][0], c_mvz[1][1]);
        for (int w = 0; w < 2; w++) begin
            need(c_mvz[0][w], {"MVN / MVP after a decimal result of 0000 that the binary sum is not, ", w ? "A 16 bits" : "A 8 bits"});
            need(c_mvz[1][w], {"MVN / MVP after a decimal result of 0001 that the binary sum is not, ", w ? "A 16 bits" : "A 8 bits"});
        end
        need(any_min, "every opcode as a follower");
        need(c_bin1, "a binary ADC / SBC one instruction after a decimal one");
        need(c_binh, "a binary ADC / SBC first in the handler of an interrupt taken after a decimal one");
        // 4
        $display("---- 4 decimal ADC / SBC inside a handler entered after a decimal one: by IRQ %0d, by NMI %0d; such a handler interrupted after its own %0d; its RTI %0d, and a decimal ADC / SBC after the return %0d",
                 c_h_dec[0], c_h_dec[1], c_h_nest, c_h_rti, c_h_ret);
        need(c_h_dec[0], "a decimal instruction in the handler of an IRQ taken after one");
        need(c_h_dec[1], "a decimal instruction in the handler of an NMI taken after one");
        need(c_h_nest, "a handler interrupted after its own decimal instruction");
        need(c_h_rti, "an RTI out of such a handler");
        need(c_h_ret, "a decimal instruction after the return from such a handler");
        $display("---- clks with raw A different from the stock core's %0d, raw P %0d (all in the step after a decimal instruction)", n_raw_a, n_raw_p);
        need(n_raw_a, "raw A different in the step after a decimal instruction (nothing is deferred)");
        need(n_raw_p, "raw P different in the step after a decimal instruction (nothing is deferred)");
        $display("---- errors: %0d; required counts at zero: %0d", n_err, n_zero);
        if (n_err == 0 && n_zero == 0) $display("PASS"); else $display("FAIL");
        $finish;
    endtask

    initial begin
        void'($value$plusargs("seed=%d", seed));
        void'($value$plusargs("gap=%d", gap));
        void'($value$plusargs("clks=%d", max_clk));
        if ($test$plusargs("every")) every = 1;
        if ($test$plusargs("rdy")) use_rdy = 1;
        if ($test$plusargs("held")) late_d = 0;
        void'($urandom(seed));
        wait (n_clk >= max_clk);
        finish_up();
    end
endmodule
