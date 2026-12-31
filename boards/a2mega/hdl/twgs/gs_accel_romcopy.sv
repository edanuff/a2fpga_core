// A2MEGA - IIgs CPU socket accelerator: the ROM image, read through the socket
//
// (c) 2026 Ed Anuff <ed@a2fpga.com>
//
// Permission to use, copy, modify, and/or distribute this software for any
// purpose with or without fee is hereby granted, provided that the above
// copyright notice and this permission notice appear in all copies.
//
// THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
// WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
// MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
// ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
// WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
// ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
// OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
//
// Description
// -----------
// The card serves ROM from an image of its own (gs_accel_broker: the far ROM
// memory).  The image is the machine's: this module reads it through the
// socket, as docs/gs_socket_s7_accelerator_scoping.md 2.6 has it, and nothing
// of Apple's is in the bitstream.
//
// On start_i it asks the broker to hold the core between two steps.  While
// the core is held the socket's idle cycles are reads of the address given
// here; each completed one is a byte of the image.  128 KB (ROM 01: FE0000 -
// FFFFFF) is 131072 PHI2 cycles, about 46 ms, during which the machine sees
// a CPU that reads ROM and takes no interrupt.  Then every entry of the near
// memory is made empty (a byte read from the image before the copy may be
// in it), the hold is dropped and the core goes on with the step it was
// about to take.
//
// Neither memory's write port is in a hurry, and the far ROM image is sixty-four
// blocks anywhere on the die, so both are given time (the board build's
// constraints say so): a byte's address and data are registered two clks before
// its write enable, which lasts two clks; a near-memory index is held for two
// clks with the flush asserted throughout (a write that lands on another index
// while the address moves makes that entry empty too, which is the point).
//
// Which ROM the machine has is read first, from the machine (2026-12-26): three
// idle reads before the image's (after one of FF0000 that is not used).  FF/FB59 is the version byte Apple's own
// identification routine returns in Y (FF/FE1F: LDA $FB55, LDX $FB57, LDY
// $FB59 in both ROMs) - 01 on a ROM 01, 03 on a ROM 3 - and FF/FBB3 = 06 and
// FF/FBC0 = E0 are the Apple II family's identification bytes, the same in
// both (the images compared: 342-0077-B, and 341-0728 with 341-0748).  rom3_o
// is 1 for a version of 03 between those two bytes and 0 for anything else: a
// ROM 01, a ROM 00 (not read here; 128 KB as a ROM 01 is), or a read that is
// not an Apple IIgs ROM's - the card is then what it was before it could tell,
// a ROM 01 machine's.  A ROM 3's image is 256 KB from FC0000, twice the cycles,
// where the image's memory holds it (ROM_LO); otherwise, and for a ROM 01, it
// is the 128 KB from FE0000.  rom3_o moves only while the core is held, with
// the whole of the copy and of the near memory's emptying still to come (or,
// if the socket is lost in the clk after the version byte's read, in the first
// clk of the core's reset: the copy is then cut short and the value is the
// machine's all the same).
//
// valid_o says a complete image has been copied since power-up; it drops
// when a new copy starts and when one is cut short (the socket lost, /RES).
// usable_o is what the caller grants the card's memory on: valid_o, or a
// complete image being copied again.  Nothing is written before the core is
// held and the hold lasts until the copy is complete, so no step sees the
// image in between; and a step must not fall back to the socket's bytes for
// the length of a copy, because once the card's memory has been the memory of
// record the machine's copy of RAM is stale.  (With valid_o alone the step
// that was held ran from the socket: found in the bench, 2026-11-13.)
//
module gs_accel_romcopy #(
    parameter bit ROM3    = 1'b0,        // SIMULATION (with SIM_PRESET, where nothing is read): rom3_o out of reset
    parameter bit ROM_LO  = 1'b1,        // the image's memory holds 256 KB: a ROM 3's banks FC/FD are copied too
    parameter int NEAR_AW = 14,
    parameter bit SIM_PRESET = 1'b0      // SIMULATION ONLY: valid_o is 1 out of reset (a bench loaded the image)
) (
    input  logic        clk,
    input  logic        rst_n,

    input  logic        start_i,         // one clk: copy now (ignored while busy or without ready_i)
    input  logic        ready_i,         // the socket is ours and the core is out of reset

    // gs_accel_broker
    output logic        hold_o,
    output logic [23:0] idle_a_o,
    input  logic        held_i,
    input  logic        idle_stb_i,
    input  logic        wbusy_i,         // (FAR_DDR) the queue the bytes go to is nearly full: the byte is not taken
                                         // (the broker reads the same address again); tie low otherwise
    input  logic [7:0]  idle_d_i,
    output logic        nm_flush_o,
    output logic [NEAR_AW-1:0] nm_flush_idx_o,

    // the ROM image's write port (address as the broker reads it: {bank[1:0], address})
    output logic        rom_we_o,
    output logic [17:0] rom_wa_o,
    output logic [7:0]  rom_wd_o,

    output logic        busy_o,
    output logic        valid_o,
    output logic        usable_o,
    output logic        rom3_o,          // the machine is a ROM 3 (above)
    output logic [7:0]  ver_o,           // the byte read at FF/FB59 by the last copy (00 before the first)
    output logic        id_ok_o,         // ... and whether FF/FBB3 and FF/FBC0 read 06 and E0
    output logic [15:0] sum_o,           // sum of the image's bytes, modulo 65536
    output logic [7:0]  copies_o         // complete copies since power-up (saturates)
);
    // (the three reads' addresses in the image's 256 KB, FC0000 up: n is the address read)
    localparam logic [17:0] ID_A0 = 18'h3FBB3, ID_A1 = 18'h3FBC0, ID_AV = 18'h3FB59;
    typedef enum logic [2:0] { C_IDLE, C_WAIT, C_PARK, C_ID0, C_ID1, C_IDV, C_COPY, C_FLUSH } cst_t;
    cst_t               cs;
    logic [17:0]        n;
    logic [NEAR_AW-1:0] f;
    logic               f2;              // second clk of a near-memory index
    logic [3:0]         we_sr;           // a byte was registered 1, 2, 3, 4 clks ago
    // the two counts' last values, from registers: n moves once per PHI2 cycle and
    // f every second clk, and each flag is read a clk or more after its count moved
    logic               n_last, f_last;
    logic               was_valid;       // the copy in progress is over a complete image
    always_ff @(posedge clk) begin
        n_last <= (n == '1);
        f_last <= (f == '1);
    end

    // The broker's strobe, its byte and "ready" a clk late, from registers of the copy's
    // own: every clock enable in here then hangs off registers (the strobe has the PHI2
    // fall event in front of it, and so has ready_i).  n then moves two clks after the
    // fall event; the PHY samples the next read's address at its issue point, never
    // sooner than two clks after one (OUT_DELAY 1, out_extra 0).
    logic       stb_q, ready_q;
    logic [7:0] d_q;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin stb_q <= 1'b0; ready_q <= 1'b0; end
        else        begin stb_q <= idle_stb_i; ready_q <= ready_i; end
    end
    always_ff @(posedge clk) d_q <= idle_d_i;

    assign hold_o         = (cs != C_IDLE);
    assign busy_o         = (cs != C_IDLE);
    // (usable_o = valid_o | ((cs != C_IDLE) & was_valid) as ONE register, made from the next
    // values: it reaches the PHY's issue-delay load through gs_accel's mode in one clk)
    logic usable_q;
    assign usable_o       = usable_q;
    assign idle_a_o       = {6'b111111, n};
    assign nm_flush_o     = (cs == C_FLUSH);
    assign nm_flush_idx_o = f;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cs <= C_IDLE; n <= '0; f <= '0; f2 <= 1'b0; we_sr <= '0;
            rom_we_o <= 1'b0; rom_wa_o <= '0; rom_wd_o <= '0;
            valid_o <= SIM_PRESET; usable_q <= SIM_PRESET; sum_o <= '0; copies_o <= '0; was_valid <= 1'b0;
            rom3_o <= SIM_PRESET & ROM3; ver_o <= '0; id_ok_o <= 1'b0;
        end else begin
            we_sr    <= {we_sr[2:0], 1'b0};
            rom_we_o <= we_sr[1] | we_sr[2];
            unique case (cs)
                C_IDLE: if (start_i & ready_q) begin
                    cs <= C_WAIT; n <= 18'h30000; sum_o <= '0; valid_o <= 1'b0; was_valid <= valid_o;
                end
                C_WAIT: begin
                    if (!ready_q)    begin cs <= C_IDLE; usable_q <= 1'b0; end
                    else if (held_i) cs <= C_PARK;
                end
                // The hold's first read is of FF0000, the broker's own idle address, and is not
                // used.  An idle cycle that RDY stalled as the hold began is repeated by the PHY
                // with its bank byte and the address's low sixteen bits as they are now: those
                // must be the cycle's own (0000, as they were when the image's first byte, at
                // FE0000, was the first read).
                C_PARK: begin
                    if (!ready_q | !held_i) begin cs <= C_IDLE; usable_q <= 1'b0; end
                    else if (stb_q) begin n <= ID_A0; cs <= C_ID0; end
                end
                // the machine's ROM version (every completed read is of n, as in C_COPY: n moves
                // only with a read's strobe)
                C_ID0: begin
                    if (!ready_q | !held_i) begin cs <= C_IDLE; usable_q <= 1'b0; end
                    else if (stb_q) begin id_ok_o <= (d_q == 8'h06); n <= ID_A1; cs <= C_ID1; end
                end
                C_ID1: begin
                    if (!ready_q | !held_i) begin cs <= C_IDLE; usable_q <= 1'b0; end
                    else if (stb_q) begin id_ok_o <= id_ok_o & (d_q == 8'hE0); n <= ID_AV; cs <= C_IDV; end
                end
                C_IDV: begin
                    if (!ready_q | !held_i) begin cs <= C_IDLE; usable_q <= 1'b0; end
                    else if (stb_q) begin
                        ver_o  <= d_q;
                        rom3_o <= id_ok_o & (d_q == 8'h03);
                        n      <= (ROM_LO & id_ok_o & (d_q == 8'h03)) ? 18'h00000 : 18'h20000;
                        cs     <= C_COPY;
                    end
                end
                C_COPY: begin
                    if (!ready_q | !held_i) begin cs <= C_IDLE; usable_q <= 1'b0; end
                    else if (stb_q & ~wbusy_i) begin
                        we_sr[0] <= 1'b1;
                        rom_wa_o <= n;
                        rom_wd_o <= d_q;
                        sum_o    <= sum_o + {8'h00, d_q};
                        n        <= n + 18'd1;
                        // (the reads go on while the near memory is emptied, unused: of FE0000,
                        // ROM in either machine, as they were when the count was seventeen bits)
                        if (n_last) begin cs <= C_FLUSH; f <= '0; f2 <= 1'b0; n <= 18'h20000; end
                    end
                end
                default: begin   // C_FLUSH
                    if (!ready_q | !held_i) begin cs <= C_IDLE; usable_q <= 1'b0; end
                    else begin
                        f2 <= ~f2;
                        if (f2) f <= f + 1'b1;
                        if (f2 && f_last) begin
                            cs <= C_IDLE; valid_o <= 1'b1; usable_q <= 1'b1;
                            if (copies_o != 8'hFF) copies_o <= copies_o + 8'd1;
                        end
                    end
                end
            endcase
        end
    end
`ifdef VERILATOR
    always @(posedge clk) if (rst_n && usable_q !== (valid_o | ((cs != C_IDLE) & was_valid))) begin
        $display("ERROR: gs_accel_romcopy: the usable register is not valid_o | (busy & was_valid)"); $finish;
    end
    always @(posedge clk) if (rst_n) begin
        if (cs == C_COPY && stb_q && !wbusy_i && n_last !== (n == '1)) begin $display("ERROR: gs_accel_romcopy: n_last is stale"); $finish; end
        if (cs == C_FLUSH && f2 && f_last !== (f == '1))                begin $display("ERROR: gs_accel_romcopy: f_last is stale"); $finish; end
    end
`endif
endmodule
