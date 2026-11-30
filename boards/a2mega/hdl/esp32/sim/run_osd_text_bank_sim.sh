#!/usr/bin/env bash
# The ESP32's menu/console text through the Apple II text renderer by the
# video-bank mechanism (a2mega PSRAM-spine cores). Two benches:
#
#   rtl   tb_osd_text_bank.sv (Verilator): osd_text_bank_writer, the a2mega
#         apple_memory, hyperram_ports with the a2mega port map and
#         apple_video_gen over a behavioural memory (hr_ctrl_model.sv).
#         Bank contents, what the renderer fetches and shows, slot write
#         storms against the shadow FIFO.
#   hr    test_osd_text_bank_hr.sv (iverilog): the copier and the debug
#         reader on port 6 over the real hyperram_ctrl + PHY against the
#         APS6408L model, with the harness of boards/a2p25/tests.
#
# Usage: boards/a2mega/hdl/esp32/sim/run_osd_text_bank_sim.sh [rtl|hr|all]
# Env: OUT           work dir, default ${TMPDIR:-/tmp}/osd_text_bank_sim
#      GOWIN_SIMLIB  GW5A simulation primitives (hr), default the macOS IDE path
# Requires Verilator >= 5 (rtl) and iverilog (hr).
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../../../../.." && pwd)"
OUT="${OUT:-${TMPDIR:-/tmp}/osd_text_bank_sim}"
SUITE="${1:-all}"
GOWIN_SIMLIB="${GOWIN_SIMLIB:-/Applications/GowinIDE.app/Contents/Resources/Gowin_EDA/IDE/simlib/gw5a/prim_sim.v}"
mkdir -p "$OUT"
rc=0

if [[ "$SUITE" == "rtl" || "$SUITE" == "all" ]]; then
    SRC=( "$REPO/hdl/bus/a2bus_if.sv" "$REPO/hdl/memory/a2mem_if.sv" "$REPO/hdl/memory/mem_port_if.sv"
          "$REPO/hdl/video/video_control_if.sv" "$REPO/hdl/video/pixel_stream_if.sv"
          "$REPO/hdl/video/apple_video_gen.sv"
          "$REPO/hdl/hyperram/hyperram_ports.sv" "$REPO/hdl/hyperram/hyperram_ports_if.sv"
          "$REPO/boards/a2mega/hdl/memory/apple_memory.sv"
          "$REPO/boards/a2mega/hdl/esp32/ddr3_debug_reader.sv"
          "$REPO/boards/a2mega/hdl/esp32/osd_text_bank_writer.sv"
          "$HERE/hr_ctrl_model.sv" "$HERE/tb_osd_text_bank.sv" )
    if verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -O3 \
            --top-module tb_osd_text_bank --Mdir "$OUT/obj" -o Vtb_osd_text_bank \
            "${SRC[@]}" > "$OUT/verilate.log" 2>&1; then
        # apple_video_gen and the bench read video.hex from the working directory
        ( cd "$REPO/hdl/video" && "$OUT/obj/Vtb_osd_text_bank" ) | tee "$OUT/rtl.log"
        grep -q "OSD_TEXT_BANK PASS" "$OUT/rtl.log" || rc=1
    else
        echo "verilator build failed, see $OUT/verilate.log"; tail -20 "$OUT/verilate.log"; rc=1
    fi
fi

if [[ "$SUITE" == "hr" || "$SUITE" == "all" ]]; then
    T="$REPO/boards/a2p25/tests"
    if [[ ! -f "$GOWIN_SIMLIB" ]]; then
        echo "hr suite skipped: GOWIN_SIMLIB not found ($GOWIN_SIMLIB)"
    else
        rm -f "$OUT/osd_hr.vvp"
        iverilog -g2012 -Wno-timescale -Wno-implicit-dimensions -DXCCELA_DEVICE -s test_osd_text_bank_hr -o "$OUT/osd_hr.vvp" \
            "$GOWIN_SIMLIB" "$REPO/hdl/hyperram/hyperram_ctrl.sv" "$REPO/hdl/hyperram/hyperram_phy_gw5a.sv" \
            "$REPO/hdl/hyperram/hyperram_ports.sv" "$T/sim_models/aps6408l_model.sv" "$T/test_hyperram_harness.sv" \
            "$REPO/boards/a2mega/hdl/esp32/ddr3_debug_reader.sv" "$REPO/boards/a2mega/hdl/esp32/osd_text_bank_writer.sv" \
            "$HERE/test_osd_text_bank_hr.sv" > "$OUT/iverilog.log" 2>&1
        if [[ -f "$OUT/osd_hr.vvp" ]]; then
            vvp -n "$OUT/osd_hr.vvp" +BOARD_DLY_PS=2000 2>&1 | grep -v 'Timing checks' | tee "$OUT/hr.log"
            grep -q "OSD_TEXT_BANK_HR PASS" "$OUT/hr.log" || rc=1
        else
            echo "iverilog build failed, see $OUT/iverilog.log"; grep -v 'Timing checks' "$OUT/iverilog.log" | tail -20; rc=1
        fi
    fi
fi
exit $rc
