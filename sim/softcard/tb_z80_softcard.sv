//
// z80_softcard bench: the card as a DMA bus master on a modelled Apple II.
//
// The model is the bus as the pads see it: a 6502 that drives address and
// R/W only while /DMA is high and whose clock stops while it is low, RAM that
// puts read data on the bus only late in PHI0, and the a2bus_if strobes
// derived from the PHI1 pad the way a2bus_timing / apple_bus derive them
// (two-flop synchroniser, address latched 18 ticks into PHI1, data 15 ticks
// into PHI0). The Z80 is t80s_pin_model.sv (see its header).
//
// Checks:
//   * a 6502 write to $C400 hands the bus to the Z80, a Z80 write to $E400
//     hands it back, and both CPUs carry on where they stopped
//   * the Z80 program's reads and writes land at the translated addresses
//   * every cycle the card drives has address and R/W stable from 250 ns
//     into PHI1 until after PHI0 falls, and write data across PHI0's fall
//   * the 6502 and the card never drive the address bus together
//   * no access to $C000-$C0FF and no repeated read while the Z80 runs
//     (idle Z80 cycles must not touch soft switches)
//   * 6502 refresh: while the Z80 has the machine the 6502 is clocked (/DMA
//     high for a whole cycle) at least every REFRESH_MAX + 1 cycles, RDY is
//     low whenever it is, and it does not advance
//   * with +define / -GREFRESH_MAX=2 (run.sh does both runs) the forced
//     refresh path, including a Z80 access that has to wait for the bus
//   * an Apple reset while the Z80 owns the bus releases it
//
// Run: ./run.sh
//
// With +define+BRIDGE (run_bridge.sh) the card reaches the bus the way it
// does on the a2n20v2: through the real hdl/bus/apple_bus.sv (bus-master
// path on) and a model of the bridge CPLD (a2bridge_model.sv). a2bus_if
// then comes from apple_bus itself, /DMA, RDY and R/W are the CPLD's
// open-drain control lines, and address and data are its registers. The
// same checks run; address and R/W are allowed later in PHI1 (*_LIMIT_NS),
// and two are added: the CPLD never pulls R/W against the 6502, and the
// read data of a card cycle is taken from inside PHI0.
//
`timescale 1ns/1ps

module tb_z80_softcard #(
    parameter int REFRESH_MAX = 4
);

    localparam real CLK_PERIOD = 18.518;      // 54 MHz
    localparam real T14M = 69.841;            // 14.318181 MHz
    localparam [7:0] ID = 8'd8;
`ifdef BRIDGE
    // the bridge needs ~5 host-port ticks after the card's address is ready,
    // and PHI1 as the FPGA sees it is ~8 ticks late
    localparam real ADDR_LIMIT_NS = 410.0;
    // R/W is the bridge write after the address (PHI1 is 489 ns long)
    localparam real RW_LIMIT_NS = 450.0;
`else
    localparam real ADDR_LIMIT_NS = 250.0;
    localparam real RW_LIMIT_NS = 250.0;
`endif

    // ---------------- clocks ----------------
    reg clk = 0;
    always #(CLK_PERIOD/2) clk = ~clk;

    reg pad_phi1 = 1;                          // PHI1 high = first half
    always begin
        #(7*T14M) pad_phi1 = 0;
        #(7*T14M) pad_phi1 = 1;
    end
    wire pad_phi0 = ~pad_phi1;

    reg reset_n = 0;

    // ---------------- DUT ----------------
    a2bus_if a2bus_if ();
    slot_if slot_if ();

    wire        rdy_n_o;
    wire        dma_n_o, addr_dir_o, addr_oe_o, rw_n_o, data_oe_o, z80_active_o;
    wire [15:0] addr_o;
    wire [7:0]  data_o;
    wire [7:0]  pad_d;
    reg         irq_n = 1'b1;   // the slot's /IRQ and /NMI
    reg         nmi_n = 1'b1;
    reg         int_en = 1'b0;  // the card's run-time switches (gate bench turns them on)
    reg         nmi_en = 1'b0;

