//
// Microsoft Z80 SoftCard virtual card for the A2FPGA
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
// Description:
//
// A Z80 (the T80 core) that takes the Apple II bus over from the 6502, as
// the Microsoft SoftCard does, so the machine can run CP/M.
//
// The CPU select flip-flop, the address translation and the "two Z80 clocks
// per Apple cycle, one memory access per Apple cycle" scheme come from the
// Apple-II_MiSTer core (rtl/apple2_top.v), itself adapted from the
// apple2efpga MiST port and Jesus Arias's a2e128 system.v. There the Z80
// replaces a 6502 that lives in the same FPGA. Here the 6502 is the real
// one on the motherboard, so this card is a DMA bus master, which is what
// the original card is:
//
//   * any write to the card's $Cnxx page toggles which CPU owns the bus;
//   * while the Z80 owns it the card holds RDY low for the whole session
//     and, for each Apple cycle it uses, /DMA low (the motherboard stops the
//     6502's clock and floats its address and R/W drivers) while it drives
//     the address bus, R/W and, on writes, the data bus;
//   * the Apple performs the access exactly as it would for the 6502, so
//     RAM, ROM, soft switches, the language card and every other card
//     (physical or virtual) behave as usual. The card's own bus capture
//     sees the cycles on the pads, so the shadow memory and video follow.
//
// 6502 refresh. An NMOS 6502 is a dynamic device and /DMA stops its clock:
// Apple's DMA note (Tech Info Library 106) gives 40 us before it loses its
// registers, but Wozniak's advice is five or six (6502s that survived 40 us
// when new stopped doing so as they aged) and Rockwell's manual says 5. The
// Microsoft card's own manual gives 4-5 us typical and 11.25 us for the
// longest Z80 instruction. The SoftCard and its clones therefore let go of /DMA while the
// Z80 is not using memory (its refresh time) so the 6502 is clocked, with
// RDY keeping it from advancing. The MiSTer core has no such thing, because
// its 6502 is a core it can simply freeze. Here:
//
//   * the Apple cycle after every Z80 memory access is given back to the
//     6502: /DMA is released for that whole cycle, the 6502 re-reads the
//     address it is parked on and, RDY being low, stays there. The Z80 never
//     starts a memory access in that cycle (it is in T3/T4 of an opcode
//     fetch or T3/T1 of a data cycle), so this costs it nothing;
//   * if REFRESH_MAX card cycles pass with no such cycle (a Z80 doing only
//     I/O or long internal operations), one is forced. The Z80 keeps its
//     clock enables; an access it starts meanwhile waits for the bus.
//
// In normal running the 6502 is clocked every second Apple cycle (~2 us).
// /DMA only ever changes just after PHI0 has fallen, as the note asks, so
// the 6502's clock input sees no short pulses.
//
// Address translation (the card adds $1000 with wrap-around so CP/M gets
// contiguous RAM from $0000):
//   Z80 $0000-$AFFF -> Apple $1000-$BFFF   (main RAM)
//   Z80 $B000-$DFFF -> Apple $D000-$FFFF   (language card RAM)
//   Z80 $E000-$EFFF -> Apple $C000-$CFFF   (I/O and slot ROM)
//   Z80 $F000-$FFFF -> Apple $0000-$0FFF   (zero page and stack)
//
// One Apple cycle, in clk_logic ticks after the phi1_posedge strobe (the
// strobe is itself two or three ticks after the pad edge):
//
//   strobe         read data of the cycle just ended is latched; the CPU
//                  select flip-flop takes a pending toggle; the cycle is
//                  given to the card or to the 6502 (refresh)
//   next tick      card cycle: /DMA low, then the transceiver direction,
//                  then the FPGA pins. 6502 cycle: all three released
//   CEN_A_TICK     first Z80 clock enable: ends T2 of the access the last
//                  cycle carried (the Z80 latches the read data), or one
//                  internal T state. /WAIT holds an access that has not
//                  been carried yet
//   CEN_B_TICK     second Z80 clock enable, with /WAIT low if a memory
//                  access is in progress so T2 stretches across PHI0
//   BUS_TICK       card cycle: the Z80's pins say whether this Apple cycle
//                  is a memory access; address and R/W go on the bus
//   PHI0           write data driven; the Apple does the access
//
// So a memory access always spans exactly one Apple cycle with the address
// stable from early PHI1, and internal Z80 T states run at twice the Apple
// rate, as in the MiSTer core. A card cycle in which the Z80 turns out to
// have no memory access is driven as a read of IDLE_ADDR, which has no side
// effects; the Z80's refresh address never reaches the bus.
//
// The T80 is clocked by clk_logic but only ever advances on the two
// enables, which are at least CEN_A_TICK ticks from anything that feeds it
// and CEN_B_TICK - CEN_A_TICK ticks from each other. Every path into,
// inside and out of the core therefore has at least two clk_logic periods;
// a board that enables the card declares that as a multicycle in its SDC.
//
// Interrupts, as on the Microsoft card: its switch S1-4 lets the slot's
// /IRQ reach the Z80's /INT and S1-3 lets /NMI reach /NMI. Each switch is
// on when its parameter (INT_ENABLE / NMI_ENABLE, a build-time "always on")
// or its input (int_en_i / nmi_en_i, the coprocessor's runtime setting) is
// set. The switch sits ahead of the line's synchronizer, so turning S1-3 on
// while /NMI is low gives the Z80 an /NMI edge, as closing the real switch
// would. Both are off by default, which is also what the GGLabs gZ80 and
// the MiSTer core do. Nothing drives the data bus on the Z80's interrupt
// acknowledge cycle and the original's pull-ups make it read $FF (RST 38h
// in mode 0, Z80 $0038 = Apple $1038); the card supplies that $FF. The
// handler is expected to hand the machine to the 6502, which sees the same
// interrupt and services it (SoftCard manual, part 2). The lines are
// passed whichever CPU has the machine: the Z80 only acts on /INT when it
// runs, and it latches an /NMI edge at any time, as the real chip does.
//
// Not modelled: the DMA daisy chain (the card does not wait for DMA IN).
//

