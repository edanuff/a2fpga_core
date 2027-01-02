#!/usr/bin/env bash
#
# build120.sh — a 120 MHz build of the a2mega 138K core's accelerator (60 MHz
# steps), screened: the project's default is 115 MHz, which closes in every
# placement; 120 MHz closes in about nine placements of ten.  This script makes
# the project's 120 MHz variant, places it in batches, keeps only a placement
# that passes every check below, and writes it out as one artifact with its
# record.  A 120 MHz bitstream made any other way is not a checked build.
#
# Usage:
#   tools/build120.sh [-o DIR] [-n ROLLS] [-b BATCHES] [-a ASK] [-s SEED[,SEED...]]
#     -o DIR      where to work and where artifact/ is written (default
#                 $ROLL_FARM_DIR or $TMPDIR/a2fpga_rolls, then build120_<commit>_<stamp>/)
#     -n ROLLS    placements per batch (default 3, side by side)
#     -b BATCHES  batches before giving up (default 3)
#     -a ASK      setup uncertainty asked of clk_gs, ns (default 1.05).  The pass
#                 line does not move with it: see "margin" below.
#     -s SEEDS    build stamps of the first batch (14 digits each), to reproduce
#                 a recorded placement; later batches take the time
#   Environment: GW_SH (default: GowinIDE V1.9.12.04-1; the rate needs the delay
#   data of V1.9.12.02 or later), MARGIN (default 0.5), ALLOW_DIRTY=1 (build from
#   a tree with uncommitted build inputs; the record then says NOT SHIPPABLE).
#
# What a placement must pass:
#   1. a bitstream, and no hold violation on any clock;
#   2. margin: on every clock, reported worst setup slack plus the setup
#      uncertainty the constraints ask of that clock is MARGIN (0.5 ns) or more.
#      clk_gs is asked for more than 0.5 (the placer stops at the line it is
#      given), so its reports list "violations" on placements that pass; the
#      tool's exit code is not the verdict here.
#   3. tools/gs_accel_netlist_check.py on the placement's own netlist and the
#      variant's constraints: every register a two-clk path of the core ends on
#      is held outside a step's edge, and the constraints are the ones that were
#      read (their pins are below; when a2mega_138b.sdc changes, read the change,
#      run the check without the two options and put the values it prints here).
# Of the placements of one batch that pass, the one with the largest least
# margin is kept.  Placements that fail are listed in the record with the reason.
#
# Output (<DIR>/artifact/): a2mega_138B_120.fs, its timing and resource reports,
# and BUILD120.txt (commit, toolchain, build stamp, sha256, margins, the netlist
# check's result, every placement tried).  Exit 0 with an artifact, 1 without.
# Nothing under boards/a2mega/impl/ is touched, and nothing is flashed.  The
# artifact has passed timing and the netlist check; it has not run on a card.
#
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BD="$REPO/boards/a2mega"
BASE=a2mega_138B; NAME=a2mega_138B_120; TAG=120
PERIOD=8.333; HALF=4.167
# the netlist check's pins for the 120 MHz variant of hdl/a2mega_138b.sdc
GATE_EXC="98,4f28509a36b55753"; GATE_TXT="4009276a5f7c7823"
GATE_ARGS=(--core-regs 447 --copies 9 --dd on --index-regs 58,74,65,97,42,24,46,41 --two-clk-regs 228 --not-decided 16 --into-core 6,29)

out=""; rolls=3; batches=3; ask=1.05; seeds=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        -o) out="$2"; shift 2 ;;
        -n) rolls="$2"; shift 2 ;;
        -b) batches="$2"; shift 2 ;;
        -a) ask="$2"; shift 2 ;;
        -s) seeds="$2"; shift 2 ;;
        -h|--help) sed -n '2,/^set -uo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "unknown option: $1"; exit 2 ;;
    esac
done
MARGIN="${MARGIN:-0.5}"
export GW_SH="${GW_SH:-/Applications/GowinIDE V1.9.12.04-1.app/Contents/Resources/Gowin_EDA/IDE/bin/gw_sh}"
[[ -x "$GW_SH" ]] || { echo "no gw_sh at $GW_SH (set GW_SH; V1.9.12.02 or later)"; exit 2; }
[[ "$rolls" =~ ^[0-9]+$ && "$batches" =~ ^[0-9]+$ && "$rolls" -ge 1 && "$batches" -ge 1 ]] || { echo "-n and -b are positive integers"; exit 2; }
[[ "$ask" =~ ^[0-9]+(\.[0-9]+)?$ ]] || { echo "-a is a number of ns"; exit 2; }

cd "$REPO" || exit 2
commit="$(git rev-parse HEAD)"
dirty="$(git status --porcelain -- hdl boards/a2mega/hdl "boards/a2mega/$BASE.gprj" boards/a2mega/impl tools)"
if [[ -n "$dirty" && "${ALLOW_DIRTY:-0}" != 1 ]]; then
    echo "uncommitted build inputs (commit them, or ALLOW_DIRTY=1 for a build that is not shippable):"; echo "$dirty"; exit 2
