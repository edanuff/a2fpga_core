#!/usr/bin/env bash
# Lockstep check for hyperram_ctrl's SHORT_ENABLES (see the header of
# tb_short_enables_equiv.sv): the controller from a git revision against the
# working tree's with the parameter 0 and 1.
# Usage: sim/hyperram_ctrl/run.sh [git-rev, default 2cbf092d = before the parameter]
# Env: OUT work dir, SEEDS, CTRL (a controller file to test in place of the
# working tree's, for negative controls). Requires Verilator >= 5.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
REV="${1:-2cbf092d}"
OUT="${OUT:-${TMPDIR:-/tmp}/hr_ctrl_short_enables}"
SEEDS="${SEEDS:-3 17 101}"
CTRL="${CTRL:-$REPO/hdl/hyperram/hyperram_ctrl.sv}"
mkdir -p "$OUT"
git -C "$REPO" show "$REV:hdl/hyperram/hyperram_ctrl.sv" \
    | sed 's/^module hyperram_ctrl /module hyperram_ctrl_old /' > "$OUT/hyperram_ctrl_old.sv"
grep -q '^module hyperram_ctrl_old ' "$OUT/hyperram_ctrl_old.sv" || { echo "could not extract $REV"; exit 1; }
rc=0
# PROTOCOL 0 = HyperBus (a2p25), 1 = Xccela, 2 = detect at boot
for cfg in "0 1 0" "0 0 0" "0 1 1" "1 1 0" "2 1 0"; do
    set -- $cfg; p=$1; c=$2; r=$3; d="$OUT/p${p}c${c}r${r}"; mkdir -p "$d"
    verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -O3 \
        -GPROTOCOL=$p -GCAL_ENABLE=$c -GHS_RETIME=$r \
        --top-module tb_short_enables_equiv --Mdir "$d" -o Vtb \
        "$CTRL" "$OUT/hyperram_ctrl_old.sv" "$HERE/phy_stub.sv" "$HERE/tb_short_enables_equiv.sv" \
        > "$d/verilate.log" 2>&1 || { echo "verilator build failed, see $d/verilate.log"; tail -20 "$d/verilate.log"; rc=1; continue; }
    for s in $SEEDS; do
        "$d/Vtb" +verilator+seed+$s | grep -E "MISMATCH|FINAL|RESULT" | tee "$d/run_$s.log"
        grep -q "SHORT ENABLES EQUIV RESULT: PASS" "$d/run_$s.log" || rc=1
    done
done
[ $rc = 0 ] && echo "SHORT ENABLES EQUIV OK" || echo "SHORT ENABLES EQUIV FAILED"
exit $rc
