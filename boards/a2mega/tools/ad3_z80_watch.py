#!/usr/bin/env python3
"""Long untriggered watch of slow control lines with an Analog Discovery 2/3.

Written for the Z80-card question (does anything hit the Z80's /RESET, /INT or
/NMI while CP/M idles?), but it watches any lines that should sit HIGH.

No hardware trigger is used. The digital inputs run in streaming record mode,
every sample is pulled to the host, and the events are found in software. So
there is no trigger to arm or to fail silently, and "nothing happened" is a
statement about every sample that was taken (lost samples are counted and
reported; a run with lost samples is not a clean negative).

Wiring (defaults, change with --names): clip onto the Z80, machine OFF
    DIO0 = /RESET (pin 26)   DIO1 = /INT (pin 16)   DIO2 = /NMI (pin 17)
    DIO3 = /BUSRQ (pin 25)   DIO4 = /WAIT (pin 24)  GND = pin 29
--watch says which of them must stay high (default the first three); the
others are recorded and summarised only (edge counts), since /WAIT moves all
the time on a card that stretches cycles.

    ad3_z80_watch.py --minutes 20 --out z80watch
    ad3_z80_watch.py --selftest          # checks the analysis without a device

Output: one line per event as it happens (wall clock, seconds into the run,
which watched lines were low, how long), a summary at the end, and
<out>.events.txt plus <out>.ctx.bin (the raw samples around each event:
--ctx samples before and after, one byte per sample, bit n = DIOn).

Limits: a pulse shorter than one sample period can be missed. At the default
2 MS/s that is 500 ns. A Z80 at about 2 MHz needs /RESET low for at least
three clock periods (about 1.5 us) and samples /INT at the end of an
instruction, so those are covered; /NMI is edge triggered with an 80 ns
minimum, so a short /NMI pulse can fall between samples. A higher --rate
narrows that, but only counts if the run ends with 0 lost and 0 corrupt
samples: on the bench host 2 MS/s was clean and 5 MS/s and up were not.

The record length the instrument accepts is 32 bits, so the run is taken as
back-to-back segments (--segment seconds each). There is a gap of a few tens
of milliseconds between segments; the gap total is reported.
"""
import sys, argparse, ctypes, time, re

ACQMODE_RECORD = 3
STS_READY, STS_ARMED, STS_DONE, STS_RUNNING, STS_CONFIG, STS_PREFILL = 0, 1, 2, 3, 4, 5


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