fi
if [[ -z "$out" ]]; then
    tmp="${TMPDIR:-/tmp}"; out="${ROLL_FARM_DIR:-${tmp%/}/a2fpga_rolls}/build120_${commit:0:8}_$(date +%Y%m%d%H%M%S)"
fi
mkdir -p "$out" || exit 2
REC="$out/BUILD120.txt"

# ---- the 120 MHz variant of the project: the define, and the period in the constraints
variant_files=("$BD/$NAME.gprj" "$BD/$NAME.gprj.user" "$BD/hdl/a2mega_138b_${TAG}_defines.v" "$BD/hdl/a2mega_138b_$TAG.sdc" "$BD/impl/${NAME}_process_config.json")
cleanup() { rm -f "${variant_files[@]}"; }
trap cleanup EXIT
python3 - "$BD" "$BASE" "$NAME" "$TAG" "$PERIOD" "$HALF" "$ask" <<'PY' || { echo "could not make the 120 MHz variant"; exit 2; }
import sys, os, re, json
bd, base, name, tag, per, half, ask = sys.argv[1:8]
rd = lambda p: open(os.path.join(bd, p)).read()
def wr(p, s): open(os.path.join(bd, p), "w").write(s)
def one(s, rx, new):
    s2, n = re.subn(rx, new, s, flags=re.M)
    if n != 1: sys.exit("a2mega_138b.sdc: expected one line matching %r, found %d" % (rx, n))
    return s2
d = rd("hdl/a2mega_138b_defines.v")
if re.search(r"A2MEGA_GS_ACCEL_1\d\d", re.sub(r"//.*", "", d)): sys.exit("hdl/a2mega_138b_defines.v already sets an accelerator rate")
wr("hdl/a2mega_138b_%s_defines.v" % tag, d + "\n// tools/build120.sh\n`define A2MEGA_GS_ACCEL_120\n")
s = rd("hdl/a2mega_138b.sdc")
s = one(s, r"^create_clock -name clk_gs -period [0-9.]+ -waveform \{0 [0-9.]+\}", "create_clock -name clk_gs -period %s -waveform {0 %s}" % (per, half))
s = one(s, r"^set_clock_uncertainty [0-9.]+ -setup -from \[get_clocks \{clk_gs\}\]", "set_clock_uncertainty %s -setup -from [get_clocks {clk_gs}]" % ask)
s = one(s, r"^set_max_delay [0-9.]+ -from \[get_regs \{u_acc/u_brk/ce_c", "set_max_delay %s -from [get_regs {u_acc/u_brk/ce_c" % per)
wr("hdl/a2mega_138b_%s.sdc" % tag, s)
g = rd(base + ".gprj")
for a, b in (("hdl/a2mega_138b_defines.v", "hdl/a2mega_138b_%s_defines.v" % tag), ("hdl/a2mega_138b.sdc", "hdl/a2mega_138b_%s.sdc" % tag)):
    if g.count(a) != 1: sys.exit("%s.gprj: expected one %s" % (base, a))
    g = g.replace(a, b)
wr(name + ".gprj", g)
# (a SERDES project needs its .gprj.user: without it place-and-route stops with CM2031)
wr(name + ".gprj.user", rd(base + ".gprj.user").replace("/" + base + ".", "/" + name + ".").replace("/" + base + "_syn", "/" + name + "_syn"))
c = json.loads(rd("impl/%s_process_config.json" % base)); c["OUTPUT_BASE_NAME"] = name
wr("impl/%s_process_config.json" % name, json.dumps(c, indent=1) + "\n")
PY

{
    echo "a2mega 138K core, accelerator at 120 MHz (A2MEGA_GS_ACCEL_120), by tools/build120.sh"
    echo "commit: $commit"
    [[ -n "$dirty" ]] && { echo "NOT SHIPPABLE: built with uncommitted build inputs:"; echo "$dirty"; }
    echo "toolchain: $GW_SH"
    echo "constraints: hdl/a2mega_138b.sdc with clk_gs period $PERIOD ns and setup uncertainty $ask ns"
    echo "pass line: $MARGIN ns of setup margin on every clock (reported slack + that clock's setup uncertainty), no hold violation, the netlist check"
    echo "started: $(date '+%Y-%m-%d %H:%M:%S %Z')"
    echo
    echo "placements:"
} > "$REC"