`ifdef GATE
    // The synthesized netlist of the card with the real T80 (run_gate.sh)
    z80_softcard_gate dut (
        .clk(a2bus_if.clk_logic),
        .system_reset_n(a2bus_if.system_reset_n),
        .phi0(a2bus_if.phi0),
        .phi1_posedge(a2bus_if.phi1_posedge),
        .phi1_negedge(a2bus_if.phi1_negedge),
        .rw_n(a2bus_if.rw_n),
        .data(a2bus_if.data),
        .data_in_strobe(a2bus_if.data_in_strobe),
        .slot(slot_if.slot),
        .card_id(slot_if.card_id),
        .io_select_n(slot_if.io_select_n),
        .config_select_n(slot_if.config_select_n),
        .card_enable(slot_if.card_enable),
        .a2_d_i(pad_d),
        .irq_n_i(irq_n),
        .nmi_n_i(nmi_n),
        .int_en_i(int_en),
        .nmi_en_i(nmi_en),
        .dma_n_o(dma_n_o),
        .rdy_n_o(rdy_n_o),
        .addr_dir_o(addr_dir_o),
        .addr_oe_o(addr_oe_o),
        .addr_o(addr_o),
        .rw_n_o(rw_n_o),
        .data_oe_o(data_oe_o),
        .data_o(data_o),
        .z80_active_o(z80_active_o)
    );
`elsif BRIDGE
    // as boards/a2n20v2/hdl/top.sv wires it
    z80_softcard #(.ID(ID), .ENABLE(1'b1), .REFRESH_MAX(REFRESH_MAX), .READ_TAP(0)) dut (
        .a2bus_if(a2bus_if),
        .slot_if(slot_if),
        .a2_d_i(a2bus_if.data),
        .irq_n_i(irq_n),
        .nmi_n_i(nmi_n),
        .int_en_i(int_en),
        .nmi_en_i(nmi_en),
        .dma_n_o(dma_n_o),
        .rdy_n_o(rdy_n_o),
        .addr_dir_o(addr_dir_o),
        .addr_oe_o(addr_oe_o),
        .addr_o(addr_o),
        .rw_n_o(rw_n_o),
        .data_oe_o(data_oe_o),
        .data_o(data_o),
        .z80_active_o(z80_active_o)
    );
`else
    z80_softcard #(.ID(ID), .ENABLE(1'b1), .REFRESH_MAX(REFRESH_MAX)) dut (
        .a2bus_if(a2bus_if),
        .slot_if(slot_if),
        .a2_d_i(pad_d),
        .irq_n_i(irq_n),
        .nmi_n_i(nmi_n),
        .int_en_i(int_en),
        .nmi_en_i(nmi_en),
        .dma_n_o(dma_n_o),
        .rdy_n_o(rdy_n_o),
        .addr_dir_o(addr_dir_o),
        .addr_oe_o(addr_oe_o),
        .addr_o(addr_o),
        .rw_n_o(rw_n_o),
        .data_oe_o(data_oe_o),
        .data_o(data_o),
        .z80_active_o(z80_active_o)
    );
`endif

    // ---------------- the Apple ----------------
    integer errors = 0;
    task automatic fail(input string msg);
        begin
            $display("ERROR @%0t: %s", $time, msg);
            errors = errors + 1;
        end
    endtask

    reg [7:0] mem [0:65535];

    // Who drives the pads for the card
    //   card_drives  address (and, direct boards, R/W) driven for the card
    //   card_floats  the 6502 is off the bus and the card is not on it
    //   drv_rw_low   an open-drain pull on R/W (bridge only)
    //   drv_d_en     data driven for the card
`ifdef BRIDGE
    wire [15:0] cpld_a;
    wire        cpld_a_drv;
    wire [7:0]  cpld_d;
    wire        cpld_d_drv;
    wire [6:0]  cpld_gpio;

    wire pad_dma_n = cpld_gpio[4];
    wire pad_rdy_n = cpld_gpio[3];
    wire card_drives = cpld_a_drv;
    wire card_floats = !pad_dma_n && !cpld_a_drv;
    wire [15:0] drv_addr = cpld_a;
    wire drv_rw_n = 1'b1;
    wire drv_rw_low = !cpld_gpio[0];
    wire drv_d_en = cpld_d_drv;
    wire [7:0] drv_d = cpld_d;
`else
    // /DMA is open drain with a pull-up
    wire pad_dma_n = dma_n_o;
    wire pad_rdy_n = rdy_n_o;
    wire card_drives = addr_dir_o && addr_oe_o;
    // direction flipped but the FPGA pins not yet enabled: the transceiver
    // drives whatever its inputs float at
    wire card_floats = addr_dir_o && !addr_oe_o;
    wire [15:0] drv_addr = addr_o;
    wire drv_rw_n = rw_n_o;
    wire drv_rw_low = 1'b0;
    wire drv_d_en = data_oe_o;
    wire [7:0] drv_d = data_o;
