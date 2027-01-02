#!/usr/bin/env bash
# apple_bus ADDR_FABRIC_STAGE against the file from a git revision
# (tb_addr_stage.sv). Usage: sim/apple_bus/run.sh [git-rev, default 4d383519,
# the last revision without the parameter]. Env: OUT work dir, DUT (a file to
# test in place of the working tree's), SEEDS. Verilator >= 5.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
REV="${1:-4d383519}"
OUT="${OUT:-${TMPDIR:-/tmp}/apple_bus_stage}"
DUT="${DUT:-$REPO/boards/a2mega/hdl/bus/apple_bus.sv}"
mkdir -p "$OUT"
git -C "$REPO" show "$REV:boards/a2mega/hdl/bus/apple_bus.sv" | sed 's/^module apple_bus /module apple_bus_old /' > "$OUT/apple_bus_old.sv"
verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -O3 -j 4 \
    --top-module tb_addr_stage --Mdir "$OUT/obj" -o Vtb \
    "$REPO/hdl/bus/a2bus_if.sv" "$REPO/hdl/bus/a2bus_timing.sv" "$REPO/hdl/bus/apple_timer.sv" \
    "$REPO/hdl/bus/gs_detector.sv" "$REPO/hdl/support/cdc_2ff.sv" "$REPO/hdl/support/cdc.sv" \
    "$REPO/hdl/support/cdc_denoise.sv" \
    "$OUT/apple_bus_old.sv" "$DUT" "$HERE/tb_addr_stage.sv" \
    > "$OUT/verilate.log" 2>&1 || { echo "verilator build failed, see $OUT/verilate.log"; grep -A6 "%Error" "$OUT/verilate.log" | head -30; exit 1; }
: > "$OUT/run.log"; n=0
for s in ${SEEDS:-3 17 41}; do for gs in 0 1; do
    n=$((n+1)); echo "== seed $s sw_gs $gs" | tee -a "$OUT/run.log"
    "$OUT/obj/Vtb" +seed=$s +gs=$gs | grep -E "MISMATCH|STALE|FINAL|RESULT" | tee -a "$OUT/run.log"
done; done
[ "$(grep -c 'ADDR STAGE RESULT: PASS' "$OUT/run.log")" = "$n" ] || { echo "ADDR STAGE FAILED"; exit 1; }
echo "ADDR STAGE OK"
