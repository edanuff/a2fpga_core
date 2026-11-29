#!/usr/bin/env python3
"""
roll_timing.py — one-line (or JSON) timing digest of Gowin *_tr_content.html reports.

Pulls the numbers a timing-closure campaign compares across rolls:
  - setup / hold violated endpoint counts (the build.sh verdict),
  - per-clock worst setup and hold slack, taken from the 25-worst-path tables
    (a clock absent from a table has every path better than the 25th worst,
    shown as ">=" that value),
  - per-clock setup / hold TNS (Total Negative Slack) and endpoint counts,
  - per-clock constraint vs. actual Fmax.

Usage:
  tools/roll_timing.py <tr_content.html> [...]        # text table, one block per report
  tools/roll_timing.py --json <tr_content.html> [...] # JSON list
  tools/roll_timing.py --summary <tr_content.html> ... # one compact row per report
                                                       # + a MIN row (worst slack per clock)
The MIN row is the number the no-skating rule asks for: the minimum margin per
clock across every roll of the same source (docs/gotchas.md, Timing closure).
"""
import argparse, html, json, os, re, sys


def tokens(path):
    raw = open(path, encoding="utf-8", errors="replace").read()
    txt = re.sub(r"<[^>]+>", "|", raw)
    txt = html.unescape(txt)
    toks = [t.strip() for t in txt.split("|")]
    return [t for t in toks if t]


def find(toks, label):
    for i, t in enumerate(toks):
        if t == label:
            return i
    return -1


_num = re.compile(r"^-?\d+(\.\d+)?$")


def parse_paths_table(toks, title):
    """Return {clock: worst_slack} from a 'Setup Paths Table' / 'Hold Paths Table'.
    Row layout: N slack from to from_clk to_clk relation skew data."""
    i = find(toks, title)
    out = {}
    if i < 0:
        return out, None
    # skip to the header's last column then walk rows
    j = find(toks[i:], "Data Delay")
    if j < 0:
        return out, None
    j += i + 1
    nth = None
    while j + 8 < len(toks) and _num.match(toks[j]) and _num.match(toks[j + 1]):
        slack = float(toks[j + 1])
        to_clk = toks[j + 5].split(":")[0]
        out[to_clk] = min(out.get(to_clk, slack), slack)
        nth = slack
        j += 9
    return out, nth  # nth = slack of the last (worst-listed) row


def parse_tns(toks):
    i = find(toks, "Total Negative Slack Summary:")
    out = {}
    if i < 0:
        return out
    j = find(toks[i:], "Number of Endpoints")
    if j < 0:
        return out
    j += i + 1
    while j + 3 < len(toks) and toks[j + 1] in ("Setup", "Hold") and _num.match(toks[j + 2]):
        out.setdefault(toks[j], {})[toks[j + 1].lower()] = (float(toks[j + 2]), int(toks[j + 3]))
        j += 4
    return out


def parse_fmax(toks):
    i = find(toks, "Max Frequency Summary:")
    out = {}
    if i < 0:
        return out
    j = find(toks[i:], "Entity")
    if j < 0:
        return out
    j += i + 1
    mhz = re.compile(r"^(-?\d+(\.\d+)?)\(MHz\)$")
    while j + 5 < len(toks) and toks[j].isdigit() and mhz.match(toks[j + 2]):
        out[toks[j + 1]] = (float(mhz.match(toks[j + 2]).group(1)),
                            float(mhz.match(toks[j + 3]).group(1)) if mhz.match(toks[j + 3]) else None)
        j += 6
    return out


def count_after(toks, label):
    i = find(toks, label)
    if i >= 0 and i + 1 < len(toks) and toks[i + 1].isdigit():
        return int(toks[i + 1])
    return None


def digest(path):
    toks = tokens(path)
    setup, setup_nth = parse_paths_table(toks, "Setup Paths Table")
    hold, hold_nth = parse_paths_table(toks, "Hold Paths Table")
    return {
        "report": path,
        "setup_violations": count_after(toks, "Numbers of Setup Violated Endpoints"),
        "hold_violations": count_after(toks, "Numbers of Hold Violated Endpoints"),
        "worst_setup": setup,       # clock -> ns (only clocks present among the 25 worst)
        "worst_hold": hold,
        "setup_table_floor": setup_nth,  # a clock not listed is >= this
        "hold_table_floor": hold_nth,
        "tns": parse_tns(toks),     # clock -> {setup:(tns,n), hold:(tns,n)}
        "fmax": parse_fmax(toks),   # clock -> (constraint, actual)
    }


