#!/usr/bin/env bash
# Scan-out line fetch under CPU screen-write load on the a2mega PSRAM spine
# (the GS/OS 8-line-stale band, 2026-12-12). See the header of tb_fb_starve.sv.
#
# Usage: boards/a2mega/hdl/memory/sim/run_fb_starve_sim.sh [plusargs...]
#   COALESCE=0|1   apple_memory SHADOW_WR_COALESCE (default 1)
#   BOOST=0|1      1 = the line fetch is lifted over the pixel writes while it
#                  is short of lead (default, as top.sv), 0 = static priority
#   LEAD=<n>       framebuffer_1080p FETCH_URGENT_LEAD (default 2, as top.sv)
#   MERGE=1|2|4    hyperram_ports WIDE_MERGE: pixel-write requests per
#                  transaction (default 4 = up to 16 words, as top.sv)
#   ABOVE=<n>      hyperram_ports BOOST_ABOVE (default 4, as top.sv: over the
#                  pixel writes only; 2 = over the shadow writes too)
#   P25=1          the a2p25 IIgs core's framebuffer and raster (4 line banks,
#                  2088 x 1111 at 138.857 MHz); a stale row is then line L-4
#   +WR_FAST=<n>   clk cycles per write in the fast phase (default 53)
#   +PATTERN=<n>   0 address order (default), 1 column-major 16-bit stores
#                  (a compiled tile routine; the two slots do not merge these),
#                  2 the same cells line by line
# Expect at the defaults: 0 rows_bad, 0 pixel words dropped and 0 shadow_drop
# in every phase and pattern. The faults show with MERGE=1: BOOST=0 +PATTERN=1
# gives 378 rows_bad in the "fast writes" phase (every wrong sample is line
# L-8, as COALESCE=0 did on 12-12), and BOOST=1 trades them for dropped pixel
# words. With MERGE=4 the spine has room and neither happens.
# Env: OUT work dir, default ${TMPDIR:-/tmp}/fb_starve_sim. Requires Verilator >= 5.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../../../../.." && pwd)"
CO="${COALESCE:-1}"
BOOST="${BOOST:-1}"
LEAD="${LEAD:-2}"
ABOVE="${ABOVE:-4}"
P25="${P25:-0}"; P25DEF=""; [ "$P25" = 1 ] && P25DEF="-DP25"
MERGE="${MERGE:-4}"
OUT="${OUT:-${TMPDIR:-/tmp}/fb_starve_sim}/co${CO}_b${BOOST}_l${LEAD}_a${ABOVE}_m${MERGE}_p25${P25}"
mkdir -p "$OUT"
verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -O3 \
    -DSTRETCH_PCT=5 -DCOALESCE=$CO -DBOOST=$BOOST -DURGENT_LEAD=$LEAD -DABOVE=$ABOVE $P25DEF -DMERGE=$MERGE \
    --top-module tb_fb_starve --Mdir "$OUT" -o Vtb_fb_starve \
    "$REPO/hdl/bus/a2bus_if.sv" "$REPO/hdl/memory/a2mem_if.sv" "$REPO/hdl/memory/mem_port_if.sv" \
    "$REPO/hdl/video/video_control_if.sv" "$REPO/hdl/video/pixel_stream_if.sv" \
    "$REPO/hdl/video/vgc_gen.sv" "$REPO/hdl/video/framebuffer_writer.sv" \
    "$REPO/hdl/video/framebuffer_1080p.sv" \
    "$REPO/hdl/hyperram/hyperram_ports.sv" "$REPO/hdl/hyperram/hyperram_ports_if.sv" \
    "$REPO/boards/a2mega/hdl/memory/apple_memory.sv" \
    "$REPO/boards/a2mega/hdl/esp32/sim/hr_ctrl_model.sv" "$HERE/tb_fb_starve.sv" \
    > "$OUT/verilate.log" 2>&1 || { echo "verilator build failed, see $OUT/verilate.log"; tail -20 "$OUT/verilate.log"; exit 1; }
"$OUT/Vtb_fb_starve" "$@"
