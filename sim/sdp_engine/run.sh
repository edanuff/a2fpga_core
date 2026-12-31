#!/usr/bin/env bash
# sdp_engine PARITY_DB_DIRECT against the engine from git: see tb_sdp_parity.sv.
# Usage: sim/sdp_engine/run.sh [git-rev, default efda1dd3]
#   env OUT (work dir), SEEDS, ENG (file override for a negative control)
set -uo pipefail
cd "$(dirname "$0")"
ROOT=$(git rev-parse --show-toplevel)
REV="${1:-efda1dd3}"
OUT="${OUT:-${TMPDIR:-/tmp}/sdp_parity_sim}"; mkdir -p "$OUT"
ENG="${ENG:-$ROOT/hdl/displayport/audio/sdp_engine.v}"
SEEDS="${SEEDS:-3 17 101}"
git show "$REV:hdl/displayport/audio/sdp_engine.v" | python3 -c "
import re,sys
sys.stdout.write(re.sub(r'\bmodule sdp_engine\b','module sdp_engine_old',sys.stdin.read()))" > "$OUT/sdp_engine_old.v"
rc=0
for lanes in 2 1 4; do
    d="$OUT/l$lanes"; mkdir -p "$d"
    verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -O3 '-DCOMMA=,' -GLANES=$lanes \
        --top-module tb -Mdir "$d" -o Vtb tb_sdp_parity.sv "$OUT/sdp_engine_old.v" "$ENG" \
        > "$d/verilate.log" 2>&1 || { echo "verilator build failed, see $d/verilate.log"; grep -m8 "%Error" "$d/verilate.log"; rc=1; continue; }
    for s in $SEEDS; do
        "$d/Vtb" +verilator+seed+$s | grep -E "MISMATCH|FATAL|FINAL|RESULT" | tee "$d/run_$s.log"
        grep -q "SDP PARITY RESULT: PASS" "$d/run_$s.log" || rc=1
    done
done
[ $rc -eq 0 ] && echo "SDP PARITY EQUIV OK" || echo "SDP PARITY EQUIV FAILED"
exit $rc
