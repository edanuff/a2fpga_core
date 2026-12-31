#!/usr/bin/env bash
# S7b: the accelerator broker (gs_accel_broker + gs_mmu_replica) with the
# unchanged socket PHY and a 65C816 core, against the behavioural IIgs of the
# S2-S6 bench extended with the golden machine model.
# See boards/a2mega/docs/gs_socket_s7_accelerator_scoping.md 2.1-2.4, 6.2, 9
# and the header of tb_gs_broker.sv.
#
# Usage: boards/a2mega/hdl/twgs/sim/broker/run_gs_broker_sim.sh [program|rom|all]
#   program   broker bench on the built test ROM (broker_test.s): every mode,
#             108 MHz / 4 clks per step and 100 MHz / 2 clks per step, IRQ,
#             RDY stalls, a BE pause, a warm reset, expansion RAM, local slot
#             firmware, the F65C816 core; plus the same program in native, paced and
#             fast mode with the step hash and the write stream compared
#   rom       end-to-end: a ROM 01 image booted in native (S6), paced and
#             fast mode; all runs must reach the same point (step hash) and
#             show the machine the same writes to I/O, Mega II and shadowed
#             ranges, in the same order.  Needs ROM=<boot1.rom>.
#   all       both (default; the rom suite is skipped with a notice if ROM
#             is not set)
# Env: OUT   work dir, default ${TMPDIR:-/tmp}/gs_broker_sim
#      ROM3  path to a ROM 3 image (256 KB, banks FC-FF), for the rom suite's ROM 3
#            boot (skipped with a notice if not set)
#      ROM   path to a ROM 01 image (128 KB), e.g. the MiSTer vsim/boot1.rom
#            built by Apple-IIgs_MiSTer/roms/Makefile; Apple ROM content is
#            never committed
#      STEPS core steps for the rom suite (default 3000000)
#      BCLK  the accelerator clock of the board-configuration builds (the bd<BCLK>_2* builds:
#            the a2mega_138B.gprj configurations, memory behind gs_accel_exp), in MHz: 120
#            (default: the board's, top.sv GS_CLK_MDIV 24), 115, 110, 105 or 100 (the
#            fall-back rates, A2MEGA_GS_ACCEL_115 / _110 / _105 / _100; 115 is what the
#            builds from 2026-12-30 had).  The builds named b100_*, b108_* and b110_* are
#            fixed configurations at their own clocks and do not follow it.
#      ISSUE those builds' issue point in fast mode: 0 (default: the card's power-up value
#            since 2026-12-05 - PHY OUT_DELAY 1, out_extra 0) or 1 (every build before; the
#            other builds are always at 1)
#      ONLY  "board": build and run the board-configuration builds only (the others do not
#            depend on BCLK or ISSUE); a comparison whose reference run is not among them
#            is skipped
# Requires Verilator >= 5 (timing support), ca65/ld65.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SIM="$(cd "$HERE/.." && pwd)"
TWGS="$(cd "$SIM/.." && pwd)"
CORE="$TWGS/65C816"
FAST="$TWGS/fast"
OUT="${OUT:-${TMPDIR:-/tmp}/gs_broker_sim}"
SUITE="${1:-all}"
STEPS="${STEPS:-3000000}"
BCLK="${BCLK:-120}"
ISSUE="${ISSUE:-0}"
ONLY="${ONLY:-}"
case "$BCLK" in 100|105|110|115|120) ;; *) echo "BCLK must be 100, 105, 110, 115 or 120"; exit 1 ;; esac
case "$ISSUE" in 0) ISS=( +define+ISSUE0 ) ;; 1) ISS=() ;; *) echo "ISSUE must be 0 or 1"; exit 1 ;; esac
BB="bd${BCLK}"                 # the board-configuration builds' names: ${BB}_2s, ${BB}_2t, ... (a prefix no fixed build has)
BDEF=( "+define+CLK$BCLK" ${ISS[@]+"${ISS[@]}"} )
echo "board-configuration builds: $BCLK MHz, issue point $ISSUE${ONLY:+ (only: $ONLY)}"
mkdir -p "$OUT"

# ---------------------------------------------------------------- test ROM
ca65 --cpu 65816 -o "$OUT/broker_test.o" -l "$OUT/broker_test.lst" "$HERE/broker_test.s" || exit 1
ld65 -C "$HERE/broker_rom.cfg" -o "$OUT/broker_test.rom" -m "$OUT/broker_test.map" "$OUT/broker_test.o" || exit 1
if [[ "$(wc -c < "$OUT/broker_test.rom" | tr -d ' ')" != "131072" ]]; then
    echo "test ROM is not 131072 bytes"; exit 1
fi
# ... and the same program as a ROM 3: 256 KB, banks FC-FF (-D ROM3: T31, the three bytes a
# card tells a ROM 3 by, and banks FC/FD - broker_rom3.cfg)
ca65 --cpu 65816 -D ROM3 -o "$OUT/broker_test3.o" -l "$OUT/broker_test3.lst" "$HERE/broker_test.s" || exit 1
ld65 -C "$HERE/broker_rom3.cfg" -o "$OUT/broker_test3.rom" -m "$OUT/broker_test3.map" "$OUT/broker_test3.o" || exit 1
if [[ "$(wc -c < "$OUT/broker_test3.rom" | tr -d ' ')" != "262144" ]]; then
    echo "ROM 3 test ROM is not 262144 bytes"; exit 1
fi

# ---------------------------------------------------------------- builds
STOCK=( "$CORE/P65C816_pkg.sv" "$CORE/mcode.sv" "$CORE/bit_adder.v" "$CORE/adder4.v"
        "$CORE/BCDAdder.v" "$CORE/AddSubBCD.sv" "$CORE/ALU.sv" "$CORE/AddrGen.sv" "$CORE/P65C816.sv" )
FASTF=( "$FAST/F65C816_pkg.sv" "$FAST/mcode.sv" "$FAST/AddSubBCD.sv" "$FAST/ALU.sv" "$FAST/AddrGen.sv"
        "$FAST/AddrBus.sv" "$FAST/F65C816.sv" )
DUT=( "$TWGS/gs_socket_phy.sv" "$TWGS/gs_mmu_decode.sv" "$TWGS/gs_mmu_replica.sv" "$TWGS/gs_accel_broker.sv"
      "$TWGS/gs_accel_romcopy.sv" "$TWGS/gs_accel_rules.sv" "$TWGS/gs_accel_exp.sv" "$HERE/gs_exp_mem_sim.sv"
      "$HERE/tb_gs_broker.sv" "$SIM/mmu/iigs_machine_dpi.cpp" )

build() {   # name, extra verilator args...
    local name="$1"; shift
    if [[ "$ONLY" == board && "$name" != ${BB}_* ]]; then return 0; fi
    verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -O3 \
        --top-module tb_gs_broker --Mdir "$OUT/obj_$name" -o Vtb_gs_broker \
        -CFLAGS "-O2 -I$SIM/mmu" "$@" "${STOCK[@]}" "${DUT[@]}" > "$OUT/verilate_$name.log" 2>&1
}
build b108_4                                  & p1=$!
build b100_2 +define+CLK100 -GSTEP_CLKS=2     & p2=$!
build b108_4f +define+FAST_CORE "${FASTF[@]}" & p3=$!
# data-late step (broker launches the next step's read ahead, F65C816.NA_OUT): three clks of
# 108 MHz = 36 MHz steps with two clks to decode the address, and two clks of 100 MHz = 50 MHz
build b108_3d +define+FAST_CORE -GDATA_LATE=1 -GSTEP_CLKS=3 -GADDR_CLKS=2 -GRA_COPIES=4 "${FASTF[@]}" & p4=$!
build b100_2d +define+FAST_CORE +define+CLK100 -GDATA_LATE=1 -GSTEP_CLKS=2 -GADDR_CLKS=1 "${FASTF[@]}" & p5=$!
# ... and with the near memory (a 16K-entry cache in front of the card's memories, every step
# decoded in its first clk): two-clk steps, 100 MHz = 50 MHz, 108 MHz = 54 MHz; the core with
# its microcode's successor rows read from block RAM (F65C816_MCODE_ROM: the two-clk step is
# what makes that possible, and the core stops the run if it is ever stepped in two successive clks)
# ... with gs_accel, the accelerator domain as the board build has it, beside the hand-wired
# design on the same pins (ACCEL_SHADOW: every output pin compared in every clk); at 110 MHz,
# the board's socket PLL, too; and (b110_2c) with the card's ROM image empty, for +mode=copy
# (the 110 MHz builds with the board's near-memory tag, A14-A17: -GNEAR_KW=4)
NEARX=( +define+FAST_CORE +define+F65C816_MCODE_ROM +define+ACCEL_SHADOW -GDATA_LATE=1 -GNEAR=1 -GSTEP_CLKS=2 -GADDR_CLKS=2 -GFAR_CLKS=2
        "${FASTF[@]}" "$TWGS/gs_bram16be.sv" "$TWGS/gs_accel_trace.sv" "$TWGS/gs_accel.sv" )
