#!/bin/sh
# z80_bus_trace.sv: run.sh's testbench with the trace beside the card; every
# recorded cycle is compared with the bench's own record of the bus. The
# second run dips the R/W pin in the middle of some card reads and the trace
# must show it. Requires Verilator.
set -e
cd "$(dirname "$0")"
verilator --binary --timing -DTRACE -Wno-WIDTHTRUNC -Wno-WIDTHEXPAND -Wno-UNSIGNED \
    -Wno-CASEINCOMPLETE -Wno-TIMESCALEMOD -Wno-fatal -j 4 \
    --Mdir obj_dir_trace --top-module tb_z80_softcard -o tb_z80_softcard \
    ../../hdl/bus/a2bus_if.sv ../../hdl/slots/slot_if.sv \
    ../../hdl/softcard/z80_softcard.sv ../../hdl/softcard/z80_bus_trace.sv \
    t80s_pin_model.sv tb_z80_softcard.sv
for a in "" "+rwfault"; do
    ./obj_dir_trace/tb_z80_softcard $a | tee z80_bus_trace_run.log
    grep -q "Z80 SOFTCARD RESULT: PASS" z80_bus_trace_run.log
    grep -q "TRACE RESULT: PASS" z80_bus_trace_run.log
done
