#!/usr/bin/env bash
# The deferred-decimal bench (tb_gs_dd.sv): the fast core F65C816 against the stock core
# P65C816 on the same pins and against a model of decimal ADC / SBC, with an interrupt, a
# reset, ABORT or a refused step enable in the step after a decimal instruction, and every
# kind of instruction following one.  See the header of tb_gs_dd.sv for what is checked and
# what is counted; a run that did not exercise one of the required cases fails, and so does a
# run in which one of the fast core's own checks printed a line (an "ERROR ..." stops the run;
# a "... MISMATCH @..." only prints, so the log is searched for it).
#
# Usage: boards/a2mega/hdl/twgs/sim/dd/run_gs_dd_sim.sh
# Env: OUT   work dir, default ${TMPDIR:-/tmp}/gs_dd_sim
#      FAST  directory of the fast core's sources, default ../../fast (another copy of the
#            core can be put to the bench without touching this one)
#      CLKS  clks per run, default 4000000
#      JOBS  processes at a time, default 6 (the two builds are made at once: 2 or more)
# Two builds, as the board has the core (microcode rows in block RAM, eight step-enable
# copies, a step every second clk at most) and with the microcode in LUTs and four copies (a
# step in every clk is then allowed); six runs.  Requires Verilator >= 5 (timing support).
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
TWGS="$(cd "$HERE/../.." && pwd)"
CORE="$TWGS/65C816"
FAST="${FAST:-$TWGS/fast}"
OUT="${OUT:-${TMPDIR:-/tmp}/gs_dd_sim}"
CLKS="${CLKS:-4000000}"
JOBS="${JOBS:-6}"
case "$JOBS" in ''|*[!0-9]*) echo "JOBS must be a number"; exit 1 ;; esac
[[ "$JOBS" -lt 2 ]] && JOBS=2
mkdir -p "$OUT"

FILES=( "$CORE/P65C816_pkg.sv" "$CORE/mcode.sv" "$CORE/bit_adder.v" "$CORE/adder4.v"
        "$CORE/BCDAdder.v" "$CORE/AddSubBCD.sv" "$CORE/ALU.sv" "$CORE/AddrGen.sv" "$CORE/P65C816.sv"
        "$FAST/F65C816_pkg.sv" "$FAST/mcode.sv" "$FAST/AddSubBCD.sv" "$FAST/ALU.sv" "$FAST/AddrGen.sv"
        "$FAST/AddrBus.sv" "$FAST/F65C816.sv" "$HERE/tb_gs_dd.sv" )
build() {   # name, extra verilator args...
    local name="$1"; shift
    verilator --binary --timing -j "$((JOBS / 2))" -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -O3 \
        --top-module tb_gs_dd --Mdir "$OUT/obj_$name" -o Vtb_gs_dd "$@" "${FILES[@]}" > "$OUT/verilate_$name.log" 2>&1
}
build rom +define+F65C816_MCODE_ROM -GCEX=8 & p1=$!
build lut -GCEX=4 & p2=$!
bfail=0
wait $p1 || { echo "verilator FAILED (rom) - see $OUT/verilate_rom.log"; grep -E "%Error|error:" "$OUT/verilate_rom.log" | head -20; bfail=1; }
wait $p2 || { echo "verilator FAILED (lut) - see $OUT/verilate_lut.log"; grep -E "%Error|error:" "$OUT/verilate_lut.log" | head -20; bfail=1; }
[[ $bfail -ne 0 ]] && exit 1

NAMES=()
run() {     # name, build, args...
    local name="$1" bld="$2"; shift 2
    while [[ "$(jobs -rp | wc -l)" -ge "$JOBS" ]]; do sleep 1; done
    NAMES+=( "$name" )
    ( "$OUT/obj_$bld/Vtb_gs_dd" "+clks=$CLKS" "$@" > "$OUT/$name.log" 2>&1 ) &
}
run two_clk   rom +seed=11 +gap=0            # the board's step: every second clk
run gap1      rom +seed=12 +gap=1
run gap3_rdy  rom +seed=13 +gap=3 +rdy
run held      rom +seed=14 +gap=0 +held      # the data bus steady through the step
run every_clk lut +seed=15 +every            # a step in every clk
run lut_rdy   lut +seed=16 +gap=2 +rdy
wait

fail=0
for n in "${NAMES[@]}"; do
    if grep -q '^PASS$' "$OUT/$n.log"; then res=PASS; else res=FAIL; fail=1; fi
    # the fast core's own checks (F65C816.sv: PCDec, NAF, NST_OUT, NA_OUT, twoCls) print and go on
    nmis="$(grep -c 'MISMATCH' "$OUT/$n.log")"
    if [[ "$nmis" -ne 0 ]]; then res=FAIL; fail=1; fi
    echo "== $n: $res"
    grep -E '^---- ' "$OUT/$n.log"
    if [[ "$nmis" -ne 0 ]]; then
        echo "$nmis lines of the core's own checks (MISMATCH), first:"; grep -m 3 'MISMATCH' "$OUT/$n.log"
    fi
    if [[ $res == FAIL ]]; then grep -E "^ERROR|^NOT EXERCISED|%Error" "$OUT/$n.log" | head -12; fi
done
if [[ $fail -eq 0 ]]; then echo "PASS"; else echo "FAIL"; fi
exit $fail