build b100_2x +define+CLK100 "${NEARX[@]}" & p8=$!
build b108_2x "${NEARX[@]}" & p9=$!
build b110_2x +define+CLK110 -GNEAR_KW=4 "${NEARX[@]}" & p10=$!
build b110_2c +define+CLK110 -GNEAR_KW=4 -GROM_PRESET=0 "${NEARX[@]}" & p11=$!
# ... and gs_accel with banks 02/03 in block RAM (EXP_BANKS = 2), compared in runs with +exp=2
build b110_2e +define+CLK110 -GNEAR_KW=4 -GACC_EXP=2 "${NEARX[@]}" & p12=$!
# ... and with the expansion banks in a memory of varying latency behind gs_accel_exp (EXP_DDR:
# the DDR3 as the bench models it), the near memory tagging every bank with a split tag
# (these two with the split tag: its high address bits read a clk late, no two-clk step in an expansion bank)
build b110_2r +define+CLK110 -GNEAR_KW=9 -GACC_EXP=2 -GEXP_DDR=1 -GNEAR_SPLIT=1 "${NEARX[@]}" & p13=$!
build b110_2s +define+CLK110 -GNEAR_KW=9 -GACC_EXP=8 -GEXP_DDR=1 -GNEAR_SPLIT=1 "${NEARX[@]}" & p14=$!
# ... and at the board's accelerator clock (BCLK: 120 MHz, 60 MHz steps; 115 MHz in the
# builds from 2026-12-30, 105 MHz before) and its issue point (ISSUE), the configurations
# with the DDR3 - the ${BB}_2* builds from here on - with the whole tag as the board has
# it: a step in an expansion bank is a two-clk step too
build ${BB}_2s "${BDEF[@]}" -GNEAR_KW=9 -GACC_EXP=8 -GEXP_DDR=1 "${NEARX[@]}" & p15=$!
# ... with every bank the card can hold (02-7F), as that build has them: the top of bank 7F is
# the highest tag a RAM entry of the near memory can have; and (${BB}_2k) with the ROM image
# empty, for +mode=copy (a copy empties the near memory).  These two have the near memory as
# the board build has it now: lines of sixteen bytes (NEAR_LINE), a far read bringing a line -
# and the card's copy of the Mega II's RAM below $C000 in the expansion memory (SLOW_COPY):
# kept in every run of these two builds and compared with the ideal machine's at the end;
# reads of that RAM come from it in the runs with +slow (the k_ runs, below)
build ${BB}_2t "${BDEF[@]}" -GNEAR_KW=9 -GACC_EXP=126 -GEXP_DDR=1 -GNEAR_LINE=1 -GSLOW_COPY=1 "${NEARX[@]}" & p16=$!
build ${BB}_2k "${BDEF[@]}" -GNEAR_KW=9 -GACC_EXP=126 -GEXP_DDR=1 -GNEAR_LINE=1 -GSLOW_COPY=1 -GROM_PRESET=0 "${NEARX[@]}" & p17=$!
# ... and (${BB}_2f / ${BB}_2g) with the far memories on the expansion memory too (FAR_DDR: banks
# 00/01 and the ROM image at their physical addresses in a 16 MB map, no block RAM holding
# them; the ROM copy writes the image there) - the u_ and k_ runs again as f_ and g_
build ${BB}_2f "${BDEF[@]}" -GNEAR_KW=9 -GACC_EXP=126 -GEXP_DDR=1 -GNEAR_LINE=1 -GSLOW_COPY=1 -GFAR_DDR=1 "${NEARX[@]}" & p21=$!
build ${BB}_2g "${BDEF[@]}" -GNEAR_KW=9 -GACC_EXP=126 -GEXP_DDR=1 -GNEAR_LINE=1 -GSLOW_COPY=1 -GFAR_DDR=1 -GROM_PRESET=0 "${NEARX[@]}" & p22=$!
# ... and (${BB}_2h / ${BB}_2i) FAR_DDR with the ROM image kept in block RAM (ROM_BRAM: ROM reads
# are the block memories', banks 00/01 the queue's; the ROM copy writes block RAM) - the same
# runs again as h_ and i_
build ${BB}_2h "${BDEF[@]}" -GNEAR_KW=9 -GACC_EXP=126 -GEXP_DDR=1 -GNEAR_LINE=1 -GSLOW_COPY=1 -GFAR_DDR=1 -GROM_BRAM=1 "${NEARX[@]}" & p23=$!
build ${BB}_2i "${BDEF[@]}" -GNEAR_KW=9 -GACC_EXP=126 -GEXP_DDR=1 -GNEAR_LINE=1 -GSLOW_COPY=1 -GFAR_DDR=1 -GROM_BRAM=1 -GROM_PRESET=0 "${NEARX[@]}" & p24=$!
# ... and (${BB}_2p / ${BB}_2j) the board build's memories as they are now: the ${BB}_2t / ${BB}_2k
# pair with a ROM 3's banks FC/FD in the expansion memory at FC0000 and its banks FE/FF in the
# image's block RAM (ROM_SPLIT) - the u_ and k_ runs again as p_s / j_s with a ROM 01, and
# (${BB}_2j, and ${BB}_2g and ${BB}_2k beside it) the copy runs with the ROM 3 test ROM
build ${BB}_2p "${BDEF[@]}" -GNEAR_KW=9 -GACC_EXP=126 -GEXP_DDR=1 -GNEAR_LINE=1 -GSLOW_COPY=1 -GROM_SPLIT=1 "${NEARX[@]}" & p25=$!
build ${BB}_2j "${BDEF[@]}" -GNEAR_KW=9 -GACC_EXP=126 -GEXP_DDR=1 -GNEAR_LINE=1 -GSLOW_COPY=1 -GROM_SPLIT=1 -GROM_PRESET=0 "${NEARX[@]}" & p26=$!
# ... and (${BB}_2a) with gs_accel's trace of the socket's cycles in it (gs_accel_trace, the trace
# build): the pins must still be the design's in every clk, and every entry the cycle the machine saw
build ${BB}_2a "${BDEF[@]}" -GNEAR_KW=9 -GACC_EXP=126 -GEXP_DDR=1 -GNEAR_LINE=1 -GSLOW_COPY=1 -GACC_TRACE=1 +define+ACC_TRACE_TB "${NEARX[@]}" & p20=$!
# ... and the line memory in front of block RAM alone (banks 02/03 in it), and with no expansion
# memory in the design at all (the bench's own, a byte wide, read a line at a time)
build b110_2l +define+CLK110 -GNEAR_KW=4 -GACC_EXP=2 -GNEAR_LINE=1 "${NEARX[@]}" & p18=$!
build b110_2m +define+CLK110 -GNEAR_KW=4 -GNEAR_LINE=1 -GROM_PRESET=0 "${NEARX[@]}" & p19=$!
bfail=0
wait $p1 || { echo "verilator FAILED (b108_4) - see $OUT/verilate_b108_4.log"; grep -E "%Error|error:" "$OUT/verilate_b108_4.log" | head -20; bfail=1; }
wait $p2 || { echo "verilator FAILED (b100_2) - see $OUT/verilate_b100_2.log"; grep -E "%Error|error:" "$OUT/verilate_b100_2.log" | head -20; bfail=1; }
wait $p3 || { echo "verilator FAILED (b108_4f, F65C816) - see $OUT/verilate_b108_4f.log"; grep -E "%Error|error:" "$OUT/verilate_b108_4f.log" | head -20; bfail=1; }
wait $p4 || { echo "verilator FAILED (b108_3d) - see $OUT/verilate_b108_3d.log"; grep -E "%Error|error:" "$OUT/verilate_b108_3d.log" | head -20; bfail=1; }
wait $p5 || { echo "verilator FAILED (b100_2d) - see $OUT/verilate_b100_2d.log"; grep -E "%Error|error:" "$OUT/verilate_b100_2d.log" | head -20; bfail=1; }
wait $p8 || { echo "verilator FAILED (b100_2x) - see $OUT/verilate_b100_2x.log"; grep -E "%Error|error:" "$OUT/verilate_b100_2x.log" | head -20; bfail=1; }
wait $p9 || { echo "verilator FAILED (b108_2x) - see $OUT/verilate_b108_2x.log"; grep -E "%Error|error:" "$OUT/verilate_b108_2x.log" | head -20; bfail=1; }
wait $p10 || { echo "verilator FAILED (b110_2x) - see $OUT/verilate_b110_2x.log"; grep -E "%Error|error:" "$OUT/verilate_b110_2x.log" | head -20; bfail=1; }
wait $p11 || { echo "verilator FAILED (b110_2c) - see $OUT/verilate_b110_2c.log"; grep -E "%Error|error:" "$OUT/verilate_b110_2c.log" | head -20; bfail=1; }
wait $p12 || { echo "verilator FAILED (b110_2e) - see $OUT/verilate_b110_2e.log"; grep -E "%Error|error:" "$OUT/verilate_b110_2e.log" | head -20; bfail=1; }
wait $p13 || { echo "verilator FAILED (b110_2r) - see $OUT/verilate_b110_2r.log"; grep -E "%Error|error:" "$OUT/verilate_b110_2r.log" | head -20; bfail=1; }
wait $p14 || { echo "verilator FAILED (b110_2s) - see $OUT/verilate_b110_2s.log"; grep -E "%Error|error:" "$OUT/verilate_b110_2s.log" | head -20; bfail=1; }
wait $p15 || { echo "verilator FAILED (${BB}_2s) - see $OUT/verilate_${BB}_2s.log"; grep -E "%Error|error:" "$OUT/verilate_${BB}_2s.log" | head -20; bfail=1; }
wait $p16 || { echo "verilator FAILED (${BB}_2t) - see $OUT/verilate_${BB}_2t.log"; grep -E "%Error|error:" "$OUT/verilate_${BB}_2t.log" | head -20; bfail=1; }
wait $p17 || { echo "verilator FAILED (${BB}_2k) - see $OUT/verilate_${BB}_2k.log"; grep -E "%Error|error:" "$OUT/verilate_${BB}_2k.log" | head -20; bfail=1; }
wait $p18 || { echo "verilator FAILED (b110_2l) - see $OUT/verilate_b110_2l.log"; grep -E "%Error|error:" "$OUT/verilate_b110_2l.log" | head -20; bfail=1; }
wait $p19 || { echo "verilator FAILED (b110_2m) - see $OUT/verilate_b110_2m.log"; grep -E "%Error|error:" "$OUT/verilate_b110_2m.log" | head -20; bfail=1; }
wait $p20 || { echo "verilator FAILED (${BB}_2a) - see $OUT/verilate_${BB}_2a.log"; grep -E "%Error|error:" "$OUT/verilate_${BB}_2a.log" | head -20; bfail=1; }
wait $p21 || { echo "verilator FAILED (${BB}_2f) - see $OUT/verilate_${BB}_2f.log"; grep -E "%Error|error:" "$OUT/verilate_${BB}_2f.log" | head -20; bfail=1; }
wait $p22 || { echo "verilator FAILED (${BB}_2g) - see $OUT/verilate_${BB}_2g.log"; grep -E "%Error|error:" "$OUT/verilate_${BB}_2g.log" | head -20; bfail=1; }
wait $p23 || { echo "verilator FAILED (${BB}_2h) - see $OUT/verilate_${BB}_2h.log"; grep -E "%Error|error:" "$OUT/verilate_${BB}_2h.log" | head -20; bfail=1; }
wait $p24 || { echo "verilator FAILED (${BB}_2i) - see $OUT/verilate_${BB}_2i.log"; grep -E "%Error|error:" "$OUT/verilate_${BB}_2i.log" | head -20; bfail=1; }
wait $p25 || { echo "verilator FAILED (${BB}_2p) - see $OUT/verilate_${BB}_2p.log"; grep -E "%Error|error:" "$OUT/verilate_${BB}_2p.log" | head -20; bfail=1; }
wait $p26 || { echo "verilator FAILED (${BB}_2j) - see $OUT/verilate_${BB}_2j.log"; grep -E "%Error|error:" "$OUT/verilate_${BB}_2j.log" | head -20; bfail=1; }
[[ $bfail -ne 0 ]] && exit 1

