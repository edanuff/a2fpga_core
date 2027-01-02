#!/bin/sh
# hdl/sound/audio_out_dec.sv (decimate-first audio filter) against a bit-exact
# model of its arithmetic, and its frequency response beside the filter it
# replaces on the a2p25 (hdl/sound/audio_out.v over hdl/support/iir_filter.v).
# Requires Verilator and a Gowin install for the MULT12X12 model.
set -e
cd "$(dirname "$0")"
mkdir -p obj_dir_dec
if [ -z "${GOWIN_SIMLIB:-}" ]; then
    for app in /Applications/GowinIDE.app /Applications/GowinIDE*.app /opt/gowin /opt/Gowin* "$HOME"/gowin/*; do
        f="$app/Contents/Resources/Gowin_EDA/IDE/simlib/gw5a/prim_sim.v"
        [ -f "$f" ] || f="$app/IDE/simlib/gw5a/prim_sim.v"
        [ -f "$f" ] && GOWIN_SIMLIB="$f" && break
    done
fi
[ -f "${GOWIN_SIMLIB:-}" ] || { echo "GW5A prim_sim.v not found; set GOWIN_SIMLIB=/path/to/IDE/simlib/gw5a/prim_sim.v" >&2; exit 1; }
# only the two modules needed: the whole library does not lint under Verilator
awk '/^module GSR /{p=1} p{print; if(/^endmodule/) exit}' "$GOWIN_SIMLIB" > obj_dir_dec/gw5a_prims.v
awk '/^module MULT12X12 /{p=1} p{print; if(/^endmodule/) exit}' "$GOWIN_SIMLIB" >> obj_dir_dec/gw5a_prims.v
grep -q "^module MULT12X12" obj_dir_dec/gw5a_prims.v || { echo "MULT12X12 not found in $GOWIN_SIMLIB" >&2; exit 1; }
verilator ${VERILATOR_DEFS:-} --binary --timing -Wno-WIDTHTRUNC -Wno-WIDTHEXPAND -Wno-UNSIGNED -Wno-REALCVT -Wno-TIMESCALEMOD --timescale 1ns/1ps -Wno-fatal -j 4 \
    --Mdir obj_dir_dec --top-module tb_audio_out_dec -o tb_audio_out_dec \
    obj_dir_dec/gw5a_prims.v \
    ../../hdl/sound/audio_out_dec.sv \
    ../../hdl/support/iir_filter.v ../../hdl/sound/audio_out.v tb_audio_out_dec.sv
./obj_dir_dec/tb_audio_out_dec "$@" | tee audio_out_dec_run.log
grep -q "AUDIO OUT DEC RESULT: PASS" audio_out_dec_run.log
