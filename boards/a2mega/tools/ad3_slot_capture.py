#!/usr/bin/env python3
"""Apple II slot captures with an Analog Discovery 2/3: clocks and bus read timing.

Listen-only. No hardware trigger is used anywhere: every shot is one full
instrument buffer taken at once (trigger source "none"), many shots are taken
back to back, and everything is found in software afterwards. The raw shots
are saved, so any other analysis can be run on the same data later.

Three modes, one per run (each opens the instrument configuration with the
deepest buffer for what it needs):

  clocks-digital   7M, PHI0, PHI1, Q3 on DIO0-3 at 100 MS/s. Pulse widths,
                   periods (the long cycle shows up as a second PHI0 period),
                   short pulses (glitches), edge-to-edge skews.
  clocks-analog    two clock lines on scope CH1/CH2 at 100 MS/s. Levels,
                   rise/fall time between 0.8 V and 2.0 V, and the number of
                   edges that ring back through 2.0 V / 0.8 V or cross 1.4 V
                   more than once (what a receiver would see as extra edges).
                   Both clock modes end with a DOUBLE-TRIGGER MODEL: the
                   captured line is sampled the way the card samples it (54 MHz,
                   four sampling phases; three thresholds in the analog mode)
                   and the rising edges a plain synchroniser would count, and a
                   3-equal-samples filter would count, are set against the
                   edges the line really made. "+N" is N double triggers.
  lcread           PHI0, R/W, /DMA, /INH, A12-A15, D0-D7 on DIO0-15 at
                   100 MS/s. For every bus cycle: who ran it (/DMA low = Z80
                   card), read or write, address region, and how long before
                   the PHI0 falling edge the data bus last changed (the read
                   margin), when the address settled, when /INH fell, and how
                   long the data held after PHI0 fell. Grouped so that Z80
                   reads from $D000-$FFFF with /INH low can be compared with
                   Z80 reads from main RAM, with and without a given card.

Default wiring (slot edge pin numbers; check them against the breakout silk):
  clocks-digital  DIO0=7M(36) DIO1=PHI0(40) DIO2=PHI1(38) DIO3=Q3(37)
  clocks-analog   CH1 and CH2 = any two of those (name them with --names)
  lcread          DIO0=PHI0(40) DIO1=R/W(18) DIO2=/DMA(22) DIO3=/INH(32)
                  DIO4-7=A12-A15(14-17) DIO8-15=D0-D7(49..42)
  ground          slot pin 26
Change the DIO assignment with --map NAME=n,NAME=n (lcread needs PHI0, RW,
DMA, INH, A12..A15, D0..D7; leave lines out with NAME=-1 and that part of the
analysis is skipped: fewer leads disturb the bus less).

    ad3_slot_capture.py clocks-digital --out clk_bare --note "LC only, no a2p25"
    ad3_slot_capture.py clocks-analog --names PHI1,7M --out clk_phi1_7m
    ad3_slot_capture.py lcread --shots 300 --out lc_a2p25_in --note "60K idle"
    ad3_slot_capture.py --selftest          # checks the analysis, no device

Output: a report on stdout and in <out>.txt, and <out>.raw (one JSON header
line, then the shots: uint16 little-endian samples for the digital modes,
int16 millivolts CH1 then CH2 for clocks-analog).

Limits. 100 MS/s is 10 ns per sample: every time below is +-10 ns, and
anything shorter than 10 ns is invisible. Flying leads add capacitance to the
lines they touch and limit what the analog channels can show of an edge; a
"clean" analog edge here is not proof of a clean edge at the nanosecond
scale. Check that the machine still behaves the same with the leads attached
before reading anything into a capture.
"""
import sys, argparse, ctypes, time, json, array

DECI_ANALOG_IN_BUF, DECI_DIGITAL_IN_BUF = 7, 9
STS_DONE = 2


def load_dwf():
    import platform
    if platform.system() == "Darwin":
        for cand in ("/Library/Frameworks/dwf.framework/dwf",
                     "/Applications/WaveForms.app/Contents/Frameworks/dwf.framework/Versions/A/dwf"):
            try:
                return ctypes.cdll.LoadLibrary(cand)
            except OSError:
                continue
        raise OSError("dwf library not found — install WaveForms")
    if platform.system() == "Windows":
        return ctypes.cdll.dwf
    return ctypes.cdll.LoadLibrary("libdwf.so")


# ---------------------------------------------------------------- statistics

