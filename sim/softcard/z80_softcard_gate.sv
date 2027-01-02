// z80_softcard_gate.sv - synthesis top for the gate-level bench (run_gate.sh)
//
// GowinSynthesis cannot take interface ports on a top module, so this wraps
// z80_softcard with plain ports. run_gate.sh synthesizes it together with
// the real T80 VHDL and simulates the resulting netlist under
// tb_z80_softcard.sv: Verilator cannot read the VHDL, but it can read the
// netlist. Never list this file in a board's .gprj.

module z80_softcard_gate #(
    parameter bit [7:0] ID = 8,
    parameter int REFRESH_MAX = 4
) (
    input         clk,
    input         system_reset_n,
    input         phi0,
    input         phi1_posedge,
    input         phi1_negedge,
    input         rw_n,
    input  [7:0]  data,
    input         data_in_strobe,
    input  [2:0]  slot,
    input  [7:0]  card_id,
    input         io_select_n,
    input         config_select_n,
    input         card_enable,
    input  [7:0]  a2_d_i,
    input         irq_n_i,
    input         nmi_n_i,
    input         int_en_i,
    input         nmi_en_i,
    output        dma_n_o,
    output        rdy_n_o,
    output        addr_dir_o,
    output        addr_oe_o,
    output [15:0] addr_o,
    output        rw_n_o,
    output        data_oe_o,
    output [7:0]  data_o,
    output        z80_active_o
);
    a2bus_if a2bus_if ();
    slot_if slot_if ();

    assign a2bus_if.clk_logic = clk;
    assign a2bus_if.system_reset_n = system_reset_n;
    assign a2bus_if.phi0 = phi0;
    assign a2bus_if.phi1_posedge = phi1_posedge;
    assign a2bus_if.phi1_negedge = phi1_negedge;
    assign a2bus_if.rw_n = rw_n;
    assign a2bus_if.data = data;
    assign a2bus_if.data_in_strobe = data_in_strobe;
    assign slot_if.slot = slot;
    assign slot_if.card_id = card_id;
    assign slot_if.io_select_n = io_select_n;
    assign slot_if.config_select_n = config_select_n;
    assign slot_if.card_enable = card_enable;

    z80_softcard #(.ID(ID), .ENABLE(1'b1), .REFRESH_MAX(REFRESH_MAX),
                   .INT_ENABLE(1'b0), .NMI_ENABLE(1'b0)) card (
        .a2bus_if(a2bus_if),
        .slot_if(slot_if),
        .a2_d_i(a2_d_i),
        .irq_n_i(irq_n_i),
        .nmi_n_i(nmi_n_i),
        .int_en_i(int_en_i),
        .nmi_en_i(nmi_en_i),
        .read_tap_i(4'd0),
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
endmodule