`endif

    // 6502: script of bus cycles
    localparam N_SCRIPT = 10;
    reg        s_rw   [0:N_SCRIPT-1];
    reg [15:0] s_addr [0:N_SCRIPT-1];
    reg [7:0]  s_data [0:N_SCRIPT-1];
    reg        s_chk  [0:N_SCRIPT-1];
    integer    s_idx = 0;

    // The motherboard floats the 6502's drivers ~20 ns after /DMA moves
    wire #20 cpu_drives = pad_dma_n;
    wire        cpu_rw_n = s_rw[s_idx];
    wire [15:0] cpu_addr = s_addr[s_idx];

    wire [15:0] pad_a    = card_drives ? drv_addr : cpu_drives ? cpu_addr : 16'hDEAD;
`ifdef BRIDGE
    // R/W has a pull-up; the CPLD can only pull it low
    wire        pad_rw_n = drv_rw_low ? 1'b0 : cpu_drives ? cpu_rw_n : 1'b1;
`else
    wire        pad_rw_n = card_drives ? drv_rw_n : cpu_drives ? cpu_rw_n : 1'b1;
`endif

    always @(posedge clk) begin
`ifdef BRIDGE
        if (cpu_drives && card_drives) fail("6502 and card both drive the address bus");
        if (cpu_drives && drv_rw_low && cpu_rw_n) fail("CPLD pulls R/W low against the 6502");
`else
        if (cpu_drives && addr_dir_o) fail("6502 and card both drive the address bus");