def pct(sorted_vals, p):
    if not sorted_vals:
        return None
    k = min(len(sorted_vals) - 1, max(0, int(round(p / 100.0 * (len(sorted_vals) - 1)))))
    return sorted_vals[k]


def summ(vals, unit="ns"):
    if not vals:
        return "n=0"
    s = sorted(vals)
    return "n=%d  min %.0f  p5 %.0f  median %.0f  p95 %.0f  max %.0f %s" % (
        len(s), s[0], pct(s, 5), pct(s, 50), pct(s, 95), s[-1], unit)


def top_values(vals, k=4):
    c = {}
    for v in vals:
        c[v] = c.get(v, 0) + 1
    return ", ".join("%.0f x%d" % (v, n) for v, n in sorted(c.items(), key=lambda x: -x[1])[:k])


# ------------------------------------------------------------ digital clocks

def runs_of(bits):
    """[(level, start, length)] for a list of 0/1."""
    out = []
    start = 0
    for i in range(1, len(bits)):
        if bits[i] != bits[i - 1]:
            out.append((bits[i - 1], start, i - start))
            start = i
    out.append((bits[-1], start, len(bits) - start))
    return out


def nearest(edges_a, edges_b):
    """For each edge in a, signed distance to the nearest edge in b."""
    out = []
    if not edges_b:
        return out
    j = 0
    for e in edges_a:
        while j + 1 < len(edges_b) and abs(edges_b[j + 1] - e) <= abs(edges_b[j] - e):
            j += 1
        out.append(edges_b[j] - e)
    return out


class ClockStats:
    def __init__(self, names, dt_ns):
        self.names = names
        self.dt = dt_ns
        self.hi = {n: [] for n in names}
        self.lo = {n: [] for n in names}
        self.per = {n: [] for n in names}
        self.skew = {}
        self.rx = {n: [0, 0, 0] for n in names}         # real rises x phases, plain, filtered
        self._bits = {}
        self.pairs = [("PHI0", "rise", "PHI1", "fall"), ("PHI0", "fall", "PHI1", "rise"),
                      ("PHI0", "rise", "7M", "any"), ("PHI0", "fall", "7M", "any"),
                      ("PHI1", "rise", "7M", "any"), ("PHI0", "rise", "Q3", "rise"),
                      ("PHI1", "rise", "Q3", "rise")]

    def add_shot(self, samples, bitmap):
        edges = {}
        for n in self.names:
            b = bitmap[n]
            bits = [(x >> b) & 1 for x in samples]
            rr = runs_of(bits)
            rise = [s for (lv, s, ln) in rr[1:] if lv == 1]
            fall = [s for (lv, s, ln) in rr[1:] if lv == 0]
            edges[n] = {"rise": rise, "fall": fall, "any": sorted(rise + fall)}
            for (lv, s, ln) in rr[1:-1]:            # first and last run are cut by the shot
                (self.hi if lv else self.lo)[n].append(ln * self.dt)
            self.per[n] += [(rise[i + 1] - rise[i]) * self.dt for i in range(len(rise) - 1)]
            self._bits[n] = (bits, rr)
        # double-trigger model: real edges = runs that are not short pulses
        for n in self.names:
            bits, rr = self._bits[n]
            body = rr[1:-1]
            win = mid_window(rr)
            if not win:
                continue
            med = {lv: pct(sorted(ln for (l2, s2, ln) in body if l2 == lv), 50) for lv in (0, 1)}
            if not med[0] or not med[1]:
                continue
            start, stop = win
            lvl = body[0][0]; real = 0
            for (lv, s2, ln) in body:
                if ln >= 0.4 * med[lv] and lv != lvl:
                    if lv == 1 and start <= s2 < stop:
                        real += 1
                    lvl = lv
            p, f = sampler_model(bits, self.dt, start, stop)
            self.rx[n][0] += real * RX_PHASES; self.rx[n][1] += p; self.rx[n][2] += f
        for (a, ea, b, eb) in self.pairs:
            if a in edges and b in edges:
                key = "%s %s -> nearest %s %s" % (a, ea, b, eb if eb != "any" else "edge")
                self.skew.setdefault(key, []).extend(
                    d * self.dt for d in nearest(edges[a][ea], edges[b][eb]))

    def report(self):
        L = []
        for n in self.names:
            hi, lo, per = self.hi[n], self.lo[n], self.per[n]
            if not hi or not lo:
                L.append("%-5s no edges seen (stuck or not connected)" % n)
                continue
            mh, ml = pct(sorted(hi), 50), pct(sorted(lo), 50)
            sh = sum(1 for v in hi if v < 0.4 * mh)
            sl = sum(1 for v in lo if v < 0.4 * ml)
            L.append("%-5s high  %s" % (n, summ(hi)))
            L.append("%-5s low   %s" % (n, summ(lo)))
            L.append("%-5s period %s   most common: %s" % (n, summ(per), top_values(per)))
            L.append("%-5s short pulses (under 40%% of the median): %d high, %d low  <-- %s" % (
                n, sh, sl, "GLITCHES" if sh or sl else "none"))
            real, p, f = self.rx[n]
            L.append("%-5s double-trigger model (%.0f MHz sampler, %d phases): real rising edges x phases %d, "
                     "plain synchroniser %d (%+d), 3-sample filter %d (%+d)" % (
                         n, RX_HZ / 1e6, RX_PHASES, real, p, p - real, f, f - real))
        for k, v in self.skew.items():
            L.append("%-34s %s" % (k, summ(v)))
        return L


