#!/bin/sh
# apple_memory shadow-write option equivalence (see tb_prestore_equiv.sv):
# the module from a git revision, options off, against the working tree's
# with every combination of SHADOW_WR_PRESTORE and SHADOW_WR_ADDR_REG.
# Usage: sim/apple_memory/run.sh [git-rev, default 2cbf092d = before ADDR_REG]
# Env: SEEDS, MEM (a module file to test in place of the working tree's, for
# negative controls), CFGS. Requires Verilator.
set -e
cd "$(dirname "$0")"
REV="${1:-2cbf092d}"
MEM="${MEM:-../../boards/a2mega/hdl/memory/apple_memory.sv}"
mkdir -p obj_dir
git show "$REV:boards/a2mega/hdl/memory/apple_memory.sv" \
    | sed 's/^module apple_memory /module apple_memory_old /' > obj_dir/apple_memory_old.sv
grep -q '^module apple_memory_old ' obj_dir/apple_memory_old.sv || { echo "could not extract $REV"; exit 1; }
: > prestore_equiv_run.log
n=0
for cfg in ${CFGS:-00 10 01 11}; do
    p=${cfg%?}; a=${cfg#?}
    verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -j 4 -GPRESTORE=$p -GADDR_REG=$a \
        --top-module tb_prestore_equiv -Mdir obj_dir/c$cfg -o tb_prestore_equiv \
        ../../hdl/bus/a2bus_if.sv ../../hdl/memory/a2mem_if.sv ../../hdl/memory/mem_port_if.sv \
        "$MEM" obj_dir/apple_memory_old.sv tb_prestore_equiv.sv > build.log 2>&1 || { tail -30 build.log; exit 1; }
    for s in ${SEEDS:-7 11 23 42 99}; do
        n=$((n + 1))
        ./obj_dir/c$cfg/tb_prestore_equiv +seed=$s | tee -a prestore_equiv_run.log | grep -E "MISMATCH|FINAL|RESULT" | sed "s/^/prestore=$p addr_reg=$a seed=$s: /"
    done
done
[ "$(grep -c 'RESULT: PASS' prestore_equiv_run.log)" = "$n" ] || { echo FAILED; exit 1; }
echo "SHADOW WRITE EQUIV OK"