# ---------------------------------------------------------------- runs
declare -a NAMES=()
run() {     # name, build, args...
    local name="$1" bld="$2"; shift 2
    if [[ "$ONLY" == board && "$bld" != ${BB}_* ]]; then return 0; fi
    local n
    for n in ${NAMES[@]+"${NAMES[@]}"}; do   # two runs of one name would share a directory and a log
        if [[ "$n" == "$name" ]]; then echo "run name used twice: $name"; exit 1; fi
    done
    NAMES+=( "$name" )
    mkdir -p "$OUT/$name"
    ( cd "$OUT/$name" && "$OUT/obj_$bld/Vtb_gs_broker" "$@" > sim.log 2>&1 ) &
}
T="+rom=$OUT/broker_test.rom"
if [[ "$SUITE" == "program" || "$SUITE" == "all" ]]; then
    # (b) every mode, with interrupts, RDY stalls and a BE pause
    run p_native    b108_4  $T +mode=native +expect +irq
    run p_paced     b108_4  $T +mode=paced  +expect +irq
    run p_fast      b108_4  $T +mode=fast   +expect +irq
    run p_toggle    b108_4  $T +mode=toggle +expect +irq +steps=120000
    run p_fast_exp  b108_4  $T +mode=fast   +expect +irq +exp=2
    run p_fast_mb   b108_4  $T +mode=fast   +expect +irq +exp=1 +mbexp=4
    run p_fast_cx   b108_4  $T +mode=fast   +expect +irq +cxrom=1
    run p_tog_cx    b108_4  $T +mode=toggle +expect +irq +cxrom=1 +exp=2 +steps=120000
    run p_fast_1mhz b108_4  $T +mode=fast   +expect +irq +noturbo
    run p_rst_nat   b108_4  $T +mode=native +expect +irq +reset
    run p_rst_fast  b108_4  $T +mode=fast   +expect +irq +reset
    run p_rst_tog   b108_4  $T +mode=toggle +expect +irq +reset +steps=120000
    # ... and with /RES falling in the middle of a socket write cycle
    run p_rstw_nat  b108_4  $T +mode=native +expect +irq +resetw
    run p_rstw_fast b108_4  $T +mode=fast   +expect +irq +resetw
    run p_rstw_tog  b108_4  $T +mode=toggle +expect +irq +resetw +steps=120000
    run p_f816      b108_4f $T +mode=fast   +expect +irq
    run p_f816_nat  b108_4f $T +mode=native +expect +irq
    # data-late broker: every mode again, at 108/3 and 100/2
    run d_native    b108_3d $T +mode=native +expect +irq
    run d_paced     b108_3d $T +mode=paced  +expect +irq
    run d_fast      b108_3d $T +mode=fast   +expect +irq
    run d_toggle    b108_3d $T +mode=toggle +expect +irq +steps=120000
    run d_fast_exp  b108_3d $T +mode=fast   +expect +irq +exp=2
    run d_tog_cx    b108_3d $T +mode=toggle +expect +irq +cxrom=1 +exp=2 +steps=120000
    run d_fast_1mhz b108_3d $T +mode=fast   +expect +irq +noturbo
    run d_rst_fast  b108_3d $T +mode=fast   +expect +irq +reset
    run d_rst_tog   b108_3d $T +mode=toggle +expect +irq +reset +steps=120000
    run d_rstw_nat  b108_3d $T +mode=native +expect +irq +resetw
    run d_rstw_fast b108_3d $T +mode=fast   +expect +irq +resetw
    run d_rstw_tog  b108_3d $T +mode=toggle +expect +irq +resetw +steps=120000
    run d_rstpw_nat b108_3d $T +mode=native +expect +irq +resetpw
    run d2_fast     b100_2d $T +mode=fast   +expect +irq
    run d2_toggle   b100_2d $T +mode=toggle +expect +irq +steps=120000
    # near memory, two-clk steps: every mode again at 100 MHz, the main ones at 108
    run x_native    b100_2x $T +mode=native +expect +irq
    run x_paced     b100_2x $T +mode=paced  +expect +irq
    run x_fast      b100_2x $T +mode=fast   +expect +irq
    run x_toggle    b100_2x $T +mode=toggle +expect +irq +steps=120000
    run x_fast_exp  b100_2x $T +mode=fast   +expect +irq +exp=2
    run x_fast_mb   b100_2x $T +mode=fast   +expect +irq +exp=1 +mbexp=4
    run x_fast_cx   b100_2x $T +mode=fast   +expect +irq +cxrom=1
    run x_tog_cx    b100_2x $T +mode=toggle +expect +irq +cxrom=1 +exp=2 +steps=120000
    run x_fast_1mhz b100_2x $T +mode=fast   +expect +irq +noturbo
    run x_rst_fast  b100_2x $T +mode=fast   +expect +irq +reset
    run x_rst_tog   b100_2x $T +mode=toggle +expect +irq +reset +steps=120000
    run x_rstw_nat  b100_2x $T +mode=native +expect +irq +resetw
    run x_rstw_fast b100_2x $T +mode=fast   +expect +irq +resetw
    run x_rstw_tog  b100_2x $T +mode=toggle +expect +irq +resetw +steps=120000
    run x_rstpw_nat b100_2x $T +mode=native +expect +irq +resetpw
    run x8_native   b108_2x $T +mode=native +expect +irq
    run x8_fast     b108_2x $T +mode=fast   +expect +irq
    run x8_toggle   b108_2x $T +mode=toggle +expect +irq +cxrom=1 +exp=2 +steps=120000
    run x8_rst_tog  b108_2x $T +mode=toggle +expect +irq +reset +steps=120000
    # ... at 110 MHz, the board's socket clock; and the ROM image read through the socket
    run y_native    b110_2x $T +mode=native +expect +irq
    run y_paced     b110_2x $T +mode=paced  +expect +irq
    run y_fast      b110_2x $T +mode=fast   +expect +irq
    run y_toggle    b110_2x $T +mode=toggle +expect +irq +steps=120000
    run y_fast_cx   b110_2x $T +mode=fast   +expect +irq +cxrom=1
    run y_rst_tog   b110_2x $T +mode=toggle +expect +irq +reset +steps=120000
    run y_rstw_fast b110_2x $T +mode=fast   +expect +irq +resetw
    # ... and with a RDY stall every second and every fifth PHI2 cycle (the socket requests
    # raised in a step's first clk, with RDY low around them)
    run y_fast_st2  b110_2x $T +mode=fast   +expect +irq +stallp=2 +steps=120000
    run y_tog_st5   b110_2x $T +mode=toggle +expect +irq +stallp=5 +steps=120000
    # gs_accel with two expansion banks of its own, beside the design
    run z_native    b110_2e $T +mode=native +expect +irq +exp=2
    run z_paced     b110_2e $T +mode=paced  +expect +irq +exp=2
    run z_fast      b110_2e $T +mode=fast   +expect +irq +exp=2
    run z_toggle    b110_2e $T +mode=toggle +expect +irq +exp=2 +steps=120000
    run z_tog_cx    b110_2e $T +mode=toggle +expect +irq +exp=2 +cxrom=1 +steps=120000
    run z_rstw_fast b110_2e $T +mode=fast   +expect +irq +exp=2 +resetw
    run z_rst_tog   b110_2e $T +mode=toggle +expect +irq +exp=2 +reset +steps=120000
    run z_fast_st3  b110_2e $T +mode=fast   +expect +irq +exp=2 +stallp=3 +steps=120000
    run z_fast_mb   b110_2e $T +mode=fast   +expect +irq +exp=2 +mbexp=6
    # ... and with those banks behind the queue, in a memory that answers when it likes
    run w_native    b110_2r $T +mode=native +expect +irq +exp=2
    run w_paced     b110_2r $T +mode=paced  +expect +irq +exp=2
    run w_fast      b110_2r $T +mode=fast   +expect +irq +exp=2
    run w_toggle    b110_2r $T +mode=toggle +expect +irq +exp=2 +steps=120000
    run w_tog_cx    b110_2r $T +mode=toggle +expect +irq +exp=2 +cxrom=1 +steps=120000
    run w_rstw_fast b110_2r $T +mode=fast   +expect +irq +exp=2 +resetw
    run w_rst_tog   b110_2r $T +mode=toggle +expect +irq +exp=2 +reset +steps=120000
    run w_fast_st3  b110_2r $T +mode=fast   +expect +irq +exp=2 +stallp=3 +steps=120000
    run w_tog_st5   b110_2r $T +mode=toggle +expect +irq +exp=2 +stallp=5 +steps=120000
    run w_fast_mb   b110_2r $T +mode=fast   +expect +irq +exp=2 +mbexp=6
    run w_fast_slow b110_2r $T +mode=fast   +expect +irq +exp=2 +xgap=40 +xlat=90
    run w_tog_slow  b110_2r $T +mode=toggle +expect +irq +exp=2 +xgap=40 +xlat=90 +steps=120000
    # ... eight banks of them: entries of banks 04 and 08 beside bank 00's in the near memory
    run v_paced     b110_2s $T +mode=paced  +expect +irq +exp=8 +mbexp=8
    run v_fast      b110_2s $T +mode=fast   +expect +irq +exp=8 +mbexp=8
    run v_toggle    b110_2s $T +mode=toggle +expect +irq +exp=8 +mbexp=8 +steps=120000
    run v_rstw_fast b110_2s $T +mode=fast   +expect +irq +exp=8 +mbexp=8 +resetw
    run v_tog_slow  b110_2s $T +mode=toggle +expect +irq +exp=8 +mbexp=8 +xgap=40 +xlat=90 +steps=120000
    run v_rstx_fast b110_2s $T +mode=fast   +expect +irq +exp=8 +mbexp=8 +resetx +xlat=300
    run v_rstx_tog  b110_2s $T +mode=toggle +expect +irq +exp=8 +mbexp=8 +resetx +xlat=300 +steps=120000
    # the queue's "nearly full" forced high in long bursts: a held step may not see its socket cycle end
    run v_wb_fast   b110_2s $T +mode=fast   +expect +irq +exp=8 +mbexp=8 +wbforce
    run v_wb_tog    b110_2s $T +mode=toggle +expect +irq +exp=8 +mbexp=8 +wbforce +steps=120000
    run v_wb_rstw   b110_2s $T +mode=fast   +expect +irq +exp=8 +mbexp=8 +wbforce +resetw
    run v_wb_slow   b110_2s $T +mode=toggle +expect +irq +exp=8 +mbexp=8 +wbforce +xgap=40 +xlat=90 +steps=120000
    run v_wb_st7    b110_2s $T +mode=fast   +expect +irq +exp=8 +mbexp=8 +wbforce +stallp=7 +steps=120000
    run v_wb_tst5   b110_2s $T +mode=toggle +expect +irq +exp=8 +mbexp=8 +wbforce +stallp=5 +steps=120000
    # ... and the same design at the board's accelerator clock (BCLK)
    run v5_native   ${BB}_2s $T +mode=native +expect +irq +exp=8 +mbexp=8
    run v5_paced    ${BB}_2s $T +mode=paced  +expect +irq +exp=8 +mbexp=8
    run v5_fast     ${BB}_2s $T +mode=fast   +expect +irq +exp=8 +mbexp=8
    run v5_toggle   ${BB}_2s $T +mode=toggle +expect +irq +exp=8 +mbexp=8 +steps=120000
    run v5_rstw     ${BB}_2s $T +mode=fast   +expect +irq +exp=8 +mbexp=8 +resetw
    run v5_tog_slow ${BB}_2s $T +mode=toggle +expect +irq +exp=8 +mbexp=8 +xgap=40 +xlat=90 +steps=120000
    run v5_rstx_tog ${BB}_2s $T +mode=toggle +expect +irq +exp=8 +mbexp=8 +resetx +xlat=300 +steps=120000
    run v5_wb_tog   ${BB}_2s $T +mode=toggle +expect +irq +exp=8 +mbexp=8 +wbforce +steps=120000
    run v5_wb_st7   ${BB}_2s $T +mode=fast   +expect +irq +exp=8 +mbexp=8 +wbforce +stallp=7 +steps=120000
    # ... and all 126 banks (T24: the top of bank 7F read before anything wrote it, and in the
    # loop after a ROM copy has emptied the near memory)
    run u_native    ${BB}_2t $T +mode=native +expect +irq +exp=126 +mbexp=126
    run u_paced     ${BB}_2t $T +mode=paced  +expect +irq +exp=126 +mbexp=126
    run u_fast      ${BB}_2t $T +mode=fast   +expect +irq +exp=126 +mbexp=126
    run u_toggle    ${BB}_2t $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +steps=120000
    run u_rstw      ${BB}_2t $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +resetw
    run u_copy      ${BB}_2k $T +mode=copy   +expect +irq +exp=126 +mbexp=126
    run u_copy_rst  ${BB}_2k $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +reset
    run u_recopy    ${BB}_2k $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +recopy
    # ... the second copy asked for at other steps: the step that is held for it is then a read
    # of expansion RAM, which must come from the card and not from the socket
    run u_recopy_b  ${BB}_2k $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +recopy +recopyat=20014
    run u_recopy_c  ${BB}_2k $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +recopy +recopyat=20021
    run u_recopy_d  ${BB}_2k $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +recopy +recopyat=20105
    # ... more of the line memory with all 126 banks: a full queue, a slow memory, a reset on a
    # step that waits for its line
    run u_wb        ${BB}_2t $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +wbforce
    run u_wb_tog    ${BB}_2t $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +wbforce +steps=120000
    run u_slow      ${BB}_2t $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +xgap=40 +xlat=90 +steps=120000
    run u_rstx      ${BB}_2t $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +resetx +xlat=300 +steps=120000
    run u_st3       ${BB}_2t $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +stallp=3 +steps=120000
    run u_tst5      ${BB}_2t $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +stallp=5 +steps=120000
    # ... and reads of the Mega II's RAM below $C000 from the card's copy of it (+slow=1), the
    # request switched on and off through the run (+slow=2): every mode, resets, stalls, the
    # expansion memory slow and its queue held, the ROM image read through the socket; the card
    # backing no expansion bank and two (gs_accel beside the design is compared with 126)
    run k_fast      ${BB}_2t $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +slow=1
    run k_fast_sw   ${BB}_2t $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +slow=2
    run k_paced     ${BB}_2t $T +mode=paced  +expect +irq +exp=126 +mbexp=126 +slow=1
    run k_paced_sw  ${BB}_2t $T +mode=paced  +expect +irq +exp=126 +mbexp=126 +slow=2
    run k_native    ${BB}_2t $T +mode=native +expect +irq +exp=126 +mbexp=126 +slow=1
    run k_toggle    ${BB}_2t $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=1 +steps=120000
    run k_tog_sw    ${BB}_2t $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=2 +steps=120000
    run k_tog_cx    ${BB}_2t $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=2 +cxrom=1 +steps=120000
    run k_rst       ${BB}_2t $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +slow=1 +reset
    run k_rst_tog   ${BB}_2t $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=2 +reset +steps=120000
    run k_rstw      ${BB}_2t $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +slow=1 +resetw
    run k_rstw_tog  ${BB}_2t $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=2 +resetw +steps=120000
    run k_rstx      ${BB}_2t $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=1 +resetx +xlat=300 +steps=120000
    run k_st2       ${BB}_2t $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +slow=2 +stallp=2 +steps=120000
    run k_tst5      ${BB}_2t $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=1 +stallp=5 +steps=120000
    run k_wb        ${BB}_2t $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +slow=2 +wbforce
    run k_xslow     ${BB}_2t $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=1 +xgap=40 +xlat=90 +steps=120000
    run k_1mhz      ${BB}_2t $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +slow=1 +noturbo
    run k_exp0      ${BB}_2t $T +mode=fast   +expect +irq +exp=0 +slow=1
    run k_exp0_mb   ${BB}_2t $T +mode=toggle +expect +irq +exp=0 +mbexp=4 +slow=2 +steps=120000
    run k_exp2      ${BB}_2t $T +mode=fast   +expect +irq +exp=2 +slow=2
    run k_copy      ${BB}_2k $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +slow=1
    run k_copy_rst  ${BB}_2k $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +slow=2 +reset
    run k_recopy    ${BB}_2k $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +slow=1 +recopy
    # (ROM_SPLIT) the same runs on the build with a ROM 3's banks FC/FD in the expansion memory:
    # a ROM 01 machine must see no difference (no read of its image comes from that memory)
    run ps_native   ${BB}_2p $T +mode=native +expect +irq +exp=126 +mbexp=126
    run ps_paced    ${BB}_2p $T +mode=paced  +expect +irq +exp=126 +mbexp=126
    run ps_fast     ${BB}_2p $T +mode=fast   +expect +irq +exp=126 +mbexp=126
    run ps_toggle   ${BB}_2p $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +steps=120000
    run ps_rstw     ${BB}_2p $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +resetw
    run ps_tst5     ${BB}_2p $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=1 +stallp=5 +steps=120000
    run ps_wb       ${BB}_2p $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +slow=2 +wbforce
    run js_copy     ${BB}_2j $T +mode=copy   +expect +irq +exp=126 +mbexp=126
    run js_copy_rst ${BB}_2j $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +slow=2 +reset
    run js_recopy   ${BB}_2j $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +slow=1 +recopy
    run js_recopy_b ${BB}_2j $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +recopy +recopyat=20014
    # ... and a ROM 3 machine (the 256 KB test ROM): the card reads which ROM it is, copies
    # all four banks - FC/FD into the expansion memory, FE/FF into block RAM - and T31 and the
    # loop read and run banks FC/FD from the card.  The program writes text page 2 before the
    # first copy, so the copy of Mega II RAM is not whole until a reset (the _rst runs: reads
    # come from it afterwards)
    T3="+rom=$OUT/broker_test3.rom"
    run s3_copy     ${BB}_2j $T3 +mode=copy  +expect +irq +exp=126 +mbexp=126
    run s3_copy_rst ${BB}_2j $T3 +mode=copy  +expect +irq +exp=126 +mbexp=126 +reset
    run s3_recopy   ${BB}_2j $T3 +mode=copy  +expect +irq +exp=126 +mbexp=126 +recopy
    run s3_recopy_b ${BB}_2j $T3 +mode=copy  +expect +irq +exp=126 +mbexp=126 +recopy +recopyat=20014
    run s3_recopy_c ${BB}_2j $T3 +mode=copy  +expect +irq +exp=126 +mbexp=126 +recopy +recopyat=20021
    run s3_recopy_d ${BB}_2j $T3 +mode=copy  +expect +irq +exp=126 +mbexp=126 +recopy +recopyat=20105
    run s3_recopy_hs ${BB}_2j $T3 +mode=copy +expect +irq +exp=126 +mbexp=126 +recopy +holdstall
    run s3_slow     ${BB}_2j $T3 +mode=copy  +expect +irq +exp=126 +mbexp=126 +slow=1
    run s3_slow_rst ${BB}_2j $T3 +mode=copy  +expect +irq +exp=126 +mbexp=126 +slow=2 +reset
    run s3_slow_rc  ${BB}_2j $T3 +mode=copy  +expect +irq +exp=126 +mbexp=126 +slow=1 +recopy
    run s3_st2      ${BB}_2j $T3 +mode=copy  +expect +irq +exp=126 +mbexp=126 +stallp=2 +steps=120000
    # (a slow expansion memory: the copy's bytes for banks FC/FD wait for room in its queue)
    run s3_xslow    ${BB}_2j $T3 +mode=copy  +expect +irq +exp=126 +mbexp=126 +xgap=40 +xlat=90 +steps=120000
    run f3_xslow    ${BB}_2g $T3 +mode=copy  +expect +irq +exp=126 +mbexp=126 +xgap=40 +xlat=90 +steps=120000
    # (a memory that takes more than two PHI2 cycles a byte at any of the suite's clocks: all but a few
    # hundred bytes of the image find the queue full at least once, and at the suite's five clocks the
    # last one is among them, which the pace above gives at 100 MHz only. +lastrep: the run fails if
    # the last byte was not read again. Which bytes are taken at their first strobe depends on the
    # phase the copy starts in, so a change to the cycle count before the copy can move the last byte
    # among them: if +lastrep then fails with the sums right, look at the pace before the copier)
    run f3_xvslow   ${BB}_2g $T3 +mode=copy  +expect +irq +exp=126 +mbexp=126 +xgap=100 +xlat=90 +steps=200000 +lastrep
    # ... the same machine with the whole image in the expansion memory (FAR_DDR)
    run f3_copy     ${BB}_2g $T3 +mode=copy  +expect +irq +exp=126 +mbexp=126
    run f3_copy_rst ${BB}_2g $T3 +mode=copy  +expect +irq +exp=126 +mbexp=126 +slow=2 +reset
    run f3_recopy   ${BB}_2g $T3 +mode=copy  +expect +irq +exp=126 +mbexp=126 +slow=1 +recopy
    # ... and on a build whose image has no room for banks FC/FD: they are socket cycles
    run k3_copy     ${BB}_2k $T3 +mode=copy  +expect +irq +exp=126 +mbexp=126
    run k3_copy_rst ${BB}_2k $T3 +mode=copy  +expect +irq +exp=126 +mbexp=126 +slow=2 +reset
    run k3_recopy   ${BB}_2k $T3 +mode=copy  +expect +irq +exp=126 +mbexp=126 +slow=1 +recopy
    # (FAR_DDR) the same runs with banks 00/01 and the ROM image on the expansion memory
    run fd_native    ${BB}_2f $T +mode=native +expect +irq +exp=126 +mbexp=126
    run fd_paced     ${BB}_2f $T +mode=paced  +expect +irq +exp=126 +mbexp=126
    run fd_fast      ${BB}_2f $T +mode=fast   +expect +irq +exp=126 +mbexp=126
    run fd_toggle    ${BB}_2f $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +steps=120000
    run fd_rstw      ${BB}_2f $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +resetw
    run fd_copy      ${BB}_2g $T +mode=copy   +expect +irq +exp=126 +mbexp=126
    run fd_copy_rst  ${BB}_2g $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +reset
    run fd_recopy    ${BB}_2g $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +recopy
    run fd_recopy_b  ${BB}_2g $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +recopy +recopyat=20014
    run fd_recopy_c  ${BB}_2g $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +recopy +recopyat=20021
    run fd_recopy_d  ${BB}_2g $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +recopy +recopyat=20105
    run fd_wb        ${BB}_2f $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +wbforce
    run fd_wb_tog    ${BB}_2f $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +wbforce +steps=120000
    run fd_slow      ${BB}_2f $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +xgap=40 +xlat=90 +steps=120000
    run fd_rstx      ${BB}_2f $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +resetx +xlat=300 +steps=120000
    run fd_st3       ${BB}_2f $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +stallp=3 +steps=120000
    run fd_tst5      ${BB}_2f $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +stallp=5 +steps=120000
    run gd_fast      ${BB}_2f $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +slow=1
    run gd_fast_sw   ${BB}_2f $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +slow=2
    run gd_paced     ${BB}_2f $T +mode=paced  +expect +irq +exp=126 +mbexp=126 +slow=1
    run gd_paced_sw  ${BB}_2f $T +mode=paced  +expect +irq +exp=126 +mbexp=126 +slow=2
    run gd_native    ${BB}_2f $T +mode=native +expect +irq +exp=126 +mbexp=126 +slow=1
    run gd_toggle    ${BB}_2f $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=1 +steps=120000
    run gd_tog_sw    ${BB}_2f $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=2 +steps=120000
    run gd_tog_cx    ${BB}_2f $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=2 +cxrom=1 +steps=120000
    run gd_rst       ${BB}_2f $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +slow=1 +reset
    run gd_rst_tog   ${BB}_2f $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=2 +reset +steps=120000
    run gd_rstw      ${BB}_2f $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +slow=1 +resetw
    run gd_rstw_tog  ${BB}_2f $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=2 +resetw +steps=120000
    run gd_rstx      ${BB}_2f $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=1 +resetx +xlat=300 +steps=120000
    run gd_st2       ${BB}_2f $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +slow=2 +stallp=2 +steps=120000
    run gd_tst5      ${BB}_2f $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=1 +stallp=5 +steps=120000
    run gd_wb        ${BB}_2f $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +slow=2 +wbforce
    run gd_xslow     ${BB}_2f $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=1 +xgap=40 +xlat=90 +steps=120000
    run gd_1mhz      ${BB}_2f $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +slow=1 +noturbo
    run gd_exp0      ${BB}_2f $T +mode=fast   +expect +irq +exp=0 +slow=1
    run gd_exp0_mb   ${BB}_2f $T +mode=toggle +expect +irq +exp=0 +mbexp=4 +slow=2 +steps=120000
    run gd_exp2      ${BB}_2f $T +mode=fast   +expect +irq +exp=2 +slow=2
    run gd_copy      ${BB}_2g $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +slow=1
    run gd_copy_rst  ${BB}_2g $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +slow=2 +reset
    run gd_recopy    ${BB}_2g $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +slow=1 +recopy
    # ... and with the trace of the socket's cycles in gs_accel (the trace build)
    # (FAR_DDR + ROM_BRAM) the same runs again with the ROM image in block RAM
    run hd_native    ${BB}_2h $T +mode=native +expect +irq +exp=126 +mbexp=126
    run hd_paced     ${BB}_2h $T +mode=paced  +expect +irq +exp=126 +mbexp=126
    run hd_fast      ${BB}_2h $T +mode=fast   +expect +irq +exp=126 +mbexp=126
    run hd_toggle    ${BB}_2h $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +steps=120000
    run hd_rstw      ${BB}_2h $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +resetw
    run hd_copy      ${BB}_2i $T +mode=copy   +expect +irq +exp=126 +mbexp=126
    run hd_copy_rst  ${BB}_2i $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +reset
    run hd_recopy    ${BB}_2i $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +recopy
    run hd_recopy_b  ${BB}_2i $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +recopy +recopyat=20014
    run hd_recopy_c  ${BB}_2i $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +recopy +recopyat=20021
    run hd_recopy_d  ${BB}_2i $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +recopy +recopyat=20105
    run hd_wb        ${BB}_2h $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +wbforce
    run hd_wb_tog    ${BB}_2h $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +wbforce +steps=120000
    run hd_slow      ${BB}_2h $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +xgap=40 +xlat=90 +steps=120000
    run hd_rstx      ${BB}_2h $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +resetx +xlat=300 +steps=120000
    run hd_st3       ${BB}_2h $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +stallp=3 +steps=120000
    run hd_tst5      ${BB}_2h $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +stallp=5 +steps=120000
    run id_fast      ${BB}_2h $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +slow=1
    run id_fast_sw   ${BB}_2h $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +slow=2
    run id_paced     ${BB}_2h $T +mode=paced  +expect +irq +exp=126 +mbexp=126 +slow=1
    run id_paced_sw  ${BB}_2h $T +mode=paced  +expect +irq +exp=126 +mbexp=126 +slow=2
    run id_native    ${BB}_2h $T +mode=native +expect +irq +exp=126 +mbexp=126 +slow=1
    run id_toggle    ${BB}_2h $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=1 +steps=120000
    run id_tog_sw    ${BB}_2h $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=2 +steps=120000
    run id_tog_cx    ${BB}_2h $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=2 +cxrom=1 +steps=120000
    run id_rst       ${BB}_2h $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +slow=1 +reset
    run id_rst_tog   ${BB}_2h $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=2 +reset +steps=120000
    run id_rstw      ${BB}_2h $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +slow=1 +resetw
    run id_rstw_tog  ${BB}_2h $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=2 +resetw +steps=120000
    run id_rstx      ${BB}_2h $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=1 +resetx +xlat=300 +steps=120000
    run id_st2       ${BB}_2h $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +slow=2 +stallp=2 +steps=120000
    run id_tst5      ${BB}_2h $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=1 +stallp=5 +steps=120000
    run id_wb        ${BB}_2h $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +slow=2 +wbforce
    run id_xslow     ${BB}_2h $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=1 +xgap=40 +xlat=90 +steps=120000
    run id_1mhz      ${BB}_2h $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +slow=1 +noturbo
    run id_exp0      ${BB}_2h $T +mode=fast   +expect +irq +exp=0 +slow=1
    run id_exp0_mb   ${BB}_2h $T +mode=toggle +expect +irq +exp=0 +mbexp=4 +slow=2 +steps=120000
    run id_exp2      ${BB}_2h $T +mode=fast   +expect +irq +exp=2 +slow=2
    run id_copy      ${BB}_2i $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +slow=1
    run id_copy_rst  ${BB}_2i $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +slow=2 +reset
    run id_recopy    ${BB}_2i $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +slow=1 +recopy
    run a_native    ${BB}_2a $T +mode=native +expect +irq +exp=126 +mbexp=126
    run a_paced     ${BB}_2a $T +mode=paced  +expect +irq +exp=126 +mbexp=126 +slow=1
    run a_fast      ${BB}_2a $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +slow=2 +rules
    run a_toggle    ${BB}_2a $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=1 +steps=120000
    run a_rstw      ${BB}_2a $T +mode=native +expect +irq +exp=126 +mbexp=126 +resetw
    run a_st3       ${BB}_2a $T +mode=native +expect +irq +exp=126 +mbexp=126 +stallp=3 +steps=120000
    # ... and with a pulse narrower than a clk on the FPGA's PH2 input alone (+ph2pulse=<n>: after
    # every n-th issue of a cycle, a clk and 2 to 8 ns after its clk edge - where the card's pin
    # showed one with its USB fed, 2026-11-24; +ph2pulsefall=<ns>: that long after a fall instead).
    # Every check of the run stands as without it, and the trace build's count of falls that are
    # no fall is the bench's count of its pulses.
    run h_native    ${BB}_2t $T +mode=native +expect +irq +exp=126 +mbexp=126 +ph2pulse=1
    run h_paced     ${BB}_2t $T +mode=paced  +expect +irq +exp=126 +mbexp=126 +slow=1 +ph2pulse=1
    run h_fast      ${BB}_2t $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +slow=2 +rules +ph2pulse=1
    run h_toggle    ${BB}_2t $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=1 +ph2pulse=3 +steps=120000
    run h_copy      ${BB}_2k $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +slow=1 +ph2pulse=1
    run h_st3       ${BB}_2t $T +mode=native +expect +irq +exp=126 +mbexp=126 +stallp=3 +ph2pulse=1 +steps=120000
    run h_rstw      ${BB}_2t $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +resetw +ph2pulse=2
    run h_fall12    ${BB}_2t $T +mode=native +expect +irq +exp=126 +mbexp=126 +ph2pulse=1 +ph2pulsefall=12
    run h_fall25    ${BB}_2t $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=2 +ph2pulse=1 +ph2pulsefall=25 +steps=120000
    run h_a_nat     ${BB}_2a $T +mode=native +expect +irq +exp=126 +mbexp=126 +ph2pulse=1
    run h_a_paced   ${BB}_2a $T +mode=paced  +expect +irq +exp=126 +mbexp=126 +slow=1 +ph2pulse=2
    run h_a_tog     ${BB}_2a $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +slow=1 +ph2pulse=1 +steps=120000
    # ... and with the machine's speed rules deciding between fast and paced (gs_accel_rules; +rules):
    # the test program's T27 has a stretch for each cause and one that must stay fast
    run q_fast      ${BB}_2t $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +rules
    run q_fast_c    ${BB}_2t $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +rules +slow=1
    run q_fast_sw   ${BB}_2t $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +rules +slow=2
    run q_toggle    ${BB}_2t $T +mode=toggle +expect +irq +exp=126 +mbexp=126 +rules +slow=2 +steps=120000
    run q_1mhz      ${BB}_2t $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +rules +slow=1 +noturbo
    run q_rst       ${BB}_2t $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +rules +slow=1 +reset
    run q_st3       ${BB}_2t $T +mode=fast   +expect +irq +exp=126 +mbexp=126 +rules +slow=1 +stallp=3 +steps=120000
    run q_copy      ${BB}_2k $T +mode=copy   +expect +irq +exp=126 +mbexp=126 +rules +slow=1
    run q_line      b110_2l $T +mode=fast   +expect +irq +exp=2 +rules
    # ... the line memory with banks 02/03 in block RAM, and with none
    run l_native    b110_2l $T +mode=native +expect +irq +exp=2
    run l_paced     b110_2l $T +mode=paced  +expect +irq +exp=2
    run l_fast      b110_2l $T +mode=fast   +expect +irq +exp=2
    run l_toggle    b110_2l $T +mode=toggle +expect +irq +exp=2 +steps=120000
    run l_tog_cx    b110_2l $T +mode=toggle +expect +irq +exp=2 +cxrom=1 +steps=120000
    run l_rstw      b110_2l $T +mode=fast   +expect +irq +exp=2 +resetw
    run l_rst_tog   b110_2l $T +mode=toggle +expect +irq +exp=2 +reset +steps=120000
    run l_fast_mb   b110_2l $T +mode=fast   +expect +irq +exp=2 +mbexp=6
    run l_copy      b110_2m $T +mode=copy   +expect +irq
    run l_copy_rst  b110_2m $T +mode=copy   +expect +irq +reset
    run l_recopy    b110_2m $T +mode=copy   +expect +irq +recopy
    # (... with RDY low on the idle cycle the second hold begins in: at these two steps it is one)
    # (the steps move with the test program: 20000 to 20071 and 20169 to 20171 as of T28;
    # a sweep of +recopyat on this build finds them)
    run l_recopy_hs  b110_2m $T +mode=copy  +expect +irq +recopy +holdstall +recopyat=20020
    run l_recopy_hs2 b110_2m $T +mode=copy  +expect +irq +recopy +holdstall +recopyat=20170
    run c_copy      b110_2c $T +mode=copy   +expect +irq
    run c_copy_rst  b110_2c $T +mode=copy   +expect +irq +reset
    run c_recopy    b110_2c $T +mode=copy   +expect +irq +recopy
    # ... the second copy asked for with RDY low on the idle cycle the hold begins in
    run c_recopy_hs  b110_2c $T +mode=copy  +expect +irq +recopy +holdstall
    run c_recopy_hs2 b110_2c $T +mode=copy  +expect +irq +recopy +holdstall +recopyat=20020
    # (named p2_: as q_fast and q_toggle these two shared a directory with the speed-rules runs
    # above until 2026-12-30, and one log overwrote the other)
    run p2_native   b100_2  $T +mode=native +expect +irq
    run p2_fast     b100_2  $T +mode=fast   +expect +irq
    run p2_toggle   b100_2  $T +mode=toggle +expect +irq +steps=120000
    # the same program, no interrupts: native = paced = fast, step for step
    run e_native    b108_4  $T +mode=native +expect +wlog=wstream.txt
    run e_paced     b108_4  $T +mode=paced  +expect +wlog=wstream.txt
    run e_fast      b108_4  $T +mode=fast   +expect +wlog=wstream.txt
    run e_fast100   b100_2  $T +mode=fast   +expect +wlog=wstream.txt
    run e_dl108     b108_3d $T +mode=fast   +expect +wlog=wstream.txt
    run e_dl100     b100_2d $T +mode=fast   +expect +wlog=wstream.txt
    run e_dx100     b100_2x $T +mode=fast   +expect +wlog=wstream.txt
    run e_dx108     b108_2x $T +mode=fast   +expect +wlog=wstream.txt
    run e_dx110     b110_2x $T +mode=fast   +expect +wlog=wstream.txt
    run e_copy      b110_2c $T +mode=copy   +expect +wlog=wstream.txt
    run f_native    b110_2e $T +mode=native +expect +exp=2 +wlog=wstream.txt
    run f_paced     b110_2e $T +mode=paced  +expect +exp=2 +wlog=wstream.txt
    run f_fast      b110_2e $T +mode=fast   +expect +exp=2 +wlog=wstream.txt
    run g_paced     b110_2r $T +mode=paced  +expect +exp=2 +wlog=wstream.txt
    run g_fast      b110_2r $T +mode=fast   +expect +exp=2 +wlog=wstream.txt
    # ... and with reads of Mega II RAM from the card's copy: the same steps, the same writes
    run j_native    ${BB}_2t $T +mode=native +expect +exp=126 +mbexp=126 +wlog=wstream.txt
    run j_fast      ${BB}_2t $T +mode=fast   +expect +exp=126 +mbexp=126 +wlog=wstream.txt
    run j_fast_c    ${BB}_2t $T +mode=fast   +expect +exp=126 +mbexp=126 +slow=1 +wlog=wstream.txt
    run j_fast_sw   ${BB}_2t $T +mode=fast   +expect +exp=126 +mbexp=126 +slow=2 +wlog=wstream.txt
    run j_paced_c   ${BB}_2t $T +mode=paced  +expect +exp=126 +mbexp=126 +slow=1 +wlog=wstream.txt
    run j_copy_c    ${BB}_2k $T +mode=copy   +expect +exp=126 +mbexp=126 +slow=1 +wlog=wstream.txt
    run j_rules     ${BB}_2t $T +mode=fast   +expect +exp=126 +mbexp=126 +slow=1 +rules +wlog=wstream.txt