# ------------------------------------------------------------- analog clocks

V_LO, V_MID, V_HI = 0.8, 1.4, 2.0
RX_THRESH = (1.2, 1.5, 2.0)         # receiver thresholds tried by the sampler model
RX_HZ = 54e6                        # the card's logic clock
RX_PHASES = 4


def sampler_model(bits, dt_ns, start, stop, hz=RX_HZ, phases=RX_PHASES):
    """What a receiver clocked at `hz` makes of a thresholded line.

    Returns (plain, filtered): rising edges counted by a plain synchroniser
    and by a 3-equal-samples filter, summed over `phases` sampling phases."""
    # start and stop are sample indices in the MIDDLE of a level, away from any
    # edge. The sampler runs from a little before start to a little after stop,
    # and an edge is counted by when it happened (the filter answers two
    # samples late), so both counts cover exactly the window [start, stop).
    period = 1e9 / hz
    n = len(bits)
    t_lo, t_hi = start * dt_ns, stop * dt_ns
    plain = filt = 0
    for ph in range(phases):
        t = max(0.0, t_lo - 8 * period) + ph * period / phases
        prev = None
        h0 = h1 = None
        state = None
        while t < t_hi + 3 * period:
            i = int(t / dt_ns)
            if i >= n:
                break
            b = bits[i]
            if prev == 0 and b == 1 and t_lo <= t < t_hi:
                plain += 1
            prev = b
            if h0 == h1 == b and b != state:
                if state == 0 and t_lo <= t - 2 * period < t_hi:
                    filt += 1
                state = b
            h0, h1 = h1, b
            t += period
    return plain, filt


def mid_window(rr):
    """Sample indices at the middle of the first and last complete runs."""
    body = rr[1:-1]
    if len(body) < 4:
        return None
    return body[0][1] + body[0][2] // 2, body[-1][1] + body[-1][2] // 2


