#!/usr/bin/env bash
# hyperram_ports merged wide writes against a reference memory (see the
# header of tb_wide_merge.sv). Runs WIDE_MERGE 4, 2 and 1.
# Usage: sim/hyperram_ports/run.sh [+verilator+seed+<n>]
# Env: OUT work dir, default ${TMPDIR:-/tmp}/hr_ports_wide_merge. Requires Verilator >= 5.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
OUT="${OUT:-${TMPDIR:-/tmp}/hr_ports_wide_merge}"
rc=0
for m in 4 2 1; do
    mkdir -p "$OUT/m$m"
    verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -O3 -GMERGE=$m \
        --top-module tb_wide_merge --Mdir "$OUT/m$m" -o Vtb_wide_merge \
        "$REPO/hdl/hyperram/hyperram_ports.sv" \
        "$REPO/boards/a2mega/hdl/esp32/sim/hr_ctrl_model.sv" "$HERE/tb_wide_merge.sv" \
        > "$OUT/m$m/verilate.log" 2>&1 || { echo "verilator build failed, see $OUT/m$m/verilate.log"; tail -20 "$OUT/m$m/verilate.log"; rc=1; continue; }
    echo "== WIDE_MERGE $m"
    "$OUT/m$m/Vtb_wide_merge" "$@" | grep -v "^- " | tee "$OUT/m$m/run.log"
    grep -q "WIDE_MERGE PASS" "$OUT/m$m/run.log" || rc=1
done
exit $rc
