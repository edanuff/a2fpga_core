//
// Behavioural model of the a2bridge CPLD (XC9572XL) on the a2n20v2 boards,
// for the Z80 SoftCard bridge bench (run_bridge.sh). It follows the CPLD
// source register for register:
//   - the host reads one of six sources chosen by host_sel while host_rd_n
//     is low (address high/low, data, slot strobes, DIP switches, control)
//   - a falling edge of host_wr_n latches host data into the register
//     host_sel names: address high (3), address low (2), data (1), anything
//     else the control register
//   - bus_address_oe_n / bus_data_oe_n turn the CPLD's bus drivers on
//   - control register bits are open drain: 0 pulls the line low.
//     0 R/W, 1 INH, 2 IRQ, 3 RDY, 4 DMA, 5 NMI, 6 RESET
// The bus side is split into in / out / drive instead of inout pins. Every
// output is TPD late.
//
`timescale 1ns/1ps

module a2bridge_model #(
    parameter real TPD = 10.0
) (
    input        host_rd_n,
    input        host_wr_n,
    input  [2:0] host_sel,
    input  [7:0] host_data_i,       // from the FPGA
    output [7:0] host_data_o,       // to the FPGA
    output       host_data_drv_o,   // the CPLD is driving the host port

    input        bus_data_oe_n,
    input        bus_address_oe_n,

    input  [15:0] bus_address_i,
    output [15:0] bus_address_o,
    output        bus_address_drv_o,
    input  [7:0]  bus_data_i,
    output [7:0]  bus_data_o,
    output        bus_data_drv_o,
    input  [6:0]  bus_gpio_i,       // the lines as they are on the bus
    output [6:0]  bus_gpio_o,       // 0 = pulled low by the CPLD

    input  [3:0]  sw
);

    reg [15:0] bus_address_out = 16'h0000;
    reg [7:0]  bus_data_out = 8'h00;
    reg [6:0]  bus_gpio_out = 7'h7F;

    wire [7:0] host_data_out =
        (host_sel == 3'b011) ? bus_address_i[15:8] :
        (host_sel == 3'b010) ? bus_address_i[7:0] :
        (host_sel == 3'b001) ? bus_data_i :
        (host_sel == 3'b100) ? 8'b0001_1100 :       // no sync, slot strobes high, m2sel/m2b0 low
        (host_sel == 3'b101) ? {4'b0, sw} :
        {1'b0, bus_gpio_i};

    always @(negedge host_wr_n) begin
        case (host_sel)
            3'b011: bus_address_out[15:8] <= host_data_i;
            3'b010: bus_address_out[7:0] <= host_data_i;
            3'b001: bus_data_out <= host_data_i;
            default: bus_gpio_out <= host_data_i[6:0];
        endcase
    end

    assign #(TPD) host_data_o = host_data_out;
    assign #(TPD) host_data_drv_o = !host_rd_n;
    assign #(TPD) bus_address_o = bus_address_out;
    assign #(TPD) bus_address_drv_o = !bus_address_oe_n;
    assign #(TPD) bus_data_o = bus_data_out;
    assign #(TPD) bus_data_drv_o = !bus_data_oe_n;
    assign #(TPD) bus_gpio_o = bus_gpio_out;

endmodule