class AnalogStats:
    def __init__(self, name, dt_ns, settle_ns=150.0):
        self.name = name
        self.dt = dt_ns
        self.settle = max(1, int(round(settle_ns / dt_ns)))
        self.vmin, self.vmax = 99.0, -99.0
        self.rise_t, self.fall_t = [], []
        self.rise_n = self.fall_n = 0
        self.rise_ringback = self.fall_ringback = 0     # back through VIH / VIL after the edge
        self.rise_multi = self.fall_multi = 0           # more than one 1.4 V crossing
        self.hi_lvl, self.lo_lvl = [], []
        self.true_rises = 0
        self.rx = {t: [0, 0] for t in RX_THRESH}        # threshold -> [plain, filtered]

    def add_shot(self, v):
        n = len(v)
        self.vmin = min(self.vmin, min(v)); self.vmax = max(self.vmax, max(v))
        state = None
        last_lo = last_hi = None
        hb = []                                         # the line as a receiver with hysteresis sees it
        i = 0
        while i < n:
            x = v[i]
            if x < V_LO:
                if state == 1 and last_hi is not None:
                    self._edge(v, last_hi, i, falling=True)
                state = 0; last_lo = i
            elif x > V_HI:
                if state == 0 and last_lo is not None:
                    self._edge(v, last_lo, i, falling=False)
                state = 1; last_hi = i
            hb.append(state if state is not None else (1 if x > V_MID else 0))
            i += 1
        # the double-trigger question, asked directly: in a window that starts
        # and ends in the middle of a level, how many rising edges would the
        # card's sampler count, against how many the line really made?
        win = mid_window(runs_of(hb))
        if win:
            a, b = win
            self.true_rises += sum(1 for k in range(max(1, a), b) if hb[k] and not hb[k - 1])
            for t in RX_THRESH:
                bits = [1 if x > t else 0 for x in v]
                p, f = sampler_model(bits, self.dt, a, b)
                self.rx[t][0] += p; self.rx[t][1] += f

    def _edge(self, v, a, b, falling):
        end = min(len(v), b + self.settle)
        if end - b < self.settle or a < 2:
            return                                      # edge too close to the shot's ends
        seg = v[a:end]
        cross = sum(1 for k in range(1, len(seg)) if (seg[k - 1] < V_MID) != (seg[k] < V_MID))
        after = v[b:end]
        if falling:
            self.fall_n += 1
            self.fall_t.append((b - a) * self.dt)
            if any(x > V_LO for x in after): self.fall_ringback += 1
            if cross > 1: self.fall_multi += 1
            self.lo_lvl.append(v[end - 1])
        else:
            self.rise_n += 1
            self.rise_t.append((b - a) * self.dt)
            if any(x < V_HI for x in after): self.rise_ringback += 1
            if cross > 1: self.rise_multi += 1
            self.hi_lvl.append(v[end - 1])

    def report(self):
        L = ["%-5s Vmin %.2f V  Vmax %.2f V   settled high %.2f V  settled low %.2f V" % (
            self.name, self.vmin, self.vmax,
            pct(sorted(self.hi_lvl), 50) or 0.0, pct(sorted(self.lo_lvl), 50) or 0.0)]
        L.append("%-5s rising  edges %d: 0.8->2.0 V in %s" % (self.name, self.rise_n, summ(self.rise_t)))
        L.append("%-5s          back below 2.0 V within %d ns of the edge: %d   crossing 1.4 V more than once: %d" % (
            self.name, self.settle * self.dt, self.rise_ringback, self.rise_multi))
        L.append("%-5s falling edges %d: 2.0->0.8 V in %s" % (self.name, self.fall_n, summ(self.fall_t)))
        L.append("%-5s          back above 0.8 V within %d ns of the edge: %d   crossing 1.4 V more than once: %d" % (
            self.name, self.settle * self.dt, self.fall_ringback, self.fall_multi))
        want = self.true_rises * RX_PHASES
        L.append("%-5s DOUBLE-TRIGGER MODEL: a %.0f MHz sampler, %d sampling phases, real rising edges x phases = %d" % (
            self.name, RX_HZ / 1e6, RX_PHASES, want))
        for t in RX_THRESH:
            p, f = self.rx[t]
            L.append("%-5s   threshold %.1f V: plain synchroniser counts %d (%+d extra)   3-sample filter counts %d (%+d)" % (
                self.name, t, p, p - want, f, f - want))
        return L


# ------------------------------------------------------------ bus read timing

LC_NAMES = ["PHI0", "RW", "DMA", "INH", "A12", "A13", "A14", "A15",
            "D0", "D1", "D2", "D3", "D4", "D5", "D6", "D7"]


