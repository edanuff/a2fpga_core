#!/bin/sh
# doc_fetch_cache_ram (tags in block RAM) against doc_fetch_cache, on the
# tb_fetch_cache bench, under Verilator (dpb_behav.sv models the DPB).
# For every seed: neither cache may deliver a stale byte, and both must see
# the same requests and hits in phase 1. The negative control (+noflush) must
# produce stale bytes on at least one seed for each cache.
set -e
cd "$(dirname "$0")"
SEEDS="${SEEDS:-1 2 3 5 7 11 23 42 77 99 123 500}"
echo 'module GSR(input GSRI); endmodule' > gsr_stub.v
for v in old ram; do
    d=""; [ $v = ram ] && d="-DCACHE_RAM"
    verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style $d -DDOC_SIM_CHECKS \
        --top-module tb_fetch_cache -Mdir obj_dir_fc_$v \
        ../../hdl/sound/doc5503.sv ../../hdl/sound/doc_fetch_cache.sv dpb_behav.sv gsr_stub.v \
        tb_fetch_cache.sv > fetch_cache_${v}_build.log 2>&1 || { tail -20 fetch_cache_${v}_build.log; exit 1; }
done
fail=0; neg_old=0; neg_ram=0
for s in $SEEDS; do
    for v in old ram; do
        ./obj_dir_fc_$v/Vtb_fetch_cache +seed=$s > fetch_cache_${v}.log
        eval "p1_$v=\"$(grep '^P1' fetch_cache_${v}.log | sed -E 's/ memreads.*//')\""
        eval "st_$v=$(grep FINAL fetch_cache_${v}.log | sed -E 's/.*stale=([0-9]+).*/\1/')"
        n=$(./obj_dir_fc_$v/Vtb_fetch_cache +seed=$s +noflush | grep FINAL | sed -E 's/.*stale=([0-9]+).*/\1/')
        eval "neg_$v=\$((neg_$v + n))"
    done
    echo "seed $s: old stale=$st_old ram stale=$st_ram | $p1_ram"
    [ "$st_old" = 0 ] && [ "$st_ram" = 0 ] && [ "$p1_old" = "$p1_ram" ] || { echo "  MISMATCH (old: $p1_old)"; fail=1; }
done
echo "negative control stale bytes: old=$neg_old ram=$neg_ram"
[ $neg_old -gt 0 ] && [ $neg_ram -gt 0 ] || { echo "NEGATIVE CONTROL DID NOT FAIL"; fail=1; }
[ $fail = 0 ] && echo "FETCH CACHE RAM RESULT: PASS" || { echo "FETCH CACHE RAM RESULT: FAIL"; exit 1; }
