#!/bin/sh
# hdd.sv DIRECT_BUF = 1 with the connector's hdd_block_buf against the
# copy-through-a-window card: see tb_hdd_direct.sv. Requires Verilator.
#   env OUT (work dir), SEEDS, HDD / CONN (file overrides for negative controls)
cd "$(dirname "$0")"
SIM_DIR=$(pwd)
OUT="${OUT:-${TMPDIR:-/tmp}/hdd_direct_sim}"; mkdir -p "$OUT"
HDD="${HDD:-$SIM_DIR/../../hdl/disk/hdd.sv}"
CONN="${CONN:-$SIM_DIR/../../boards/a2mega/hdl/esp32/esp32_ospi_connector.sv}"
SEEDS="${SEEDS:-1 2 3 4 5 6}"
awk '/^module hdd_block_buf/,/^endmodule/' "$CONN" > "$OUT/hdd_block_buf.v"
verilator --binary --timing -Wno-WIDTHTRUNC -Wno-WIDTHEXPAND -Wno-UNSIGNED \
    -Wno-CASEINCOMPLETE -Wno-TIMESCALEMOD -Wno-fatal -j 4 -O3 \
    --top-module tb_hdd_direct -Mdir "$OUT/obj" -o tb_hdd_direct \
    ../../hdl/bus/a2bus_if.sv ../../hdl/slots/slot_if.sv ../../hdl/memory/mem_port_if.sv \
    ../../hdl/disk/drive_volume_if.sv ../../hdl/support/rom.v "$HDD" "$OUT/hdd_block_buf.v" \
    tb_hdd_direct.sv > "$OUT/verilate.log" 2>&1 || { echo "verilator build failed"; grep -m8 "%Error" "$OUT/verilate.log"; exit 1; }
rc=0
for s in $SEEDS; do
    (cd ../../hdl/disk && "$OUT/obj/tb_hdd_direct" +verilator+seed+$s) | grep -E "FAIL|FINAL|RESULT" | tee "$OUT/run_$s.log"
    grep -q "HDD DIRECT RESULT: PASS" "$OUT/run_$s.log" || rc=1
done
[ $rc -eq 0 ] && echo "HDD DIRECT EQUIV OK" || echo "HDD DIRECT EQUIV FAILED"
exit $rc