class BusStats:
    def __init__(self, bitmap, dt_ns):
        self.m = bitmap
        self.dt = dt_ns
        self.have = lambda n: bitmap.get(n, -1) >= 0
        self.dmask = 0
        for i in range(8):
            if self.have("D%d" % i):
                self.dmask |= 1 << bitmap["D%d" % i]
        self.amask = 0
        for n in ("A12", "A13", "A14", "A15"):
            if self.have(n):
                self.amask |= 1 << bitmap[n]
        self.full_addr = all(self.have(n) for n in ("A12", "A13", "A14", "A15"))
        self.g = {}
        self.cycles = 0
        self.width = []

    def _bit(self, x, n, default):
        return (x >> self.m[n]) & 1 if self.have(n) else default

    def add_shot(self, s):
        pb = self.m["PHI0"]
        n = len(s)
        rises, falls = [], []
        for i in range(1, n):
            a, b = (s[i - 1] >> pb) & 1, (s[i] >> pb) & 1
            if a != b:
                (rises if b else falls).append(i)
        for fi in range(1, len(falls)):
            pf, f = falls[fi - 1], falls[fi]
            r = next((x for x in rises if pf < x < f), None)
            if r is None:
                continue
            nxt = next((x for x in rises if x > f), None)
            if nxt is None:
                continue
            k = s[f - 1]
            dma = self._bit(k, "DMA", 1)
            rw = self._bit(k, "RW", 1)
            inh = self._bit(k, "INH", 1)
            if self.full_addr:
                nib = sum(self._bit(k, "A%d" % (12 + j), 0) << j for j in range(4))
                if nib >= 0xD:
                    region = "$D-$F /INH low " if inh == 0 else "$D-$F /INH high"
                elif nib == 0xC:
                    region = "$Cxxx          "
                else:
                    region = "$0-$B          "
            else:
                region = "/INH low       " if inh == 0 else "/INH high      "
            key = ("Z80 " if dma == 0 else "6502", "read " if rw else "write", region)
            d = self.g.setdefault(key, {"n": 0, "settle": [], "addr": [], "inh": [], "hold": [], "d7": 0})
            d["n"] += 1
            self.cycles += 1
            self.width.append((f - r) * self.dt)
            if self.dmask:
                j = f - 1
                while j > pf and not ((s[j] ^ s[j - 1]) & self.dmask):
                    j -= 1
                d["settle"].append((f - j) * self.dt)           # last data change before PHI0 fell
                j = f
                while j < nxt and not ((s[j] ^ s[j - 1]) & self.dmask):
                    j += 1
                d["hold"].append((j - f) * self.dt)             # first data change after PHI0 fell
                if self.have("D7"):
                    d["d7"] += (k >> self.m["D7"]) & 1
            if self.amask:
                j = f - 1
                while j > pf and not ((s[j] ^ s[j - 1]) & self.amask):
                    j -= 1
                if j > pf:
                    d["addr"].append((j - r) * self.dt)         # last A12-15 change, relative to PHI0 rise
            if self.have("INH") and inh == 0:
                ib = self.m["INH"]
                j = f - 1
                while j > pf and not (((s[j - 1] >> ib) & 1) and not ((s[j] >> ib) & 1)):
                    j -= 1
                if j > pf:
                    d["inh"].append((j - r) * self.dt)          # /INH fall, relative to PHI0 rise

    def report(self):
        L = ["bus cycles analysed: %d   PHI0 high time %s" % (self.cycles, summ(self.width))]
        L.append("'data settled' = last change on D0-7 before PHI0 fell (bigger = more read margin).")
        L.append("'addr' and '/INH fell' are relative to the PHI0 rise (negative = before it).")
        for key in sorted(self.g, key=lambda k: -self.g[k]["n"]):
            d = self.g[key]
            L.append("")
            L.append("%s %s %s  cycles %d%s" % (key[0], key[1], key[2].strip(), d["n"],
                     ("   D7 high in %d" % d["d7"]) if self.have("D7") else ""))
            if d["settle"]:
                L.append("    data settled before PHI0 fall: %s" % summ(d["settle"]))
                L.append("    data held after PHI0 fall:     %s" % summ(d["hold"]))
            if d["addr"]:
                L.append("    last A12-15 change vs PHI0 rise: %s" % summ(d["addr"]))
            if d["inh"]:
                L.append("    /INH fell vs PHI0 rise:          %s" % summ(d["inh"]))
        return L


# ------------------------------------------------------------------ selftest