pick=""
for ((b = 1; b <= batches && ${#pick} == 0; b++)); do
    farm="$out/batch_$b"
    echo "== batch $b of $batches: $rolls placements ($(date '+%H:%M:%S'))"
    s_arg=(); [[ $b -eq 1 && -n "$seeds" ]] && s_arg=(-s "$seeds")
    tools/roll_farm.sh a2mega -g "$NAME.gprj" -n "$rolls" -j 3 -c 3000 -k -o "$farm" ${s_arg[@]+"${s_arg[@]}"} > "$farm.log" 2>&1
    [[ -f "$farm/summary.json" ]] || { echo "batch $b produced no summary; see $farm.log" | tee -a "$REC"; continue; }
    pick="$(python3 - "$farm" "$NAME" "$BD/hdl/a2mega_138b_$TAG.sdc" "$MARGIN" "$REC" "$b" "$REPO" "$GATE_EXC" "$GATE_TXT" "${GATE_ARGS[@]}" <<'PY'
import sys, os, re, json, glob, subprocess
farm, name, sdc, margin, rec, batch, repo, exc, txt = sys.argv[1:10]; gate_args = sys.argv[10:]
margin = float(margin)
unc = {m.group(2): float(m.group(1)) for m in re.finditer(r"^set_clock_uncertainty ([0-9.]+) -setup -from \[get_clocks \{(\w+)\}\]", open(sdc).read(), re.M)}
best = None; lines = []
for d in sorted(glob.glob(os.path.join(farm, "results", "roll_*"))):
    n = os.path.basename(d); why = []; least = None; gate = "not run"
    meta = dict(l.strip().split("=", 1) for l in open(os.path.join(d, "meta.txt")) if "=" in l) if os.path.exists(os.path.join(d, "meta.txt")) else {}
    fs = os.path.join(d, "impl", "pnr", name + ".fs"); tr = os.path.join(d, "impl", "pnr", name + "_tr_content.html")
    if not (os.path.exists(fs) and os.path.exists(tr)): why.append("no bitstream or no timing report")
    else:
        r = json.loads(subprocess.run([sys.executable, os.path.join(repo, "tools", "roll_timing.py"), "--json", tr], capture_output=True, text=True, check=True).stdout)[0]
        if r["hold_violations"]: why.append("%d hold violations" % r["hold_violations"])
        real = {}
        for ck in r["clocks"]:
            s = r["worst_setup"].get(ck, r["setup_lower_bound"].get(ck))
            if s is None: why.append("no setup figure for " + ck); continue
            real[ck] = s + unc.get(ck, 0.0)
        for ck, v in sorted(real.items(), key=lambda kv: kv[1]):
            if v < margin - 1e-9: why.append("%s %+.3f ns" % (ck, v))
        if real: least = min(real.values()); lowck = min(real, key=real.get)
        vg = os.path.join(farm, n, "boards", "a2mega", "impl", "gwsynthesis", name + ".vg")
        g = subprocess.run([sys.executable, "-B", os.path.join(repo, "tools", "gs_accel_netlist_check.py"), vg] + gate_args + ["--exceptions", exc, "--sdc-text", txt, "--sdc", sdc], capture_output=True, text=True)
        gate = (g.stdout.strip().splitlines() or ["no output"])[-1]
        if g.returncode != 0: why.append("netlist check exit %d" % g.returncode)
        open(os.path.join(d, "netlist_check.txt"), "w").write(g.stdout + g.stderr)
    ok = not why
    lines.append("  batch %s %s stamp %s: %s%s | %s" % (batch, n, meta.get("seed", "?"), "PASS" if ok else "FAIL (" + "; ".join(why) + ")",
                 "" if least is None else ", least margin %+.3f ns (%s)" % (least, lowck), gate))
    if ok and (best is None or least > best[0]): best = (least, d)
open(rec, "a").write("\n".join(lines) + "\n")
print("\n".join(lines), file=sys.stderr)
print(best[1] if best else "")
PY
)"
    # the working copies were kept for their netlists only
    for d in "$farm"/roll_*; do [[ -d "$d" ]] && rm -rf "$d"; done
done

if [[ -z "$pick" ]]; then
    { echo; echo "NO ARTIFACT: no placement of $batches batches passed."; } | tee -a "$REC"
    exit 1
fi
art="$out/artifact"; mkdir -p "$art"
cp "$pick/impl/pnr/$NAME.fs" "$pick/impl/pnr/$NAME.rpt.txt" "$pick/impl/pnr/${NAME}_tr_content.html" "$pick/netlist_check.txt" "$pick/meta.txt" "$art/" 2>/dev/null
{
    echo
    echo "ARTIFACT: $(basename "$(dirname "$pick")")/$(basename "$pick")"
    grep -E "^(seed|pnr)=" "$pick/meta.txt"
    echo "sha256: $(shasum -a 256 "$art/$NAME.fs" | cut -c1-64)  $NAME.fs"
    echo "finished: $(date '+%Y-%m-%d %H:%M:%S %Z')"
    echo "Passed timing at the line above and the netlist check.  Not run on a card by this script."
} >> "$REC"
cp "$REC" "$art/"
echo "artifact: $art/$NAME.fs"
tail -5 "$REC"
exit 0