`endif
    end

    // Data bus: write data from whoever is writing, RAM/ROM read data only
    // from 300 ns into PHI0 until 15 ns after it falls, junk otherwise
    reg rd_window = 0;
    always @(posedge pad_phi0) begin
        rd_window = 0;
        #300 rd_window = 1;
    end
    always @(negedge pad_phi0) #15 rd_window = 0;

    reg [7:0] junk = 8'hA5;
    always @(posedge clk) junk <= {junk[6:0], junk[7] ^ junk[5] ^ junk[4] ^ junk[3]};

    wire cpu_writes = cpu_drives && !cpu_rw_n && pad_phi0;
    assign pad_d = drv_d_en ? drv_d :
                   cpu_writes ? s_data[s_idx] :
                   (rd_window && pad_rw_n) ? mem[pad_a] : junk;

    always @(posedge clk)
        if (drv_d_en && cpu_writes) fail("6502 and card both drive the data bus");

    // Stability bookkeeping
    realtime t_addr_change = 0, t_rw_change = 0, t_data_change = 0, t_phi1_rise = 0;
    // (sampled on the falling clk edge: everything the card drives moves on
    // the rising one, so a change is stamped within half a tick)
    reg [15:0] pad_a_q = 0;
    reg        pad_rw_n_q = 1;
    reg [7:0]  pad_d_q = 0;
    always @(negedge clk) begin
        if (pad_a !== pad_a_q) t_addr_change = $realtime;
        if (pad_rw_n !== pad_rw_n_q) t_rw_change = $realtime;
        if (pad_d !== pad_d_q) t_data_change = $realtime;
        pad_a_q <= pad_a; pad_rw_n_q <= pad_rw_n; pad_d_q <= pad_d;
    end
    // t_phi1_rise is updated at the end of the access block below: PHI1 rises
    // on the same edge the access is checked on

    // Cycle statistics while the Z80 owns the bus
    integer z80_cycles = 0, z80_reads = 0, z80_writes = 0, z80_idle = 0;
    integer c0_hits = 0, c4_writes = 0;
    integer refresh_cycles = 0, unclocked = 0, max_unclocked = 0;
    reg [15:0] last_rd_addr = 16'hFFFF;
    reg        dma_low_in_cycle = 0;
    integer    rd_count [0:65535];
    real       max_addr_ns = 0, max_rw_ns = 0;

    // The motherboard gates the 6502's clock with /DMA: the 6502 sees this
    // PHI0 only if /DMA is high from its rise to its fall
    always @(posedge pad_phi0) dma_low_in_cycle = !pad_dma_n;
    always @(negedge pad_dma_n) if (pad_phi0) dma_low_in_cycle = 1;
    always @(posedge pad_dma_n) if (pad_phi0 && reset_n) fail("/DMA released during PHI0");
    always @(negedge pad_dma_n) if (pad_phi0 && reset_n) fail("/DMA pulled during PHI0");
    // how far into PHI1 /DMA moves
    realtime t_p1 = 0;
    real     max_dma_ns = 0;
    always @(posedge pad_phi1) t_p1 = $realtime;
    always @(pad_dma_n) if (reset_n && !pad_phi0 && ($realtime - t_p1 > max_dma_ns)) max_dma_ns = $realtime - t_p1;

    // The access itself, at the end of PHI0
    always @(negedge pad_phi0) begin
        if (reset_n) begin
            if (pad_a[15:8] == 8'hC0) c0_hits = c0_hits + 1;
            if (!pad_rw_n && pad_a[15:8] == 8'hC4) c4_writes = c4_writes + 1;

            if (card_drives) begin
                z80_cycles = z80_cycles + 1;
                if ($test$plusargs("trace")) $display("  card %s %04x %02x", pad_rw_n ? "R" : "W", pad_a, pad_d);
                if (t_addr_change - t_phi1_rise > max_addr_ns) max_addr_ns = t_addr_change - t_phi1_rise;
                if (t_addr_change > t_phi1_rise + ADDR_LIMIT_NS)
                    fail($sformatf("card address %04x moved %0.0f ns into the cycle", pad_a, t_addr_change - t_phi1_rise));
                if (t_rw_change - t_phi1_rise > max_rw_ns) max_rw_ns = t_rw_change - t_phi1_rise;
                if (t_rw_change > t_phi1_rise + RW_LIMIT_NS)
                    fail("card R/W moved late in the cycle");
                if (!pad_rw_n) begin
                    z80_writes = z80_writes + 1;
                    if (!drv_d_en) fail("card write without data driven");
                    if ($realtime - t_data_change < 100.0) fail("card write data not set up");
                    if (pad_a[15:12] != 4'hC) mem[pad_a] = pad_d;
                end else if (pad_a == 16'hFFFF) begin
                    z80_idle = z80_idle + 1;
                end else begin
                    z80_reads = z80_reads + 1;
                    rd_count[pad_a] = rd_count[pad_a] + 1;
                end
            end else if (card_floats) begin
                fail("address bus floating at the end of PHI0");
            end else if (cpu_drives && !dma_low_in_cycle && !pad_rdy_n && cpu_rw_n) begin
                // clocked, but RDY holds it on this read: a refresh cycle
                refresh_cycles = refresh_cycles + 1;
                if (!z80_active_o) fail("RDY low outside a Z80 session");
            end else if (cpu_drives && !dma_low_in_cycle) begin
                // a 6502 cycle completes only if its clock was not stopped
                if (z80_active_o) fail("6502 ran during a Z80 session");
                if (!cpu_rw_n) begin
                    if (cpu_addr[15:12] != 4'hC) mem[cpu_addr] = s_data[s_idx];
                end else if (s_chk[s_idx] && mem[cpu_addr] !== s_data[s_idx]) begin
                    fail($sformatf("6502 read %04x = %02x, expected %02x", cpu_addr, mem[cpu_addr], s_data[s_idx]));
                end
                if (s_idx < N_SCRIPT-1) s_idx = s_idx + 1;
            end
            // how long the 6502 has gone without a clock
            if (cpu_drives && !dma_low_in_cycle) unclocked = 0;
            else unclocked = unclocked + 1;
            if (unclocked > max_unclocked) max_unclocked = unclocked;
        end
        t_phi1_rise = $realtime;
    end

    // write data must hold past the pad edge
    always @(negedge pad_phi0) begin
        if (reset_n && card_drives && !pad_rw_n) begin
            #10;
            if (!drv_d_en) fail("card write data released within 10 ns of PHI0 falling");
            if (pad_rw_n) fail("card R/W released within 10 ns of PHI0 falling");
        end
    end

`ifdef BRIDGE
    // ---------------- the real apple_bus and the bridge CPLD ----------------
    reg dev_reset_n = 0;
    initial #500 dev_reset_n = 1;

    a2bus_control_if a2bus_control_if ();
    assign a2bus_control_if.ready = 1'b1;
    assign a2bus_control_if.reset_hold = 1'b0;

    wire [2:0] br_sel;
    wire       br_a_oe_n, br_d_oe_n, br_rd_n, br_wr_n, br_d_oe;
    wire [7:0] br_d_fpga, br_d_cpld;
    wire       br_d_cpld_drv;
    // the host data port: CPLD or FPGA, otherwise it keeps its last value
    reg  [7:0] br_keep = 8'hFF;
    wire [7:0] br_d = br_d_cpld_drv ? br_d_cpld : br_d_oe ? br_d_fpga : br_keep;
    always @(posedge clk) br_keep <= br_d;

    apple_bus #(
        .GS_AUTODETECT(1'b0),
        .BUS_MASTER_ENABLE(1'b1)
    ) apple_bus (
        .clk_logic_i(clk),
        .clk_pixel_i(clk),
        .system_reset_n_i(reset_n),
        .device_reset_n_i(dev_reset_n),
        .a2_phi1_i(pad_phi1),
        .a2_q3_i(1'b0),
        .a2_7M_i(1'b0),
        .a2bus_if(a2bus_if),
        .a2bus_control_if(a2bus_control_if),
        .a2_bridge_sel_o(br_sel),
        .a2_bridge_bus_a_oe_n_o(br_a_oe_n),
        .a2_bridge_bus_d_oe_n_o(br_d_oe_n),
        .a2_bridge_rd_n_o(br_rd_n),
        .a2_bridge_wr_n_o(br_wr_n),
        .a2_bridge_d_i(br_d),
        .a2_bridge_d_o(br_d_fpga),
        .a2_bridge_d_oe_o(br_d_oe),
        .data_out_en_i(data_oe_o),
        .data_out_i(data_o),
        .irq_n_i(1'b1),
        .inh_n_i(1'b1),
        .master_dma_n_i(dma_n_o),
        .master_rdy_n_i(rdy_n_o),
        .master_addr_oe_i(addr_oe_o),
        .master_addr_i(addr_o),
        .master_rw_n_i(rw_n_o),
        .master_data_i(data_o),
        .dip_switches_n_o(),
        .sleep_o(),
        .gs_status_o(),
        .sync_lock_o()
    );

    a2bridge_model cpld (
        .host_rd_n(br_rd_n),
        .host_wr_n(br_wr_n),
        .host_sel(br_sel),
        .host_data_i(br_d),
        .host_data_o(br_d_cpld),
        .host_data_drv_o(br_d_cpld_drv),
        .bus_data_oe_n(br_d_oe_n),
        .bus_address_oe_n(br_a_oe_n),
        .bus_address_i(pad_a),
        .bus_address_o(cpld_a),
        .bus_address_drv_o(cpld_a_drv),
        .bus_data_i(pad_d),
        .bus_data_o(cpld_d),
        .bus_data_drv_o(cpld_d_drv),
        .bus_gpio_i({reset_n, nmi_n, pad_dma_n, pad_rdy_n, irq_n, 1'b1, pad_rw_n}),
        .bus_gpio_o(cpld_gpio),
        .sw(4'b1111)
    );

    always @(posedge clk)
        if (br_d_cpld_drv && br_d_oe) fail("FPGA and CPLD both drive the host data port");

    // Where in PHI0 a card cycle's read data is taken (the strobe is one
    // tick after the sample)
    realtime t_phi0_rise = 0;
    real     rd_sample_min = 1.0e9, rd_sample_max = 0, rd_sample_ns;
    always @(posedge pad_phi0) t_phi0_rise = $realtime;
    always @(posedge clk) begin
        if (a2bus_if.data_in_strobe && card_drives && pad_rw_n) begin
            rd_sample_ns = $realtime - CLK_PERIOD - t_phi0_rise;
            if (rd_sample_ns < rd_sample_min) rd_sample_min = rd_sample_ns;
            if (rd_sample_ns > rd_sample_max) rd_sample_max = rd_sample_ns;
        end
    end

    wire [15:0] addr_r = a2bus_if.addr;
`else
    // ---------------- a2bus_if, as apple_bus builds it ----------------
    reg [2:0] phi1_sync = 3'b111;
    reg [5:0] phase_cnt = 0;
    reg [15:0] addr_r = 0;
    reg [7:0]  data_r = 0;
    reg        rw_n_r = 1;
    reg        strobe_r = 0;

    wire phi1_s = phi1_sync[1];
    wire phi1_pos = phi1_sync[1] && !phi1_sync[2];
    wire phi1_neg = !phi1_sync[1] && phi1_sync[2];

    always @(posedge clk) begin
        phi1_sync <= {phi1_sync[1:0], pad_phi1};
        if (phi1_pos || phi1_neg) phase_cnt <= 0;
        else if (phase_cnt != 6'h3F) phase_cnt <= phase_cnt + 6'd1;
        if (phi1_s && phase_cnt == 6'd18) begin
            addr_r <= pad_a;
            rw_n_r <= pad_rw_n;
        end
        strobe_r <= 1'b0;
        if (!phi1_s && phase_cnt == 6'd15) begin
            data_r <= pad_d;
            strobe_r <= 1'b1;
        end
    end

    assign a2bus_if.clk_logic = clk;
    assign a2bus_if.clk_pixel = clk;
    assign a2bus_if.system_reset_n = reset_n;
    assign a2bus_if.device_reset_n = 1'b1;
    assign a2bus_if.phi1 = phi1_s;
    assign a2bus_if.phi0 = !phi1_s;
    assign a2bus_if.phi1_posedge = phi1_pos;
    assign a2bus_if.phi1_negedge = phi1_neg;
    assign a2bus_if.phi0_posedge = phi1_neg;
    assign a2bus_if.phi0_negedge = phi1_pos;
    assign a2bus_if.addr = addr_r;
    assign a2bus_if.data = data_r;
    assign a2bus_if.rw_n = rw_n_r;
    assign a2bus_if.m2sel_n = 1'b0;
    assign a2bus_if.m2b0 = 1'b0;
    assign a2bus_if.data_in_strobe = strobe_r;
    assign a2bus_if.sw_gs = 1'b0;
    assign a2bus_if.control_dma_n = pad_dma_n;
`endif

    // slotmaker: the card is in slot 4
    reg cfg = 0;
    assign slot_if.slot = cfg ? 3'd4 : addr_r[10:8];
    assign slot_if.card_id = (cfg || (addr_r[15:11] == 5'b11000 && addr_r[10:8] == 3'd4)) ? ID : 8'd0;
    assign slot_if.io_select_n = !(addr_r[15:8] == 8'hC4);
    assign slot_if.dev_select_n = 1'b1;
    assign slot_if.io_strobe_n = 1'b1;
    assign slot_if.config_select_n = !cfg;
    assign slot_if.card_config = 32'h0;
    assign slot_if.card_enable = cfg;

    // ---------------- stimulus ----------------
    task automatic script(input integer n, input rw, input [15:0] a, input [7:0] d, input chk);
        begin
            s_rw[n] = rw; s_addr[n] = a; s_data[n] = d; s_chk[n] = chk;
        end
    endtask

    task automatic wait_cycles(input integer n);
        repeat (n) @(negedge pad_phi0);
    endtask

    integer k, cen_at_return;
    initial begin
        for (k = 0; k < 65536; k = k + 1) begin mem[k] = 8'h00; rd_count[k] = 0; end

        // Z80 program at Z80 $0000 = Apple $1000
        k = 16'h1000;
        mem[k] = 8'h3E; k++; mem[k] = 8'h5A; k++;                          // LD A,$5A
        mem[k] = 8'h32; k++; mem[k] = 8'h00; k++; mem[k] = 8'h20; k++;      // LD ($2000),A  -> $3000
        mem[k] = 8'h3A; k++; mem[k] = 8'h10; k++; mem[k] = 8'h20; k++;      // LD A,($2010)  <- $3010
        mem[k] = 8'h3C; k++;                                                // INC A
        mem[k] = 8'h23; k++;                                                // INC HL (6 T states)
        mem[k] = 8'h32; k++; mem[k] = 8'h01; k++; mem[k] = 8'hF0; k++;      // LD ($F001),A  -> $0001
        mem[k] = 8'h32; k++; mem[k] = 8'h00; k++; mem[k] = 8'hE4; k++;      // LD ($E400),A  -> $C400: back to the 6502
        mem[k] = 8'h3E; k++; mem[k] = 8'h77; k++;                          // LD A,$77
        mem[k] = 8'h32; k++; mem[k] = 8'hFF; k++; mem[k] = 8'hAF; k++;      // LD ($AFFF),A  -> $BFFF
        mem[k] = 8'h32; k++; mem[k] = 8'h00; k++; mem[k] = 8'hB0; k++;      // LD ($B000),A  -> $D000
        mem[k] = 8'h32; k++; mem[k] = 8'h00; k++; mem[k] = 8'hE4; k++;      // LD ($E400),A  -> back again
        mem[k] = 8'h00; k++;                                                // NOP
        mem[k] = 8'hC3; k++; mem[k] = 8'h22; k++; mem[k] = 8'h00; k++;      // JP $0022 (the NOP)
        mem[16'h3010] = 8'h33;
`ifdef GATE
        // Interrupt test (third session; the gate build has both switches on)
        mem[16'h1022] = 8'hFB;                                              // $0022: EI
        mem[16'h1023] = 8'h18; mem[16'h1024] = 8'hFE;                       // $0023: JR $0023
        k = 16'h1038;                                                       // $0038: RST 38h, from the $FF acknowledge
        mem[k] = 8'h3E; k++; mem[k] = 8'hA5; k++;                          // LD A,$A5
        mem[k] = 8'h32; k++; mem[k] = 8'h20; k++; mem[k] = 8'h20; k++;      // LD ($2020),A  -> $3020
        mem[k] = 8'hC9; k++;                                                // RET (interrupts stay off)
        k = 16'h1066;                                                       // $0066: NMI
        mem[k] = 8'h3E; k++; mem[k] = 8'h3C; k++;                          // LD A,$3C
        mem[k] = 8'h32; k++; mem[k] = 8'h21; k++; mem[k] = 8'h20; k++;      // LD ($2021),A  -> $3021
        mem[k] = 8'hED; k++; mem[k] = 8'h45; k++;                          // RETN
`endif

        script(0, 1, 16'hFFFC, 8'h00, 0);
        script(1, 0, 16'hC400, 8'h00, 0);      // to the Z80
        script(2, 1, 16'h3000, 8'h5A, 1);
        script(3, 1, 16'h0001, 8'h34, 1);
        script(4, 0, 16'h2000, 8'hC3, 0);      // an ordinary 6502 write
        script(5, 0, 16'hC4FF, 8'h00, 0);      // to the Z80 again (any $C4xx)
        script(6, 1, 16'hBFFF, 8'h77, 1);
        script(7, 1, 16'hD000, 8'h77, 1);
        script(8, 0, 16'hC400, 8'h00, 0);      // third hand-over, then reset
        script(9, 1, 16'hFFFC, 8'h00, 0);

        wait_cycles(3);
        reset_n = 1;
        // slot configuration pass
        @(posedge clk); cfg = 1; repeat (2) @(posedge clk); cfg = 0;

        // first session
        wait (s_idx == 2);
        wait (z80_active_o);
        $display("Z80 has the bus at %0t", $time);
        wait (!z80_active_o);
`ifndef GATE
        cen_at_return = dut.g_card.z80.cen_count;
`endif
        $display("6502 has the bus back at %0t: %0d Z80 cycles (%0d reads, %0d writes, %0d idle), %0d 6502 refresh cycles",
                 $time, z80_cycles, z80_reads, z80_writes, z80_idle, refresh_cycles);
        if (rd_count[16'h3010] != 1) fail($sformatf("$3010 read %0d times", rd_count[16'h3010]));
        for (k = 16'h1000; k < 16'h1010; k = k + 1)
            if (rd_count[k] != 1) fail($sformatf("program byte %04x read %0d times", k, rd_count[k]));

        // second session
        wait (s_idx == 6);
`ifndef GATE
        if (dut.g_card.z80.cen_count > cen_at_return + 1)
            fail("Z80 kept running while the 6502 had the bus");
`endif
        if (mem[16'h2000] !== 8'hC3) fail("6502 write to $2000 lost");
        wait (z80_active_o);
        wait (!z80_active_o);
        $display("second session done at %0t", $time);

        // third: reset while the Z80 owns the bus
        wait (s_idx == 9);
        wait (z80_active_o);
        wait_cycles(6);
        if (!z80_active_o || pad_rdy_n) fail("Z80 not active in the third session");
`ifdef GATE
        // /IRQ: the Z80 (EI, mode 0) must read $FF on the acknowledge and
        // run the handler at $0038 once; the bus data then is not $FF.
        if (mem[16'h3020] !== 8'h00) fail("interrupt handler ran with /IRQ high");
        // Both switches off (the run-time inputs; the gate build's
        // parameters are 0): neither line may reach the Z80.
        irq_n = 0; nmi_n = 0; wait_cycles(30);
        if (mem[16'h3020] !== 8'h00) fail("Z80 took /IRQ with switch S1-4 off");
        if (mem[16'h3021] !== 8'h00) fail("Z80 took /NMI with switch S1-3 off");
        irq_n = 1; nmi_n = 1; wait_cycles(4);
        int_en = 1; nmi_en = 1; wait_cycles(8);
        if (mem[16'h3020] !== 8'h00 || mem[16'h3021] !== 8'h00) fail("turning the switches on with both lines high interrupted the Z80");
        $display("switches off: /IRQ and /NMI held low for 30 cycles, no interrupt");
        irq_n = 0;
        for (k = 0; k < 60 && mem[16'h3020] !== 8'hA5; k = k + 1) wait_cycles(1);
        irq_n = 1;
        if (mem[16'h3020] !== 8'hA5) fail("Z80 did not take /IRQ (handler at $0038 did not run)");
        else $display("Z80 took /IRQ after %0d cycles", k);
        // /NMI: one falling edge, handler at $0066
        wait_cycles(8);
        if (mem[16'h3021] !== 8'h00) fail("NMI handler ran without an /NMI edge");
        nmi_n = 0; wait_cycles(2); nmi_n = 1;
        for (k = 0; k < 60 && mem[16'h3021] !== 8'h3C; k = k + 1) wait_cycles(1);
        if (mem[16'h3021] !== 8'h3C) fail("Z80 did not take /NMI (handler at $0066 did not run)");
        else $display("Z80 took /NMI after %0d cycles", k);
        wait_cycles(8);
        if (!z80_active_o || pad_rdy_n) fail("Z80 not active after the interrupts");
`endif
        reset_n = 0;
        wait_cycles(2);
        if (!pad_dma_n || !pad_rdy_n || card_drives || card_floats || drv_rw_low || drv_d_en) fail("bus not released by reset");
        reset_n = 1;
        @(posedge clk); cfg = 1; repeat (2) @(posedge clk); cfg = 0;
        wait_cycles(4);
        if (!pad_dma_n || z80_active_o) fail("Z80 active after reset");

        $display("6502 refresh cycles: %0d; longest stretch without a 6502 clock: %0d cycles (REFRESH_MAX %0d)",
                 refresh_cycles, max_unclocked, REFRESH_MAX);
        $display("/DMA moved at most %0.0f ns into PHI1; card address settled at most %0.0f ns (limit %0.0f), R/W %0.0f ns (limit %0.0f)",
                 max_dma_ns, max_addr_ns, ADDR_LIMIT_NS, max_rw_ns, RW_LIMIT_NS);
`ifdef BRIDGE
        $display("card read data sampled %0.0f to %0.0f ns into PHI0", rd_sample_min, rd_sample_max);
        if (rd_sample_min < 400.0 || rd_sample_max > 480.0) fail("card read data not sampled late in PHI0");
`endif
        if (max_unclocked > REFRESH_MAX + 1) fail("6502 left unclocked too long");
        if (refresh_cycles < 10) fail("too few 6502 refresh cycles");
        if (c0_hits != 0) fail($sformatf("%0d accesses to $C0xx", c0_hits));
        if (c4_writes != 5) fail($sformatf("%0d writes to $C4xx, expected 5", c4_writes));
        if (mem[16'h3000] !== 8'h5A || mem[16'h0001] !== 8'h34 ||
            mem[16'hBFFF] !== 8'h77 || mem[16'hD000] !== 8'h77)
            fail("Z80 writes did not land");
        if (s_idx != 9) fail("6502 script did not finish");

        if (errors == 0) $display("Z80 SOFTCARD RESULT: PASS");
        else $display("Z80 SOFTCARD RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

    initial begin
        #20_000_000;
        $display("ERROR: timeout (s_idx=%0d)", s_idx);
        $display("Z80 SOFTCARD RESULT: FAIL");
        $finish;
    end

endmodule