def selftest():
    ok = True
    dt = 10.0
    # digital clocks: PHI0 980 ns period with one long 1120 ns cycle and one 20 ns glitch
    bm = {"7M": 0, "PHI0": 1, "PHI1": 2, "Q3": 3}
    s = []
    for cyc in range(60):
        half = 49 if cyc != 30 else 56
        for ph in (1, 0):
            for k in range(half):
                m7 = ((len(s) // 7) & 1)
                s.append(m7 | (ph << 1) | ((1 - ph) << 2))
    for k in (2000, 2001):
        s[k] ^= 2                                         # glitch on PHI0
    cs = ClockStats(["7M", "PHI0", "PHI1", "Q3"], dt)
    cs.add_shot(s, bm)
    rep = cs.report()
    per = sorted(cs.per["PHI0"])
    ok &= pct(per, 50) == 980.0 and 1120.0 in per
    ok &= any("PHI0" in l and "GLITCHES" in l for l in rep)
    ok &= any(l.startswith("PHI1") and "none" in l for l in rep)
    ok &= any("Q3" in l and "no edges" in l for l in rep)
    # analog: 40 clean edges and one rising edge that dips back through 1.4 V
    v = []
    for cyc in range(20):
        v += [0.2] * 40 + [1.0, 1.8, 2.6] + [3.6] * 40 + [2.4, 1.2, 0.5]
    v += [0.2] * 40 + [1.0, 1.8, 2.6, 1.2, 2.8] + [3.6] * 40 + [0.2] * 40
    an = AnalogStats("PHI1", dt)
    an.add_shot(v)
    ok &= an.rise_multi == 1 and an.rise_ringback == 1 and an.fall_multi == 0 and an.rise_n >= 20
    want = an.true_rises * RX_PHASES
    ok &= an.rx[1.5][0] > want and an.rx[1.5][1] == want       # plain double-counts the dip, the filter does not
    clean = AnalogStats("CLEAN", dt)
    clean.add_shot(([0.2] * 40 + [1.0, 1.8, 2.6] + [3.6] * 40 + [2.4, 1.2, 0.5]) * 30)
    ok &= all(clean.rx[t][0] == clean.true_rises * RX_PHASES for t in RX_THRESH)
    ok &= cs.rx["PHI0"][1] > cs.rx["PHI0"][0] and cs.rx["PHI1"][1] == cs.rx["PHI1"][0]
    # bus: Z80 LC reads settle 120 ns before the fall, 6502 RAM reads 300 ns before
    m = {n: i for i, n in enumerate(LC_NAMES)}
    b = []

    def cyc(z80, nib, inh, settle, data):
        base = (1 << m["RW"]) | ((0 if z80 else 1) << m["DMA"]) | (inh << m["INH"]) | (nib << m["A12"])
        for k in range(49):                               # PHI0 low (PHI1)
            b.append(base | (0x55 << 8))
        for k in range(49):                               # PHI0 high
            dv = data if k >= 49 - settle else 0x55
            b.append(base | 1 | (dv << 8))
    for i in range(80):
        cyc(True, 0xE, 0, 12, 0xA0 | (i & 15))
        cyc(False, 0x3, 1, 30, 0x80 | (i & 15))
    bs = BusStats(m, dt)
    bs.add_shot(b)
    kz = ("Z80 ", "read ", "$D-$F /INH low ")
    k6 = ("6502", "read ", "$0-$B          ")
    ok &= kz in bs.g and k6 in bs.g
    if ok:
        ok &= pct(sorted(bs.g[kz]["settle"]), 50) == 120.0 and pct(sorted(bs.g[k6]["settle"]), 50) == 300.0
        ok &= pct(sorted(bs.g[kz]["hold"]), 50) == 0.0
    for l in rep + an.report() + bs.report():
        print(l)
    print("selftest", "PASS" if ok else "FAIL")
    return 0 if ok else 1


# -------------------------------------------------------------------- device

def open_device(dwf, deci):
    ndev = ctypes.c_int()
    dwf.FDwfEnum(ctypes.c_int(0), ctypes.byref(ndev))
    if ndev.value == 0:
        sys.exit("no Digilent device found")
    dwf.FDwfParamSet(ctypes.c_int(4), ctypes.c_int(2))            # on close: shut down
    ncfg = ctypes.c_int()
    dwf.FDwfEnumConfig(ctypes.c_int(0), ctypes.byref(ncfg))
    best, best_n = 0, -1
    for i in range(ncfg.value):
        v = ctypes.c_int()
        dwf.FDwfEnumConfigInfo(ctypes.c_int(i), ctypes.c_int(deci), ctypes.byref(v))
        if v.value > best_n:
            best, best_n = i, v.value
    hdwf = ctypes.c_int()
    dwf.FDwfDeviceConfigOpen(ctypes.c_int(0), ctypes.c_int(best), ctypes.byref(hdwf))
    err = ctypes.create_string_buffer(512)
    dwf.FDwfGetLastErrorMsg(err)
    msg = err.value.decode(errors="replace").strip()
    if hdwf.value == 0:
        sys.exit("open failed: %s" % msg)
    if msg:
        print("device warning:", msg.splitlines()[0])
    # listener only: nothing driven, whatever an earlier program left behind
    dwf.FDwfDigitalIOReset(hdwf)
    dwf.FDwfDigitalIOOutputEnableSet(hdwf, ctypes.c_uint(0))
    dwf.FDwfDigitalIOConfigure(hdwf)
    en = ctypes.c_uint(0xFFFF)
    dwf.FDwfDigitalIOOutputEnableGet(hdwf, ctypes.byref(en))
    print("device configuration %d of %d (buffer %d samples); DIO output enable 0x%04X" % (
        best, ncfg.value, best_n, en.value))
    if en.value != 0:
        dwf.FDwfDeviceCloseAll()
        sys.exit("DIO outputs could not be switched off: unplug the instrument, do not connect it")
    return hdwf


def close_device(dwf, hdwf):
    dwf.FDwfDigitalIOOutputEnableSet(hdwf, ctypes.c_uint(0))
    dwf.FDwfDigitalIOConfigure(hdwf)
    en = ctypes.c_uint(0xFFFF)
    dwf.FDwfDigitalIOOutputEnableGet(hdwf, ctypes.byref(en))
    print("DIO output enable at exit: 0x%04X%s" % (
        en.value, "" if en.value == 0 else "  <-- STILL DRIVING, unplug the instrument"))
    dwf.FDwfDeviceCloseAll()


def digital_shots(dwf, hdwf, rate_req, shots):
    base = ctypes.c_double()
    dwf.FDwfDigitalInInternalClockInfo(hdwf, ctypes.byref(base))
    div = max(1, int(round(base.value / rate_req)))
    rate = base.value / div
    maxbuf = ctypes.c_int()
    dwf.FDwfDigitalInBufferSizeInfo(hdwf, ctypes.byref(maxbuf))
    nsamp = maxbuf.value
    dwf.FDwfDigitalInDividerSet(hdwf, ctypes.c_int(div))
    dwf.FDwfDigitalInSampleFormatSet(hdwf, ctypes.c_int(16))
    dwf.FDwfDigitalInBufferSizeSet(hdwf, ctypes.c_int(nsamp))
    dwf.FDwfDigitalInTriggerSourceSet(hdwf, ctypes.c_ubyte(0))     # none: acquire at once
    print("digital in: %.1f MS/s, %d samples per shot (%.0f us), %d shots" % (
        rate / 1e6, nsamp, nsamp / rate * 1e6, shots))
    buf = (ctypes.c_uint16 * nsamp)()
    for rep in range(shots):
        dwf.FDwfDigitalInConfigure(hdwf, ctypes.c_int(1), ctypes.c_int(1))
        sts = ctypes.c_ubyte()
        t0 = time.time()
        while True:
            dwf.FDwfDigitalInStatus(hdwf, ctypes.c_int(1), ctypes.byref(sts))
            if sts.value == STS_DONE:
                break
            if time.time() - t0 > 5:
                raise RuntimeError("capture timeout on shot %d (state %d)" % (rep + 1, sts.value))
            time.sleep(0.002)
        dwf.FDwfDigitalInStatusData(hdwf, buf, ctypes.c_int(2 * nsamp))
        yield rate, ctypes.string_at(buf, 2 * nsamp)


def analog_shots(dwf, hdwf, rate_req, shots):
    bmin, bmax = ctypes.c_int(), ctypes.c_int()
    dwf.FDwfAnalogInBufferSizeInfo(hdwf, ctypes.byref(bmin), ctypes.byref(bmax))
    nsamp = bmax.value
    for ch in (0, 1):
        dwf.FDwfAnalogInChannelEnableSet(hdwf, ctypes.c_int(ch), ctypes.c_int(1))
        # 10 V range, no offset: 0-5 V logic fits; setting an offset made the
        # acquisition never complete on the AD3.
        dwf.FDwfAnalogInChannelRangeSet(hdwf, ctypes.c_int(ch), ctypes.c_double(10.0))
    dwf.FDwfAnalogInFrequencySet(hdwf, ctypes.c_double(rate_req))
    dwf.FDwfAnalogInBufferSizeSet(hdwf, ctypes.c_int(nsamp))
    rate = ctypes.c_double()
    dwf.FDwfAnalogInFrequencyGet(hdwf, ctypes.byref(rate))
    print("analog in: %.1f MS/s, %d samples per shot (%.0f us), %d shots" % (
        rate.value / 1e6, nsamp, nsamp / rate.value * 1e6, shots))
    time.sleep(0.5)
    b0 = (ctypes.c_double * nsamp)()
    b1 = (ctypes.c_double * nsamp)()
    for rep in range(shots):
        dwf.FDwfAnalogInConfigure(hdwf, ctypes.c_int(0), ctypes.c_int(1))
        sts = ctypes.c_ubyte()
        t0 = time.time()
        while True:
            dwf.FDwfAnalogInStatus(hdwf, ctypes.c_int(1), ctypes.byref(sts))
            if sts.value == STS_DONE:
                break
            if time.time() - t0 > 5:
                raise RuntimeError("capture timeout on shot %d (state %d)" % (rep + 1, sts.value))
            time.sleep(0.002)
        dwf.FDwfAnalogInStatusData(hdwf, ctypes.c_int(0), b0, ctypes.c_int(nsamp))
        dwf.FDwfAnalogInStatusData(hdwf, ctypes.c_int(1), b1, ctypes.c_int(nsamp))
        yield rate.value, list(b0), list(b1)


def parse_map(text, defaults):
    m = dict(defaults)
    if text:
        for item in text.split(","):
            k, v = item.split("=")
            m[k.strip().upper()] = int(v)
    return m


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("mode", nargs="?", choices=["clocks-digital", "clocks-analog", "lcread"])
    ap.add_argument("--shots", type=int, default=100)
    ap.add_argument("--rate", type=float, default=100e6)
    ap.add_argument("--map", default="", help="DIO assignment, NAME=n,... (NAME=-1 leaves a line out)")
    ap.add_argument("--names", default="PHI1,7M", help="clocks-analog: what CH1,CH2 are on")
    ap.add_argument("--out", default="slotcap")
    ap.add_argument("--note", default="", help="configuration of the machine, kept in the output")
    ap.add_argument("--selftest", action="store_true")
    a = ap.parse_args()
    if a.selftest:
        sys.exit(selftest())
    if not a.mode:
        ap.error("give a mode, or --selftest")

    dwf = load_dwf()
    lines = []

    def log(s=""):
        print(s, flush=True)
        lines.append(s)

    log("# ad3_slot_capture %s  %s" % (a.mode, time.strftime("%Y-%m-%d %H:%M:%S")))
    log("# note: %s" % (a.note or "(none given: say what is in the machine)"))
    hdr = {"mode": a.mode, "note": a.note, "time": time.time(), "shots": 0}
    raw = open(a.out + ".raw", "wb")
    raw.write(b" " * 1023 + b"\n")                       # room for the header, written at the end
    hdwf = open_device(dwf, DECI_ANALOG_IN_BUF if a.mode == "clocks-analog" else DECI_DIGITAL_IN_BUF)
    try:
        if a.mode == "clocks-analog":
            names = (a.names.split(",") + ["CH1", "CH2"])[:2]
            st = None
            for rate, v0, v1 in analog_shots(dwf, hdwf, a.rate, a.shots):
                if st is None:
                    st = [AnalogStats(names[0], 1e9 / rate), AnalogStats(names[1], 1e9 / rate)]
                    hdr.update(rate=rate, nsamp=len(v0), names=names, format="int16 mV, CH1 then CH2 per shot")
                st[0].add_shot(v0); st[1].add_shot(v1)
                for v in (v0, v1):
                    raw.write(array.array("h", [max(-32768, min(32767, int(round(x * 1000)))) for x in v]).tobytes())
                hdr["shots"] += 1
            log("# thresholds: low %.1f V, middle %.1f V, high %.1f V; %.0f ns per sample" % (V_LO, V_MID, V_HI, st[0].dt))
            for s in st:
                for l in s.report():
                    log(l)
        else:
            if a.mode == "clocks-digital":
                bm = parse_map(a.map, {"7M": 0, "PHI0": 1, "PHI1": 2, "Q3": 3})
                names = [n for n in ("7M", "PHI0", "PHI1", "Q3") if bm.get(n, -1) >= 0]
                st = None
            else:
                bm = parse_map(a.map, {n: i for i, n in enumerate(LC_NAMES)})
                if bm.get("PHI0", -1) < 0:
                    sys.exit("lcread needs PHI0")
                st = None
            log("# lines: " + " ".join("%s=DIO%d" % (k, v) for k, v in sorted(bm.items(), key=lambda x: x[1]) if v >= 0))
            first = None
            for rate, blob in digital_shots(dwf, hdwf, a.rate, a.shots):
                samples = array.array("H"); samples.frombytes(blob)
                if sys.byteorder != "little":
                    samples.byteswap()
                s = samples.tolist()
                if st is None:
                    dt = 1e9 / rate
                    st = ClockStats(names, dt) if a.mode == "clocks-digital" else BusStats(bm, dt)
                    hdr.update(rate=rate, nsamp=len(s), map=bm, format="uint16 little-endian per sample, bit n = DIOn")
                    first = s[0]
                if a.mode == "clocks-digital":
                    st.add_shot(s, bm)
                else:
                    st.add_shot(s)
                raw.write(blob)
                hdr["shots"] += 1
            log("# first sample of the first shot: 0x%04X; %.0f ns per sample" % (first, st.dt))
            for l in st.report():
                log(l)
        log("# %d shots saved in %s.raw" % (hdr["shots"], a.out))
    except RuntimeError as e:
        log("# FAILED: %s" % e)
    finally:
        close_device(dwf, hdwf)
        h = json.dumps(hdr).encode()
        raw.seek(0); raw.write(h[:1023].ljust(1023)); raw.close()
        open(a.out + ".txt", "w").write("\n".join(lines) + "\n")


if __name__ == "__main__":
    main()