fi
DO_ROM=0
if [[ "$SUITE" == "rom" || "$SUITE" == "all" ]]; then
    if [[ -n "${ROM:-}" && -f "${ROM:-}" ]]; then
        DO_ROM=1
        R="+rom=$ROM +steps=$STEPS +wlog=wstream.txt"
        run r_native    b108_4  $R +mode=native
        run r_paced     b108_4  $R +mode=paced
        run r_fast      b108_4  $R +mode=fast
        run r_fast_cx   b108_4  $R +mode=fast +cxrom=1
        run r_fast100   b100_2  $R +mode=fast
        run r_f816      b108_4f $R +mode=fast
        run r_dl108     b108_3d $R +mode=fast
        run r_dl100     b100_2d $R +mode=fast
        run r_dx100     b100_2x $R +mode=fast
        run r_dx108     b108_2x $R +mode=fast
        run r_dx110     b110_2x $R +mode=fast
        run r_copy      b110_2c $R +mode=copy
        run s_native    b110_2e $R +mode=native +exp=2
        run s_fast      b110_2e $R +mode=fast   +exp=2
        run t_paced     b110_2r $R +mode=paced  +exp=2
        run t_fast      b110_2r $R +mode=fast   +exp=2
        run m_native    ${BB}_2t $R +mode=native +exp=126 +mbexp=126
        run m_paced     ${BB}_2t $R +mode=paced  +exp=126 +mbexp=126
        run m_fast      ${BB}_2t $R +mode=fast   +exp=126 +mbexp=126
        run m_copy      ${BB}_2k $R +mode=copy   +exp=126 +mbexp=126
        run m_fast_c    ${BB}_2t $R +mode=fast   +exp=126 +mbexp=126 +slow=1
        run m_fast_sw   ${BB}_2t $R +mode=fast   +exp=126 +mbexp=126 +slow=2
        run m_paced_c   ${BB}_2t $R +mode=paced  +exp=126 +mbexp=126 +slow=1
        run m_copy_c    ${BB}_2k $R +mode=copy   +exp=126 +mbexp=126 +slow=1
        run m_rules     ${BB}_2t $R +mode=fast   +exp=126 +mbexp=126 +slow=1 +rules
        run o_native    b110_2l $R +mode=native +exp=2
        run o_fast      b110_2l $R +mode=fast   +exp=2
        run o_fast_cx   b110_2l $R +mode=fast   +exp=2 +cxrom=1
        run o_copy      b110_2m $R +mode=copy
        # (ROM_SPLIT: the same boot on the build with room for a ROM 3's banks FC/FD)
        run ms_fast     ${BB}_2p $R +mode=fast   +exp=126 +mbexp=126
        run ms_copy     ${BB}_2j $R +mode=copy   +exp=126 +mbexp=126 +slow=1
        # ... and a ROM 3 image booted where one is given: the card reads which ROM it is at the
        # copy.  With its banks FC/FD the socket's (n3_sock), in the expansion memory beside
        # banks FE/FF in block RAM (n3_split) and with the whole image there (n3_far)
        if [[ -n "${ROM3:-}" && -f "${ROM3:-}" ]]; then
            DO_ROM3=1
            R3="+rom=$ROM3 +steps=$STEPS +wlog=wstream.txt"
            run n3_sock     ${BB}_2k $R3 +mode=copy  +exp=126 +mbexp=126
            run n3_split    ${BB}_2j $R3 +mode=copy  +exp=126 +mbexp=126
            run n3_split_c  ${BB}_2j $R3 +mode=copy  +exp=126 +mbexp=126 +slow=1
            run n3_far      ${BB}_2g $R3 +mode=copy  +exp=126 +mbexp=126
        else
            echo "NOTE: ROM3 not set - the ROM 3 boot is skipped"
        fi
    elif [[ "$SUITE" == "rom" ]]; then
        echo "rom suite: set ROM=<path to a 128 KB ROM 01 image>"; exit 1
    else
        echo "NOTE: ROM not set - the ROM 01 end-to-end suite is skipped"
    fi
