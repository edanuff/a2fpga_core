//
// Pin-timing stand-in for T80s (hdl/softcard/t80/T80s.vhd), for the
// z80_softcard bench only. Verilator does not read VHDL, so this module
// reproduces what the bench needs of the real core:
//
//   * the M cycle / T state sequence, with /WAIT sampled in T2
//   * MREQ_n / WR_n / RFSH_n / A / DO / DI_Reg registered on CEN exactly as
//     the T80s process and the T80 RFSH and address processes do it
//     (T2Write = 1): strobes fall at the end of T1, read data is latched at
//     the end of T2, the refresh address is on A in T3/T4 of M1
//   * a handful of opcodes, enough for the bench program:
//       00 NOP        3C INC A      3E n  LD A,n     C3 nn JP nn
//       23 INC HL (a six T state M1: two internal T states, no HL)
//       32 nn LD (nn),A             3A nn LD A,(nn)
//
// It is NOT a Z80. Never list it in a .gprj.
//
module T80s #(
    parameter Mode = 0,
    parameter T2Write = 1,
    parameter IOWait = 0
) (
    input             RESET_n,
    input             CLK,
    input             CEN,
    input             WAIT_n,
    input             INT_n,
    input             NMI_n,
    input             BUSRQ_n,
    output reg        M1_n,
    output reg        MREQ_n,
    output reg        IORQ_n,
    output reg        RD_n,
    output reg        WR_n,
    output reg        RFSH_n,
    output reg        HALT_n,
    output reg        BUSAK_n,
    input             OUT0,
    output reg [15:0] A,
    input      [7:0]  DI,
    output reg [7:0]  DO
);
    // what the current M cycle is
    localparam K_M1 = 0, K_RD = 1, K_WR = 2;

    reg [2:0]  tstate;
    reg [2:0]  mcycle;
    reg [15:0] pc;
    reg [7:0]  acc, ir, di_reg, r;
    reg [15:0] wz;
    integer    cen_count;     // for the bench: enables seen

    // kind / address / last-T of M cycle `m` of instruction `op`
    function automatic [1:0] kind(input [7:0] op, input [2:0] m);
        if (m == 1) kind = K_M1;
        else if (op == 8'h32 && m == 4) kind = K_WR;
        else kind = K_RD;
    endfunction
    function automatic [2:0] mcycles(input [7:0] op);
        case (op)
            8'h3E:   mcycles = 2;
            8'hC3:   mcycles = 3;
            8'h32, 8'h3A: mcycles = 4;
            default: mcycles = 1;
        endcase
    endfunction

    wire [1:0] cur_kind = kind(ir, mcycle);
    wire       is_write = (mcycle != 1) && (cur_kind == K_WR);
    wire       last_t   = (mcycle == 1) ? (tstate == ((ir == 8'h23) ? 6 : 4)) : (tstate == 3);
    wire       last_m   = (mcycle == mcycles(ir));

    always @(posedge CLK or negedge RESET_n) begin
        if (!RESET_n) begin
            tstate <= 0; mcycle <= 1; pc <= 0; A <= 0; acc <= 8'hFF; ir <= 0;
            wz <= 0; r <= 0; di_reg <= 0; DO <= 0; cen_count = 0;
            M1_n <= 1; MREQ_n <= 1; IORQ_n <= 1; RD_n <= 1; WR_n <= 1;
            RFSH_n <= 1; HALT_n <= 1; BUSAK_n <= 1;
        end else if (CEN) begin
            cen_count = cen_count + 1;

            // ---- T80s process ----
            RD_n <= 1; WR_n <= 1; MREQ_n <= 1;
            if (mcycle == 1) begin
                if (tstate == 1 || (tstate == 2 && !WAIT_n)) begin RD_n <= 0; MREQ_n <= 0; end
                if (tstate == 3) MREQ_n <= 0;
            end else begin
                if ((tstate == 1 || (tstate == 2 && !WAIT_n)) && !is_write) begin RD_n <= 0; MREQ_n <= 0; end
                if ((tstate == 1 || (tstate == 2 && !WAIT_n)) && is_write) begin WR_n <= 0; MREQ_n <= 0; end
            end
            if (tstate == 2 && WAIT_n) di_reg <= DI;

            // ---- T80 RFSH ----
            RFSH_n <= !((mcycle == 1) && ((tstate == 2 && WAIT_n) || tstate == 3));

            // ---- T80 state ----
            if (tstate == 0) begin
                tstate <= 1; A <= pc; M1_n <= 0;
            end else if (tstate == 2 && !WAIT_n) begin
                // wait
            end else begin
                if (mcycle == 1 && tstate == 2) begin
                    ir <= DI; pc <= pc + 16'd1; A <= {8'h00, r}; r <= r + 8'd1; M1_n <= 1;
                end
                if (mcycle != 1 && tstate == 2 && !is_write) begin
                    // operand / data byte arrives (DI is what di_reg latches)
                    case (ir)
                        8'h3E: begin acc <= DI; pc <= pc + 16'd1; end
                        8'hC3, 8'h32, 8'h3A: begin
                            if (mcycle == 2) begin wz[7:0] <= DI; pc <= pc + 16'd1; end
                            if (mcycle == 3) begin wz[15:8] <= DI; pc <= pc + 16'd1; end
                            if (mcycle == 4) acc <= DI;
                        end
                        default: ;
                    endcase
                end
                if (mcycle == 1 && tstate == 4 && ir == 8'h3C) acc <= acc + 8'd1;
                if (last_t) begin
                    tstate <= 1;
                    if (last_m) begin
                        mcycle <= 1; M1_n <= 0;
                        A <= (ir == 8'hC3) ? wz : pc;
                        if (ir == 8'hC3) pc <= wz;
                    end else begin
                        mcycle <= mcycle + 3'd1;
                        // next M cycle's address
                        if ((ir == 8'h32 || ir == 8'h3A) && mcycle == 3) begin
                            A <= wz; DO <= acc;
                        end else A <= pc;
                    end
                end else tstate <= tstate + 3'd1;
            end
        end
    end
endmodule
