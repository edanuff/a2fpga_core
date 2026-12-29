#!/bin/sh
# Z80 SoftCard bench (hdl/softcard/z80_softcard.sv). Requires Verilator.
# The Z80 is the pin-timing stand-in t80s_pin_model.sv, not the T80 core.
set -e
cd "$(dirname "$0")"
verilator --binary --timing -Wno-WIDTHTRUNC -Wno-WIDTHEXPAND -Wno-UNSIGNED \
    -Wno-CASEINCOMPLETE -Wno-TIMESCALEMOD -Wno-fatal -j 4 \
    --top-module tb_z80_softcard -o tb_z80_softcard \
    ../../hdl/bus/a2bus_if.sv ../../hdl/slots/slot_if.sv \
    ../../hdl/softcard/z80_softcard.sv t80s_pin_model.sv tb_z80_softcard.sv
./obj_dir/tb_z80_softcard | tee z80_softcard_run.log
grep -q "Z80 SOFTCARD RESULT: PASS" z80_softcard_run.log
# again with a 6502 refresh forced after every second card cycle
verilator --binary --timing -Wno-WIDTHTRUNC -Wno-WIDTHEXPAND -Wno-UNSIGNED \
    -Wno-CASEINCOMPLETE -Wno-TIMESCALEMOD -Wno-fatal -j 4 -GREFRESH_MAX=2 \
    --Mdir obj_dir_forced --top-module tb_z80_softcard -o tb_z80_softcard \
    ../../hdl/bus/a2bus_if.sv ../../hdl/slots/slot_if.sv \
    ../../hdl/softcard/z80_softcard.sv t80s_pin_model.sv tb_z80_softcard.sv
./obj_dir_forced/tb_z80_softcard | tee z80_softcard_forced_run.log
grep -q "Z80 SOFTCARD RESULT: PASS" z80_softcard_forced_run.log