module z80_softcard #(
    parameter bit [7:0] ID = 8,
    parameter bit ENABLE = 1'b1,
    parameter bit [15:0] IDLE_ADDR = 16'hFFFF,  // read here when the Z80 has no access
    parameter int CEN_A_TICK = 2,               // >= 2
    parameter int CEN_B_TICK = 5,               // >= CEN_A_TICK + 2
    parameter int BUS_TICK = 7,                 // >= CEN_B_TICK + 2
    parameter int READ_TAP = 1,                 // read data = pads READ_TAP+1 ticks before the strobe (0..7)
                                                // 1 = just after PHI0 falls. A ][+ puts RAM data on the bus only
                                                // in the last 20-40 ns of PHI0 (4, 46 ns before the fall, read the
                                                // video byte there, 2027-01-01) and holds it until the address moves
    parameter int REFRESH_MAX = 4,              // most card cycles in a row before a 6502 cycle is forced (2..64)
    parameter bit INT_ENABLE = 1'b0,            // SoftCard S1-4: slot /IRQ -> Z80 /INT
    parameter bit NMI_ENABLE = 1'b0             // SoftCard S1-3: slot /NMI -> Z80 /NMI
) (
    a2bus_if.slave a2bus_if,
    slot_if.card slot_if,

    // Raw data-bus pads (the IOBUF's O side), for read data late in PHI0.
    // a2bus_if.data is sampled too early in PHI0 for RAM/ROM read data.
    input  [7:0]  a2_d_i,

    // The slot's interrupt lines as the Z80 should see them (may be
    // asynchronous; used only when the line's switch is on)
    input         irq_n_i,
    input         nmi_n_i,
    // The two switches at run time (clk_logic, quasi-static): 1 = on. Tie
    // to 0 on a board with no coprocessor setting.
    input         int_en_i,     // S1-4: slot /IRQ -> Z80 /INT
    input         nmi_en_i,     // S1-3: slot /NMI -> Z80 /NMI
    // Diagnostic override of READ_TAP (clk_logic, quasi-static): {use, tap}.
    // Tie to 0 on a board without it.
    input  [3:0]  read_tap_i,

    // Bus mastering. All registered, glitch-free.
    output        dma_n_o,      // 0 = pull /DMA low (open drain at the pad)
    output        rdy_n_o,      // 0 = pull RDY low (open drain at the pad)
    output        addr_dir_o,   // 1 = address transceivers drive the Apple bus
    output        addr_oe_o,    // 1 = FPGA drives the address pins and R/W
    output [15:0] addr_o,
    output        rw_n_o,
    output        data_oe_o,    // 1 = FPGA drives the data bus (Z80 write)
    output [7:0]  data_o,

    output        z80_active_o, // the Z80 owns the bus (status / debug)
    // For z80_bus_trace.sv, sampled on phi1_posedge ([7:0] one clock later):
    // {toggle seen, Z80 active, /M1, /WR, access carried, card cycle, read data}
    output [13:0] dbg_o,
    output [63:0] dbg_taps_o    // the pads at tap 7..0, for the cycle ending at phi1_posedge
);

    generate if (ENABLE) begin : g_card

        wire clk = a2bus_if.clk_logic;

        // ------------------------------------------------------------
        // Slot presence (the same pattern as the other cards)
        // ------------------------------------------------------------
        reg card_enable;

        always @(posedge clk) begin
            if (!a2bus_if.system_reset_n) begin
                card_enable <= 1'b0;
            end else if (!slot_if.config_select_n) begin
                if (slot_if.slot == 3'd0) begin
                    card_enable <= 1'b0;
                end else if (slot_if.card_id == ID) begin
                    card_enable <= slot_if.card_enable;
                end
            end
        end

        wire card_sel = card_enable && (slot_if.card_id == ID) && a2bus_if.phi0;
        wire card_io_sel = card_sel && !slot_if.io_select_n;

        // Any write to $Cnxx, by whichever CPU has the bus
        wire toggle_w = card_io_sel && !a2bus_if.rw_n && a2bus_if.data_in_strobe;

        // ------------------------------------------------------------
        // Cycle position and read-data capture
        // ------------------------------------------------------------
        reg [5:0] tick_r;
        always @(posedge clk) begin
            if (a2bus_if.phi1_posedge) tick_r <= 6'd0;
            else if (tick_r != 6'h3F) tick_r <= tick_r + 6'd1;
        end

        // The strobe trails the pad edge, so the read data is taken from a
        // short history of the pads: READ_TAP picks the sample.
        reg [7:0] d_pipe_r [0:7];
        reg [2:0] tap_r;
        integer i;
        always @(posedge clk) begin
            d_pipe_r[0] <= a2_d_i;
            tap_r <= read_tap_i[3] ? read_tap_i[2:0] : 3'(READ_TAP);
            for (i = 1; i <= 7; i = i + 1) d_pipe_r[i] <= d_pipe_r[i-1];
        end

        reg [7:0] z80_di_r;
        always @(posedge clk) begin
            if (a2bus_if.phi1_posedge) z80_di_r <= d_pipe_r[tap_r];
        end
        assign dbg_taps_o = {d_pipe_r[7], d_pipe_r[6], d_pipe_r[5], d_pipe_r[4],
                             d_pipe_r[3], d_pipe_r[2], d_pipe_r[1], d_pipe_r[0]};

        // ------------------------------------------------------------
        // CPU select flip-flop and who gets each Apple cycle
        //   zsel_r:      the Z80 has the machine (RDY low)
        //   zsel_prev_r: it had it in the previous cycle too
        //   mine_r:      the card drives the cycle now in progress (/DMA
        //                low); otherwise it is the 6502's
        //   bus_acc_r:   the card's last cycle carried a Z80 memory access
        // ------------------------------------------------------------
        reg toggle_pend_r;
        reg zsel_r;
        reg zsel_prev_r;
        reg mine_r;
        reg bus_acc_r;
        reg [5:0] since_r;      // card cycles since the 6502 was last clocked

        wire zsel_next_w = zsel_r ^ toggle_pend_r;
        // Give the coming cycle to the 6502: after every access, or when
        // forced. Never the first cycle of a session (the 6502 has just run).
        wire refresh_w = zsel_r && (bus_acc_r || (since_r >= 6'(REFRESH_MAX - 1)));

        always @(posedge clk) begin
            if (!a2bus_if.system_reset_n || !card_enable) begin
                toggle_pend_r <= 1'b0;
                zsel_r <= 1'b0;
                zsel_prev_r <= 1'b0;
                mine_r <= 1'b0;
                since_r <= 6'd0;
            end else begin
                if (toggle_w) toggle_pend_r <= 1'b1;
                if (a2bus_if.phi1_posedge) begin
                    zsel_r <= zsel_next_w;
                    zsel_prev_r <= zsel_r;
                    mine_r <= zsel_next_w && !refresh_w;
                    since_r <= (zsel_next_w && !refresh_w) ? since_r + 6'd1 : 6'd0;
                    toggle_pend_r <= 1'b0;
                end
            end
        end

        // Drivers. Taking a cycle: /DMA first, then the transceiver
        // direction, then the FPGA pins, so the 6502's buffers are off
        // before the card's are on. Giving one back: everything at once
        // (the motherboard takes longer to turn the 6502's buffers on than
        // the transceivers take to turn off).
        reg dma_r;
        reg rdy_r;
        reg addr_dir_r;
        reg addr_oe_r;

        always @(posedge clk) begin
            if (!a2bus_if.system_reset_n || !card_enable) begin
                dma_r <= 1'b0;
                rdy_r <= 1'b0;
                addr_dir_r <= 1'b0;
                addr_oe_r <= 1'b0;
            end else begin
                rdy_r <= zsel_r;
                if (mine_r) begin
                    dma_r <= 1'b1;
                    if (dma_r && tick_r >= 6'd2) addr_dir_r <= 1'b1;
                    if (addr_dir_r) addr_oe_r <= 1'b1;
                end else begin
                    dma_r <= 1'b0;
                    addr_dir_r <= 1'b0;
                    addr_oe_r <= 1'b0;
                end
            end
        end

        // ------------------------------------------------------------
        // The Z80
        // ------------------------------------------------------------
        wire        z80_mreq_n, z80_wr_n, z80_rfsh_n, z80_m1_n, z80_iorq_n;
        wire [15:0] z80_a;
        wire [7:0]  z80_do;

        wire z80_access_w = !z80_mreq_n && z80_rfsh_n;

        reg z80_cen_r;
        reg z80_wait_n_r;
        always @(posedge clk) begin
            // The Z80 gets both enables in every cycle of its session,
            // whoever has the bus. zsel_prev_r alone on the first one lets
            // it finish the write that handed the machine back, so it parks
            // with its strobes idle.
            z80_cen_r <= ((zsel_r || zsel_prev_r) && (tick_r == 6'(CEN_A_TICK - 1))) ||
                         (zsel_r && (tick_r == 6'(CEN_B_TICK - 1)));
            // First enable: T2 may end only if the last cycle carried the
            // access. Second: hold T2 of a memory access across PHI0.
            z80_wait_n_r <= !(z80_access_w &&
                              ((tick_r == 6'(CEN_B_TICK - 1)) ||
                               ((tick_r == 6'(CEN_A_TICK - 1)) && !bus_acc_r)));
        end

        // Interrupt lines: the switch, then two flops each (the T80's
        // inputs come straight from a flop whatever the switches do)
        wire int_sw_w = INT_ENABLE || int_en_i;
        wire nmi_sw_w = NMI_ENABLE || nmi_en_i;
        reg [1:0] irq_sync_r = 2'b11;
        reg [1:0] nmi_sync_r = 2'b11;
        always @(posedge clk) begin
            irq_sync_r <= {irq_sync_r[0], irq_n_i || !int_sw_w};
            nmi_sync_r <= {nmi_sync_r[0], nmi_n_i || !nmi_sw_w};
        end
        wire z80_int_n = irq_sync_r[1];
        wire z80_nmi_n = nmi_sync_r[1];
        // Interrupt acknowledge (M1 with IORQ): the bus floats, pulled up
        wire z80_inta_w = !z80_m1_n && !z80_iorq_n;

        T80s #(
            .Mode(0),
            .T2Write(1),
            .IOWait(0)
        ) z80 (
            .RESET_n(a2bus_if.system_reset_n),
            .CLK(clk),
            .CEN(z80_cen_r),
            .WAIT_n(z80_wait_n_r),
            .INT_n(z80_int_n),
            .NMI_n(z80_nmi_n),
            .BUSRQ_n(1'b1),
            .M1_n(z80_m1_n),
            .MREQ_n(z80_mreq_n),
            .IORQ_n(z80_iorq_n),
            .RD_n(),
            .WR_n(z80_wr_n),
            .RFSH_n(z80_rfsh_n),
            .HALT_n(),
            .BUSAK_n(),
            .OUT0(1'b0),
            .A(z80_a),
            .DI(z80_inta_w ? 8'hFF : z80_di_r),
            .DO(z80_do)
        );

        // SoftCard address translation
        logic [3:0] z80_ham;
        always_comb begin
            case (z80_a[15:12])
                4'hB:    z80_ham = 4'hD;
                4'hC:    z80_ham = 4'hE;
                4'hD:    z80_ham = 4'hF;
                4'hE:    z80_ham = 4'hC;
                4'hF:    z80_ham = 4'h0;
                default: z80_ham = z80_a[15:12] + 4'd1;
            endcase
        end

        // ------------------------------------------------------------
        // The Apple cycle the card drives
        // ------------------------------------------------------------
        reg [15:0] bus_addr_r;
        reg        bus_rw_n_r;
        reg        bus_wr_r;
        reg [7:0]  bus_data_r;
        reg        data_oe_r;

        always @(posedge clk) begin
            if (!a2bus_if.system_reset_n || !zsel_r) begin
                bus_addr_r <= IDLE_ADDR;
                bus_rw_n_r <= 1'b1;
                bus_wr_r <= 1'b0;
                data_oe_r <= 1'b0;
            end else begin
                if (a2bus_if.phi1_posedge) begin
                    // R/W returns high before the address moves; the write
                    // data is held one more tick, past the pad edge
                    bus_rw_n_r <= 1'b1;
                    bus_wr_r <= 1'b0;
                end
                if (!bus_wr_r) data_oe_r <= 1'b0;
                if (tick_r == 6'(BUS_TICK)) begin
                    if (mine_r && z80_access_w) begin
                        bus_addr_r <= {z80_ham, z80_a[11:0]};
                        bus_rw_n_r <= z80_wr_n;
                        bus_wr_r <= !z80_wr_n;
                        bus_data_r <= z80_do;
                    end else begin
                        bus_addr_r <= IDLE_ADDR;
                    end
                end
                if (a2bus_if.phi1_negedge && bus_wr_r) data_oe_r <= 1'b1;
            end
        end

        // Outside the block above: it must outlive the hand-back, so the
        // write that gave the machine away is seen as carried and ends
        always @(posedge clk) begin
            if (!a2bus_if.system_reset_n) bus_acc_r <= 1'b0;
            else if (tick_r == 6'(BUS_TICK)) bus_acc_r <= mine_r && z80_access_w;
        end

        assign dma_n_o = !dma_r;
        assign rdy_n_o = !rdy_r;
        assign addr_dir_o = addr_dir_r;
        assign addr_oe_o = addr_oe_r;
        assign addr_o = bus_addr_r;
        assign rw_n_o = bus_rw_n_r;
        assign data_oe_o = data_oe_r;
        assign data_o = bus_data_r;
        assign z80_active_o = zsel_r;
        assign dbg_o = {toggle_pend_r, zsel_r, z80_m1_n, z80_wr_n, bus_acc_r, mine_r, z80_di_r};

    end else begin : g_no_card

        assign dma_n_o = 1'b1;
        assign rdy_n_o = 1'b1;
        assign addr_dir_o = 1'b0;
        assign addr_oe_o = 1'b0;
        assign addr_o = 16'h0000;
        assign rw_n_o = 1'b1;
        assign data_oe_o = 1'b0;
        assign data_o = 8'h00;
        assign z80_active_o = 1'b0;
        assign dbg_o = 14'd0;
        assign dbg_taps_o = 64'd0;

    end endgenerate

endmodule