fi
wait

# ---------------------------------------------------------------- results
fail=0
printf '%-12s %-5s %s\n' run result summary
for n in "${NAMES[@]}"; do
    log="$OUT/$n/sim.log"
    if grep -q '^PASS$' "$log"; then res=PASS; else res=FAIL; fail=1; fi
    printf '%-12s %-5s %s\n' "$n" "$res" "$(grep -E '^---- run:' "$log" | sed 's/^---- run: //')"
    if [[ $res == FAIL ]]; then grep -E "ERROR|FAIL|TIMEOUT|%Error" "$log" | head -8; fi
done

same() {    # label, reference run, other runs...: step hash and write stream must be identical
    local label="$1" ref="$2"; shift 2
    local h0 h t
    if [[ ! -f "$OUT/$ref/sim.log" || " ${NAMES[*]} " != *" $ref "* ]]; then echo "$label: skipped ($ref was not run)"; return 0; fi
    h0="$(grep -E '^---- point reached' "$OUT/$ref/sim.log")"
    t="$(grep -E '^---- time:' "$OUT/$ref/sim.log" | sed 's/^---- time: //')"
    echo "$label: $ref ${h0#---- }; write stream $(wc -l < "$OUT/$ref/wstream.txt" | tr -d ' ') writes"
    echo "  $ref: $t"
    for n in "$@"; do
        if [[ " ${NAMES[*]} " != *" $n "* ]]; then echo "  $n: not run"; continue; fi
        h="$(grep -E '^---- point reached' "$OUT/$n/sim.log")"
        t="$(grep -E '^---- time:' "$OUT/$n/sim.log" | sed 's/^---- time: //')"
        if [[ -z "$h0" || "$h" != "$h0" ]]; then
            echo "  $n: DIFFERENT POINT: ${h#---- }"; fail=1
        elif ! cmp -s "$OUT/$ref/wstream.txt" "$OUT/$n/wstream.txt"; then
            echo "  $n: same point, WRITE STREAM DIFFERS:"; fail=1
            diff "$OUT/$ref/wstream.txt" "$OUT/$n/wstream.txt" | head -6
        else
            echo "  $n: same point, identical write stream; $t"
        fi
    done
}
if [[ "$SUITE" == "program" || "$SUITE" == "all" ]]; then
    same "test program" e_native e_paced e_fast e_fast100 e_dl108 e_dl100 e_dx100 e_dx108 e_dx110 e_copy
    same "test program, two expansion banks" f_native f_paced f_fast g_paced g_fast
    same "test program, 126 expansion banks, Mega II RAM read from the card's copy" j_native j_fast j_fast_c j_fast_sw j_paced_c j_copy_c j_rules
