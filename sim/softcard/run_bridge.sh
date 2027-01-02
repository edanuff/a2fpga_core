#!/bin/sh
# Z80 SoftCard bench through the a2bridge CPLD path, as on the a2n20v2:
# the card, the real hdl/bus/apple_bus.sv with its bus-master path on, and
# a2bridge_model.sv. Requires Verilator. The Z80 is the pin-timing stand-in
# t80s_pin_model.sv, as in run.sh.
set -e
cd "$(dirname "$0")"
SRC="../../hdl/bus/a2bus_if.sv ../../hdl/bus/a2bus_control_if.sv ../../hdl/slots/slot_if.sv \
    ../../hdl/support/cdc.sv ../../hdl/support/cdc_denoise.sv ../../hdl/bus/apple_timer.sv \
    ../../hdl/bus/a2bus_timing.sv ../../hdl/bus/gs_detector.sv ../../hdl/bus/apple_bus.sv \
    ../../hdl/softcard/z80_softcard.sv t80s_pin_model.sv a2bridge_model.sv tb_z80_softcard.sv"
FLAGS="--binary --timing -Wno-WIDTHTRUNC -Wno-WIDTHEXPAND -Wno-UNSIGNED \
    -Wno-CASEINCOMPLETE -Wno-TIMESCALEMOD -Wno-fatal -j 4 -DBRIDGE \
    --top-module tb_z80_softcard -o tb_z80_softcard"
verilator $FLAGS --Mdir obj_dir_bridge $SRC
./obj_dir_bridge/tb_z80_softcard | tee z80_softcard_bridge_run.log
grep -q "Z80 SOFTCARD RESULT: PASS" z80_softcard_bridge_run.log
# again with a 6502 refresh forced after every second card cycle
verilator $FLAGS -GREFRESH_MAX=2 --Mdir obj_dir_bridge_forced $SRC
./obj_dir_bridge_forced/tb_z80_softcard | tee z80_softcard_bridge_forced_run.log
grep -q "Z80 SOFTCARD RESULT: PASS" z80_softcard_bridge_forced_run.log
