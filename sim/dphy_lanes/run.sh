#!/usr/bin/env bash
# transceiver_bank_dphy with DP_LANES against the bank from git: see
# tb_dphy_lanes.sv. Uses Gowin's own SDPB model (set GOWIN_SIMLIB if the IDE
# is not in the default place).
# Usage: sim/dphy_lanes/run.sh [git-rev, default 0147af7d]
#   env OUT (work dir), SEEDS, BANK / SHIM (file overrides for negative controls)
set -uo pipefail
cd "$(dirname "$0")"
ROOT=$(git rev-parse --show-toplevel)
REV="${1:-0147af7d}"
LIB="${GOWIN_SIMLIB:-/Applications/GowinIDE.app/Contents/Resources/Gowin_EDA/IDE/simlib/gw5a/prim_sim.v}"
OUT="${OUT:-${TMPDIR:-/tmp}/dphy_lanes_sim}"; mkdir -p "$OUT"
BANK="${BANK:-$ROOT/boards/a2p25/hdl/dp/transceiver_bank_dphy.sv}"
SHIM="${SHIM:-$ROOT/boards/a2p25/hdl/dp/dp_dphy_tx.sv}"
SEEDS="${SEEDS:-3 17}"
for f in transceiver_bank_dphy dp_dphy_tx; do
    git show "$REV:boards/a2p25/hdl/dp/$f.sv" | python3 -c "
import re,sys
s=sys.stdin.read()
for m in ('transceiver_bank_dphy','dp_dphy_tx','dphy_sym_fifo_mem'):
    s=re.sub(r'\b'+m+r'\b', m+'_old', s)
sys.stdout.write(s)" > "$OUT/${f}_old.sv"
done
# only the SDPB model (and the GSR it refers to) out of the Gowin library
{ awk '/^module SDPB /,/^endmodule/' "$LIB"; awk '/^module GSR /,/^endmodule/' "$LIB"; } > "$OUT/sdpb.v"
ENC="$ROOT/hdl/displayport/gowin"
rc=0
#            REVERSE MAP POL LANES_C REGS
for cfg in "1 0 0 2 0" "1 0 0 2 1" "0 0 0 2 0" "1 0 5 2 0" "0 27 0 2 0" "1 0 0 1 0" "1 0 0 4 0"; do
    set -- $cfg
    d="$OUT/r$1_m$2_p$3_l$4_g$5"; mkdir -p "$d"
    verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -O3 '-DCOMMA=,' \
        -GREVERSE=$1 "-GMAP=8'd$2" "-GPOL=4'd$3" -GLANES_C=$4 -GREGS=$5 \
        --top-module tb -Mdir "$d" -o Vtb \
        tb_dphy_lanes.sv dphy_stub.sv "$OUT/transceiver_bank_dphy_old.sv" "$OUT/dp_dphy_tx_old.sv" \
        "$BANK" "$SHIM" "$ENC/lane_encoder_8b10b.v" "$ENC/enc_8b10b.v" "$ENC/benz_encode.v" "$OUT/sdpb.v" \
        > "$d/verilate.log" 2>&1 || { echo "verilator build failed, see $d/verilate.log"; grep -m8 "%Error" "$d/verilate.log"; rc=1; continue; }
    for s in $SEEDS; do
        "$d/Vtb" +verilator+seed+$s | grep -E "MISMATCH|FINAL|RESULT" | tee "$d/run_$s.log"
        grep -q "DPHY LANES RESULT: PASS" "$d/run_$s.log" || rc=1
    done
done
[ $rc -eq 0 ] && echo "DPHY LANES EQUIV OK" || echo "DPHY LANES EQUIV FAILED"
exit $rc