def fmt_slack(d, clk, floor):
    if clk in d:
        return f"{d[clk]:+.3f}"
    if floor is not None:
        return f">={floor:+.3f}"
    return "-"


def clocks_of(d):
    seen = []
    for k in list(d["fmax"]) + list(d["tns"]) + list(d["worst_setup"]) + list(d["worst_hold"]):
        if k not in seen:
            seen.append(k)
    return seen


def print_block(d):
    print(f"{d['report']}")
    print(f"  setup violations: {d['setup_violations']}   hold violations: {d['hold_violations']}")
    print(f"  {'clock':<12} {'w.setup':>9} {'w.hold':>9} {'TNS.s':>9} {'#':>4} {'constr':>9} {'Fmax':>9}")
    for clk in clocks_of(d):
        tns = d["tns"].get(clk, {}).get("setup", (0.0, 0))
        fm = d["fmax"].get(clk, (None, None))
        print(f"  {clk:<12} {fmt_slack(d['worst_setup'], clk, d['setup_table_floor']):>9} "
              f"{fmt_slack(d['worst_hold'], clk, d['hold_table_floor']):>9} "
              f"{tns[0]:>9.3f} {tns[1]:>4} "
              f"{(fm[0] if fm[0] is not None else float('nan')):>9.3f} "
              f"{(fm[1] if fm[1] is not None else float('nan')):>9.3f}")


def print_summary(ds):
    clocks = []
    for d in ds:
        for c in clocks_of(d):
            if c not in clocks:
                clocks.append(c)
    name_w = max(8, max(len(os.path.basename(os.path.dirname(os.path.dirname(os.path.dirname(d["report"])))) or "roll")
                        for d in ds)) if ds else 8
    hdr = f"{'roll':<{name_w}} {'setup':>5} {'hold':>5}  " + " ".join(f"{c:>16}" for c in clocks)
    print(hdr)
    print("-" * len(hdr))
    mins = {}
    for d in ds:
        # roll name = directory three levels above impl/pnr/<file>, else the file
        parts = os.path.normpath(d["report"]).split(os.sep)
        name = parts[-4] if len(parts) >= 4 and parts[-3] == "impl" else os.path.basename(d["report"])
        cells = []
        for c in clocks:
            s = fmt_slack(d["worst_setup"], c, d["setup_table_floor"])
            h = fmt_slack(d["worst_hold"], c, d["hold_table_floor"])
            cells.append(f"{s + '/' + h:>16}")
            if c in d["worst_setup"]:
                mins.setdefault(c, [None, None])
                v = d["worst_setup"][c]
                mins[c][0] = v if mins[c][0] is None else min(mins[c][0], v)
            if c in d["worst_hold"]:
                mins.setdefault(c, [None, None])
                v = d["worst_hold"][c]
                mins[c][1] = v if mins[c][1] is None else min(mins[c][1], v)
        sv = d["setup_violations"]; hv = d["hold_violations"]
        print(f"{name:<{name_w}} {str(sv):>5} {str(hv):>5}  " + " ".join(cells))
    if len(ds) > 1:
        cells = []
        for c in clocks:
            m = mins.get(c, [None, None])
            s = f"{m[0]:+.3f}" if m[0] is not None else "-"
            h = f"{m[1]:+.3f}" if m[1] is not None else "-"
            cells.append(f"{s + '/' + h:>16}")
        print(f"{'MIN':<{name_w}} {'':>5} {'':>5}  " + " ".join(cells))
    print("cells are worst setup/hold slack in ns; '>=' = not among the 25 worst paths; MIN = across rolls")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("reports", nargs="+")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--summary", action="store_true")
    a = ap.parse_args()
    ds = []
    for p in a.reports:
        if not os.path.isfile(p):
            print(f"!! missing report: {p}", file=sys.stderr)
            continue
        ds.append(digest(p))
    if a.json:
        print(json.dumps(ds, indent=2))
    elif a.summary:
        print_summary(ds)
    else:
        for d in ds:
            print_block(d)
    return 0 if len(ds) == len(a.reports) else 1


if __name__ == "__main__":
    sys.exit(main())