class Watcher:
    """Finds every run of samples in which a watched line is low.

    feed() takes consecutive chunks (bytes, one byte per sample). Runs that
    cross a chunk boundary are joined. Context around each event is kept from
    a rolling tail of the previous data."""

    def __init__(self, watch_mask, rate, ctx, names, t_wall0, log=print, ctx_file=None):
        self.mask = watch_mask
        self.rate = rate
        self.ctx = ctx
        self.names = names
        self.t_wall0 = t_wall0
        self.log = log
        self.ctx_file = ctx_file
        self.pos = 0                    # samples consumed so far (gaps excluded)
        self.t_off = 0.0                # seconds added for inter-segment gaps
        self.tail = b""                 # last ctx samples already consumed
        self.open = None                # [start_pos, low_bits_or, pre_context]
        self.events = []                # (start_pos, nsamples, low_bits, t_seconds)
        self.pending = []               # events waiting for post-context
        self.falls = [0] * 8            # falling edges per DIO, all lines
        self.last = None
        self.quiet_re = re.compile(b"[^" + re.escape(bytes([watch_mask])) + b"]+")
        self.tbl = bytes((b & watch_mask) for b in range(256))
        # per-line falling-edge tables: map each byte to its bit n
        self.bit_tbl = [bytes(((b >> n) & 1) for b in range(256)) for n in range(8)]

    def _count_falls(self, chunk):
        seen = set(chunk)                       # one C pass: which byte values occur
        all_and = 0xFF; all_or = 0
        for v in seen:
            all_and &= v; all_or |= v
        for n in range(8):
            if not (((all_and ^ all_or) >> n) & 1):
                # line n is constant in this chunk: at most a fall at the chunk boundary
                if self.last is not None and ((self.last >> n) & 1) and not ((all_or >> n) & 1):
                    self.falls[n] += 1
                continue
            bits = chunk.translate(self.bit_tbl[n])
            c = bits.count(b"\x01\x00")
            if self.last is not None and ((self.last >> n) & 1) and bits[:1] == b"\x00":
                c += 1
            self.falls[n] += c

    def feed(self, chunk):
        if not chunk:
            return
        self._count_falls(chunk)
        masked = chunk.translate(self.tbl)
        base = self.pos
        # give earlier events their post-context
        still = []
        for ev in self.pending:
            need = self.ctx - len(ev["post"])
            ev["post"] += chunk[:need]
            if len(ev["post"]) >= self.ctx:
                self._emit_ctx(ev)
            else:
                still.append(ev)
        self.pending = still
        hay = self.tail + chunk         # for pre-context lookups
        off = len(self.tail)
        i = 0
        n = len(masked)
        if self.open is not None:
            # a run was open at the end of the last chunk: find where it ends
            m = self.quiet_re.match(masked, 0)
            end = m.end() if m else 0
            for b in set(masked[:end]):
                self.open[1] |= (~b) & self.mask
            if len(self.open[3]) < 4 * self.ctx:
                self.open[3] += chunk[: min(end, 4 * self.ctx - len(self.open[3]))]
            if end < n:
                self._close(self.open[0], base + end, self.open[1], self.open[2], self.open[3], chunk[end:end + self.ctx])
                self.open = None
            i = end
        for m in self.quiet_re.finditer(masked, i):
            s, e = m.start(), m.end()
            low = 0
            for b in set(masked[s:e]):
                low |= (~b) & self.mask
            pre = hay[max(0, off + s - self.ctx): off + s]
            if e >= n:                  # still low at the end of the chunk
                self.open = [base + s, low, pre, chunk[s:min(e, s + 4 * self.ctx)]]
            else:
                self._close(base + s, base + e, low, pre, chunk[s:e], chunk[e:e + self.ctx])
        self.pos += n
        self.last = chunk[-1]
        self.tail = (self.tail + chunk)[-self.ctx:]

    def _close(self, start, end, low, pre, body, post):
        t = start / self.rate + self.t_off
        nsamp = end - start
        who = ",".join(self.names[b] for b in range(8) if (low >> b) & 1)
        wall = time.strftime("%H:%M:%S", time.localtime(self.t_wall0 + t))
        self.log("EVENT %s  t=%10.6f s  %-18s low for %d samples = %.3f us" % (
            wall, t, who, nsamp, nsamp / self.rate * 1e6))
        ev = {"start": start, "n": nsamp, "low": low, "t": t, "pre": pre,
              "body": body[: 4 * self.ctx], "post": post}
        self.events.append((start, nsamp, low, t))
        if len(post) >= self.ctx:
            self._emit_ctx(ev)
        else:
            self.pending.append(ev)

    def _emit_ctx(self, ev):
        if self.ctx_file is None:
            return
        blob = ev["pre"] + ev["body"] + ev["post"][: self.ctx]
        hdr = b"EVT1" + ev["start"].to_bytes(8, "little") + ev["n"].to_bytes(8, "little") + \
            len(ev["pre"]).to_bytes(4, "little") + len(blob).to_bytes(4, "little")
        self.ctx_file.write(hdr + blob)

    def gap(self, seconds):
        """A known gap in the record (between segments): time moves, samples do not."""
        self.t_off += seconds
        if self.open is not None:       # do not join a run across a gap
            self._close(self.open[0], self.pos, self.open[1], self.open[2], self.open[3], b"")
            self.open = None
        self.last = None
        self.tail = b""

    def finish(self):
        if self.open is not None:
            self._close(self.open[0], self.pos, self.open[1], self.open[2], self.open[3], b"")
            self.open = None
        for ev in self.pending:
            self._emit_ctx(ev)
        self.pending = []


