#!/usr/bin/env bash
# The ESP32's menu/console text through the Apple II text renderer by the
# video-bank mechanism (a2mega PSRAM-spine cores): osd_text_vram (Apple
# layout), osd_text_bank_mux, the a2mega apple_memory, hyperram_ports with
# the a2mega port map and apple_video_gen over a behavioural memory
# (hr_ctrl_model.sv). See the header of tb_osd_text_bank.sv for the cases.
#
# Usage: boards/a2mega/hdl/esp32/sim/run_osd_text_bank_sim.sh
# Env: OUT  work dir, default ${TMPDIR:-/tmp}/osd_text_bank_sim
# Requires Verilator >= 5 (timing support).
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../../../../.." && pwd)"
OUT="${OUT:-${TMPDIR:-/tmp}/osd_text_bank_sim}"
mkdir -p "$OUT"

SRC=( "$REPO/hdl/bus/a2bus_if.sv" "$REPO/hdl/memory/a2mem_if.sv" "$REPO/hdl/memory/mem_port_if.sv"
      "$REPO/hdl/video/video_control_if.sv" "$REPO/hdl/video/pixel_stream_if.sv"
      "$REPO/hdl/video/apple_video_gen.sv"
      "$REPO/hdl/hyperram/hyperram_ports.sv" "$REPO/hdl/hyperram/hyperram_ports_if.sv"
      "$REPO/boards/a2mega/hdl/memory/apple_memory.sv"
      "$REPO/boards/a2mega/hdl/esp32/ddr3_debug_reader.sv"
      "$REPO/boards/a2mega/hdl/esp32/osd_text_vram.sv"
      "$REPO/boards/a2mega/hdl/esp32/osd_text_bank_mux.sv"
      "$HERE/hr_ctrl_model.sv" "$HERE/tb_osd_text_bank.sv" )

verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -O3 \
    --top-module tb_osd_text_bank --Mdir "$OUT/obj" -o Vtb_osd_text_bank \
    "${SRC[@]}" > "$OUT/verilate.log" 2>&1 || { echo "verilator build failed, see $OUT/verilate.log"; tail -20 "$OUT/verilate.log"; exit 1; }

# apple_video_gen and the bench read video.hex from the working directory
( cd "$REPO/hdl/video" && "$OUT/obj/Vtb_osd_text_bank" ) | tee "$OUT/run.log"
grep -q "OSD_TEXT_BANK PASS" "$OUT/run.log"
