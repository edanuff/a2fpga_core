#!/usr/bin/env bash
# Lockstep check of framebuffer_1080p's WR_FIFO_BEATS (see the header of
# tb_wr_fifo_equiv.sv).
# Usage: sim/framebuffer_1080p/run_wr_fifo.sh [git-rev of the reference,
#        default 752ea21a, the last commit before the parameter existed]
# Env: OUT work dir, DUT (a file to test in place of the working tree's, for
# negative controls), CFGS ("merge,burst,overflow" triples). Verilator >= 5.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
REV="${1:-752ea21a}"
OUT="${OUT:-${TMPDIR:-/tmp}/fb_wr_fifo_equiv}"
DUT="${DUT:-$REPO/hdl/video/framebuffer_1080p.sv}"
CFGS="${CFGS:-4,0,0 4,1,0 1,0,0 1,1,0 4,1,1 1,1,1}"
mkdir -p "$OUT"
git -C "$REPO" show "$REV:hdl/video/framebuffer_1080p.sv" \
    | sed 's/^module framebuffer_1080p /module framebuffer_1080p_old /' > "$OUT/framebuffer_1080p_old.sv"
grep -q '^module framebuffer_1080p_old ' "$OUT/framebuffer_1080p_old.sv" || { echo "could not extract $REV"; exit 1; }
rc=0
for cfg in $CFGS; do
    IFS=, read -r m b o <<< "$cfg"; d="$OUT/m${m}b${b}o${o}"; mkdir -p "$d"
    verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -O3 \
        -GMERGE=$m -GBURST=$b -GOVERFLOW=$o \
        --top-module tb_wr_fifo_equiv --Mdir "$d" -o Vtb \
        "$REPO/hdl/memory/mem_port_if.sv" "$DUT" "$OUT/framebuffer_1080p_old.sv" \
        "$REPO/hdl/hyperram/hyperram_ports.sv" "$REPO/hdl/hyperram/hyperram_ports_if.sv" \
        "$REPO/boards/a2mega/hdl/esp32/sim/hr_ctrl_model.sv" "$HERE/tb_wr_fifo_equiv.sv" \
        > "$d/verilate.log" 2>&1 || { echo "verilator build failed, see $d/verilate.log"; grep -A6 "%Error" "$d/verilate.log" | head -30; rc=1; continue; }
    "$d/Vtb" | grep -E "MISMATCH|FINAL|RESULT" | tee "$d/run.log"
    grep -q "WR FIFO EQUIV RESULT: PASS" "$d/run.log" || rc=1
done
[ $rc = 0 ] && echo "WR FIFO EQUIV OK" || echo "WR FIFO EQUIV FAILED"
exit $rc
