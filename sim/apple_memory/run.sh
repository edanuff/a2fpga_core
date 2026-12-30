#!/bin/sh
# apple_memory SHADOW_WR_PRESTORE equivalence (see tb_prestore_equiv.sv).
# Requires Verilator. SEEDS overrides the seed list.
set -e
cd "$(dirname "$0")"
verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -j 4 \
    --top-module tb_prestore_equiv -Mdir obj_dir -o tb_prestore_equiv \
    ../../hdl/bus/a2bus_if.sv ../../hdl/memory/a2mem_if.sv ../../hdl/memory/mem_port_if.sv \
    ../../boards/a2mega/hdl/memory/apple_memory.sv tb_prestore_equiv.sv > build.log 2>&1 || { tail -30 build.log; exit 1; }
: > prestore_equiv_run.log
for s in ${SEEDS:-7 11 23 42 99}; do
    ./obj_dir/tb_prestore_equiv +seed=$s | tee -a prestore_equiv_run.log | grep -E "MISMATCH|FINAL|RESULT"
done
[ "$(grep -c 'RESULT: PASS' prestore_equiv_run.log)" = "$(echo ${SEEDS:-7 11 23 42 99} | wc -w | tr -d ' ')" ] || { echo FAILED; exit 1; }
echo "PRESTORE EQUIV OK"