def selftest():
    names = ["RESET", "INT", "NMI", "BUSRQ", "WAIT", "DIO5", "DIO6", "DIO7"]
    out = []
    w = Watcher(0x07, 1e6, 16, names, time.time(), log=out.append)
    quiet = 0x1F
    data = bytearray([quiet]) * 10000
    data[1000:1003] = bytes([quiet & ~0x01]) * 3          # RESET low 3 samples
    data[4095:4100] = bytes([quiet & ~0x04]) * 5          # NMI low across a chunk edge (chunks of 4096)
    data[7000] = quiet & ~0x02                            # INT low 1 sample
    for k in range(2000, 2100, 2):                        # WAIT toggling: recorded, not an event
        data[k] = quiet & ~0x10
    data[9998:10000] = bytes([quiet & ~0x01]) * 2         # RESET low at the very end
    for k in range(0, len(data), 4096):
        w.feed(bytes(data[k:k + 4096]))
    w.finish()
    got = [(s, n, low) for (s, n, low, t) in w.events]
    want = [(1000, 3, 1), (4095, 5, 4), (7000, 1, 2), (9998, 2, 1)]
    ok = got == want and w.falls[4] == 50 and w.falls[0] == 2 and w.falls[2] == 1 and w.falls[1] == 1
    for line in out:
        print(line)
    print("falls per line:", dict(zip(names, w.falls)))
    print("selftest", "PASS" if ok else "FAIL: got %r" % (got,))
    return 0 if ok else 1


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--minutes", type=float, default=20.0)
    ap.add_argument("--rate", type=float, default=2e6, help="samples per second (default 2e6: the rate that streamed with 0 lost and 0 corrupt samples on the bench host; 4e6 and up showed corrupt samples)")
    ap.add_argument("--names", default="RESET,INT,NMI,BUSRQ,WAIT,DIO5,DIO6,DIO7")
    ap.add_argument("--watch", default="RESET,INT,NMI", help="lines that must stay high")
    ap.add_argument("--segment", type=float, default=120.0, help="seconds per record segment")
    ap.add_argument("--ctx", type=int, default=2000, help="samples of context kept around an event")
    ap.add_argument("--out", default="z80watch")
    ap.add_argument("--selftest", action="store_true")
    ap.add_argument("--check-outputs", action="store_true",
                    help="open the instrument, report whether any DIO pin is being driven, switch them off, exit")
    ap.add_argument("--loopback-test", action="store_true",
                    help="NOTHING CONNECTED: the AD drives DIO0-7 high itself and pulses DIO0, DIO1 and "
                         "DIO2 low at 5 s, 10 s and 15 s; checks the whole device path end to end")
    a = ap.parse_args()
    if a.selftest:
        sys.exit(selftest())

    names = (a.names.split(",") + ["DIO%d" % i for i in range(8)])[:8]
    watch = a.watch.split(",")
    mask = 0
    for wname in watch:
        if wname not in names:
            sys.exit("--watch %s is not in --names" % wname)
        mask |= 1 << names.index(wname)

    dwf = load_dwf()
    hdwf = ctypes.c_int()
    ndev = ctypes.c_int()
    dwf.FDwfEnum(ctypes.c_int(0), ctypes.byref(ndev))
    if ndev.value == 0:
        sys.exit("no Digilent device found")
    # Open the device configuration with the deepest digital-in buffer: in record
    # mode that buffer is what absorbs the host's polling latency, and the default
    # configuration's 16 k samples overflow at a few MS/s.
    # On close, shut the instrument down (DwfParamOnClose = 4, value 2). The
    # library default leaves it running, so outputs enabled by one run kept
    # driving after the script had exited (josh's bench, 12-30: the loopback
    # test's DIO drive stayed on and held a Z80's control lines).
    dwf.FDwfParamSet(ctypes.c_int(4), ctypes.c_int(2))
    ncfg = ctypes.c_int()
    dwf.FDwfEnumConfig(ctypes.c_int(0), ctypes.byref(ncfg))
    best, best_n = 0, -1
    for i in range(ncfg.value):
        v = ctypes.c_int()
        dwf.FDwfEnumConfigInfo(ctypes.c_int(i), ctypes.c_int(9), ctypes.byref(v))   # DECIDigitalInBufferSize
        if v.value > best_n:
            best, best_n = i, v.value
    dwf.FDwfDeviceConfigOpen(ctypes.c_int(0), ctypes.c_int(best), ctypes.byref(hdwf))
    print("device configuration %d of %d: digital-in buffer %d samples" % (best, ncfg.value, best_n))
    err = ctypes.create_string_buffer(512)
    dwf.FDwfGetLastErrorMsg(err)
    msg = err.value.decode(errors="replace").strip()
    if hdwf.value == 0:
        sys.exit("open failed: %s" % msg)
    if msg:
        print("device warning:", msg.splitlines()[0])

    if a.check_outputs:
        en = ctypes.c_uint(0xFFFF)
        dwf.FDwfDigitalIOStatus(hdwf)
        dwf.FDwfDigitalIOOutputEnableGet(hdwf, ctypes.byref(en))
        print("DIO output enable on open: 0x%04X" % en.value)
        dwf.FDwfDigitalIOOutputEnableSet(hdwf, ctypes.c_uint(0)); dwf.FDwfDigitalIOConfigure(hdwf)
        dwf.FDwfDigitalIOOutputEnableGet(hdwf, ctypes.byref(en))
        print("DIO output enable now:     0x%04X" % en.value)
        dwf.FDwfDeviceCloseAll()
        return

    events_path = a.out + ".events.txt"
    ctx_path = a.out + ".ctx.bin"
    ef = open(events_path, "w")
    cf = open(ctx_path, "wb")

    def log(line):
        print(line, flush=True)
        ef.write(line + "\n"); ef.flush()

    try:
        base = ctypes.c_double()
        dwf.FDwfDigitalInInternalClockInfo(hdwf, ctypes.byref(base))
        div = max(1, int(round(base.value / a.rate)))
        rate = base.value / div
        seg_samples = min(int(a.segment * rate), 0x7FFFFFF0)
        total_s = a.minutes * 60.0
        t_wall0 = time.time()
        w = Watcher(mask, rate, a.ctx, names, t_wall0, log=log, ctx_file=cf)
        log("# ad3_z80_watch %s" % time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(t_wall0)))
        log("# %.3f MS/s (%.0f ns/sample), %.1f min in %.0f s segments, watching %s (mask 0x%02X)" % (
            rate / 1e6, 1e9 / rate, a.minutes, seg_samples / rate, ",".join(watch), mask))
        log("# lines: " + " ".join("DIO%d=%s" % (i, n) for i, n in enumerate(names)))

        dwf.FDwfDigitalInAcquisitionModeSet(hdwf, ctypes.c_int(ACQMODE_RECORD))
        dwf.FDwfDigitalInDividerSet(hdwf, ctypes.c_int(div))
        dwf.FDwfDigitalInSampleFormatSet(hdwf, ctypes.c_int(8))
        dwf.FDwfDigitalInTriggerSourceSet(hdwf, ctypes.c_ubyte(0))   # trigsrcNone: start at once

        # This tool is a listener: make sure no DIO pin is driven, whatever an
        # earlier program left behind.
        dwf.FDwfDigitalIOReset(hdwf)
        dwf.FDwfDigitalIOOutputEnableSet(hdwf, ctypes.c_uint(0))
        dwf.FDwfDigitalIOConfigure(hdwf)
        loop_due = []
        if a.loopback_test:
            log("# LOOPBACK TEST: the instrument is DRIVING DIO0-7. Nothing may be connected to them.")
            dwf.FDwfDigitalIOOutputEnableSet(hdwf, ctypes.c_uint(0xFF))
            dwf.FDwfDigitalIOOutputSet(hdwf, ctypes.c_uint(0xFF))
            dwf.FDwfDigitalIOConfigure(hdwf)
            loop_due = [(5.0, 0x01), (10.0, 0x02), (15.0, 0x04)]

        lost_total = corrupt_total = 0
        gap_total = 0.0
        seg = 0
        buf_n = 1 << 20
        buf = (ctypes.c_ubyte * buf_n)()
        first_level_reported = False
        while time.time() - t_wall0 < total_s:
            seg += 1
            t_seg_req = time.time()
            dwf.FDwfDigitalInTriggerPositionSet(hdwf, ctypes.c_uint(seg_samples))
            dwf.FDwfDigitalInConfigure(hdwf, ctypes.c_int(0), ctypes.c_int(1))
            got = 0
            started = False
            sts = ctypes.c_ubyte()
            avail = ctypes.c_int(); lost = ctypes.c_int(); corrupt = ctypes.c_int()
            t_start = None
            while got < seg_samples:
                if not dwf.FDwfDigitalInStatus(hdwf, ctypes.c_int(1), ctypes.byref(sts)):
                    dwf.FDwfGetLastErrorMsg(err)
                    sys.exit("status failed: %s" % err.value.decode(errors="replace"))
                if not started and sts.value in (STS_CONFIG, STS_PREFILL, STS_ARMED):
                    continue
                if not started:
                    started = True
                    t_start = time.time()
                    if seg > 1:
                        g = t_start - t_seg_req
                        gap_total += g
                        w.gap(g)
                if loop_due and time.time() - t_wall0 >= loop_due[0][0]:
                    bit = loop_due.pop(0)[1]
                    dwf.FDwfDigitalIOOutputSet(hdwf, ctypes.c_uint(0xFF & ~bit)); dwf.FDwfDigitalIOConfigure(hdwf)
                    dwf.FDwfDigitalIOOutputSet(hdwf, ctypes.c_uint(0xFF)); dwf.FDwfDigitalIOConfigure(hdwf)
                dwf.FDwfDigitalInStatusRecord(hdwf, ctypes.byref(avail), ctypes.byref(lost), ctypes.byref(corrupt))
                if lost.value:
                    lost_total += lost.value
                    got += lost.value
                    log("LOST  %d samples in segment %d (host too slow: lower --rate)" % (lost.value, seg))
                    w.gap(lost.value / rate)
                if corrupt.value:
                    corrupt_total += corrupt.value
                n = min(avail.value, seg_samples - got, buf_n)
                if n <= 0:
                    if sts.value == STS_DONE:
                        break
                    time.sleep(0.001)
                    continue
                dwf.FDwfDigitalInStatusData(hdwf, buf, ctypes.c_int(n))
                chunk = ctypes.string_at(buf, n)
                if not first_level_reported:
                    first_level_reported = True
                    b0 = chunk[0]
                    log("# first sample: " + " ".join("%s=%d" % (names[i], (b0 >> i) & 1) for i in range(8)))
                w.feed(chunk)
                got += n
                if time.time() - t_wall0 >= total_s:
                    break
        w.finish()
        dur = w.pos / rate
        log("# done: %.1f s of samples (%d), %d segments, gaps %.3f s, lost %d, corrupt %d" % (
            dur, w.pos, seg, gap_total, lost_total, corrupt_total))
        log("# falling edges per line: " + " ".join("%s=%d" % (names[i], w.falls[i]) for i in range(8)))
        nev = len(w.events)
        log("# events on watched lines: %d" % nev)
        if nev == 0 and lost_total == 0 and corrupt_total == 0:
            log("# RESULT: no watched line went low in any sample taken")
        elif nev == 0:
            log("# RESULT: no event seen, but %d samples were lost and %d flagged corrupt: "
                "not a clean negative, lower --rate" % (lost_total, corrupt_total))
        else:
            log("# RESULT: %d event(s); see %s and %s" % (nev, events_path, ctx_path))
    finally:
        # never leave a pin driven: outputs off, then close
        dwf.FDwfDigitalIOOutputEnableSet(hdwf, ctypes.c_uint(0))
        dwf.FDwfDigitalIOConfigure(hdwf)
        en = ctypes.c_uint(0xFFFF)
        dwf.FDwfDigitalIOOutputEnableGet(hdwf, ctypes.byref(en))
        print("DIO output enable at exit: 0x%04X%s" % (en.value, "" if en.value == 0 else "  <-- STILL DRIVING, unplug the instrument"))
        dwf.FDwfDeviceCloseAll()
        ef.close(); cf.close()


if __name__ == "__main__":
    main()
