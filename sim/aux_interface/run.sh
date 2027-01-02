#!/usr/bin/env bash
# Lockstep check for aux_interface's FIFO_IN_BSRAM (see the header of
# tb_aux_fifo_equiv.sv): the file from a git revision against the working
# tree's with the parameter 0 and 1.
# Usage: sim/aux_interface/run.sh [git-rev of the reference, default 188c9406,
# the last commit before the parameter existed]
# Env: OUT work dir, SEEDS, AIF (a file to test in place of the working
# tree's, for negative controls), CFGS. Requires Verilator >= 5.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
REV="${1:-188c9406}"
OUT="${OUT:-${TMPDIR:-/tmp}/aux_fifo_equiv}"
SEEDS="${SEEDS:-3 17 101}"
AIF="${AIF:-$REPO/hdl/displayport/auxch/aux_interface.v}"
CFGS="${CFGS:-1,0}"          # RX_GATED,ABORTS pairs; "1,0" is how aux_channel drives it
mkdir -p "$OUT"
git -C "$REPO" show "$REV:hdl/displayport/auxch/aux_interface.v" \
    | sed 's/^module aux_interface /module aux_interface_old /' > "$OUT/aux_interface_old.v"
grep -q '^module aux_interface_old ' "$OUT/aux_interface_old.v" || { echo "could not extract $REV"; exit 1; }
rc=0
for cfg in $CFGS; do
    g=${cfg%,*}; a=${cfg#*,}; d="$OUT/g${g}a${a}"; mkdir -p "$d"
    verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -O3 -GRX_GATED=$g -GABORTS=$a \
        --top-module tb_aux_fifo_equiv --Mdir "$d" -o Vtb \
        "$AIF" "$OUT/aux_interface_old.v" "$REPO/sim/doc5503/dpb_behav.sv" "$HERE/tb_aux_fifo_equiv.sv" \
        > "$d/verilate.log" 2>&1 || { echo "verilator build failed, see $d/verilate.log"; grep -A6 "%Error" "$d/verilate.log" | head -30; rc=1; continue; }
    for s in $SEEDS; do
        "$d/Vtb" +verilator+seed+$s | grep -E "MISMATCH|FINAL|RESULT" | tee "$d/run_$s.log"
        grep -q "AUX FIFO EQUIV RESULT: PASS" "$d/run_$s.log" || rc=1
    done
done
[ $rc = 0 ] && echo "AUX FIFO EQUIV OK" || echo "AUX FIFO EQUIV FAILED"
exit $rc
