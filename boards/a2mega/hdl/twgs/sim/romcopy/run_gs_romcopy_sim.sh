#!/usr/bin/env bash
# Bench of gs_accel_romcopy's reading of the machine's ROM version: see tb_gs_romcopy.sv.
# Usage: ./run_gs_romcopy_sim.sh      (OUT=<dir> to keep the build somewhere else)
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
TWGS="$(cd "$HERE/../.." && pwd)"
OUT="${OUT:-${TMPDIR:-/tmp}/gs_romcopy_sim}"
mkdir -p "$OUT"
verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -O3 --top-module tb_gs_romcopy \
    --Mdir "$OUT/obj" -o Vtb_gs_romcopy "$TWGS/gs_accel_romcopy.sv" "$HERE/tb_gs_romcopy.sv" \
    > "$OUT/verilate.log" 2>&1 || { echo "verilator FAILED - see $OUT/verilate.log"; grep -E "%Error|error:" "$OUT/verilate.log" | head -20; exit 1; }
"$OUT/obj/Vtb_gs_romcopy" 2>&1 | tee "$OUT/sim.log"
grep -q '^PASS$' "$OUT/sim.log"