fi
if [[ $DO_ROM -eq 1 ]]; then
    same "ROM 01 boot ($STEPS steps)" r_native r_paced r_fast r_fast_cx r_fast100 r_f816 r_dl108 r_dl100 r_dx100 r_dx108 r_dx110 r_copy
    same "ROM 01 boot, two expansion banks ($STEPS steps)" s_native s_fast t_paced t_fast
    same "ROM 01 boot, 126 expansion banks ($STEPS steps)" m_native m_paced m_fast m_copy m_fast_c m_fast_sw m_paced_c m_copy_c m_rules ms_fast ms_copy
    same "ROM 01 boot, the line memory on block RAM ($STEPS steps)" o_native o_fast o_fast_cx
    same "ROM 01 boot, the line memory, no expansion ($STEPS steps)" r_native o_copy
fi
if [[ ${DO_ROM3:-0} -eq 1 ]]; then
    same "ROM 3 boot, 126 expansion banks ($STEPS steps)" n3_sock n3_split n3_split_c n3_far
fi
for n in "${NAMES[@]}"; do
    case "$n" in d*|e_dl*|r_dl*|x*|y*|z*|w*|v*|c_*|e_dx*|r_dx*|e_copy|r_copy|f_*|s_*|g_*|t_*|u_*|m_*|l_*|o_*|k_*|j_*|q_*|a_*|ps_*|js_*|s3_*|f3_*|k3_*|ms_*|n3_*) grep -E '^---- (local reads|near memory|step lengths|ROM copy|ROM 3|gs_accel|expansion memory|copy of Mega II|speed rules)' "$OUT/$n/sim.log" | sed "s/^---- /$n: /" ;; esac
done
for n in "${NAMES[@]}"; do
    grep -E '^---- socket timing' "$OUT/$n/sim.log" | sed "s/^---- /$n: /"
done > "$OUT/timing.txt"
echo "socket timing per run: $OUT/timing.txt"
if [[ $fail -eq 0 ]]; then echo "PASS"; else echo "FAIL"; fi
exit $fail
