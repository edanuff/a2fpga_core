#!/usr/bin/env bash
# audio_strobe_div against the accumulator it replaces (tb_audio_strobe.sv).
# Env: OUT work dir, DUT (a file to test in place of the repo's). Verilator >= 5.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
OUT="${OUT:-${TMPDIR:-/tmp}/audio_strobe}"
DUT="${DUT:-$REPO/hdl/sound/audio_strobe_div.sv}"
mkdir -p "$OUT"
verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -O3 \
    --top-module tb_audio_strobe --Mdir "$OUT" -o Vtb "$DUT" "$HERE/tb_audio_strobe.sv" \
    > "$OUT/verilate.log" 2>&1 || { echo "verilator build failed, see $OUT/verilate.log"; grep -A6 "%Error" "$OUT/verilate.log" | head -20; exit 1; }
"$OUT/Vtb" | grep -E "MISMATCH|FINAL|RESULT" | tee "$OUT/run.log"
grep -q "AUDIO STROBE RESULT: PASS" "$OUT/run.log"
