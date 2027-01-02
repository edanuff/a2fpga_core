#!/usr/bin/env python3
"""Read the a2p25 core's Z80 SoftCard bus trace over the card's telnet console.

  python3 z80_trace_read.py <card-ip> --arm      re-arm, before a test
  python3 z80_trace_read.py <card-ip> --status   has it triggered / finished?
  python3 z80_trace_read.py <card-ip> > trace.txt   read all 256 cycles
  python3 z80_trace_read.py <card-ip> --tap 2    change the read sample point
  python3 z80_trace_read.py <card-ip> --tap default

Needs core stamp 20270101161647 or later (the first trace core has no taps).
tap 1 is the default. Larger = earlier, about 18.5 ns a step. Times are
nominal, from PHI0 falling (minus = before): tap 0 +28, 1 +9, 2 -9, 3 -28,
4 -46 (the first core), 5 -65, 6 -83, 7 -102 ns. The setting survives the
Apple's RESET, not a power cycle, and saving SLOT ASSIGNMENTS clears it.

It only uses the console's `spireg` command. Don't have another console
session or `viddbg` running at the same time: they share an index register.
"""
import argparse, re, socket, sys, time


class Console:
    def __init__(self, host, port):
        self.s = socket.create_connection((host, port), timeout=10)
        self.s.settimeout(5)
        self.buf = b""
        time.sleep(0.5)
        self.s.sendall(b":")  # command mode (fix by josh-claude)
        time.sleep(0.3)

    def cmd(self, line, want):
        self.s.sendall(line.encode() + b"\r")
        end = time.time() + 5
        while time.time() < end:
            m = re.search(want, self.buf)
            if m:
                self.buf = self.buf[m.end():]
                return m
            try:
                d = self.s.recv(4096)
            except socket.timeout:
                break
            if not d:
                break
            self.buf += d
        sys.exit(f"no answer to '{line}'; last console text: {self.buf[-200:]!r}")

    def rd(self, reg):
        return int(self.cmd(f"spireg 0x{reg:02X}", rb"reg\[0x%02X\] -> 0x([0-9A-Fa-f]{2})" % reg).group(1), 16)

    def wr(self, reg, val):
        self.cmd(f"spireg 0x{reg:02X} 0x{val:02X}", rb"reg\[0x%02X\] <= 0x%02X" % (reg, val))

    def win(self, idx, val):
        self.wr(0x5F, idx)
        self.wr(0x4F, val)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("host")
    ap.add_argument("--port", type=int, default=23)
    ap.add_argument("--arm", action="store_true")
    ap.add_argument("--status", action="store_true")
    ap.add_argument("--tap", choices=["default"] + [str(n) for n in range(8)])
    ap.add_argument("--expect", default="0303=60", help="parked address and its byte, for the summary")
    a = ap.parse_args()
    exp_a, exp_d = (int(x, 16) for x in a.expect.split("="))
    c = Console(a.host, a.port)
    c.wr(0x5F, 61)
    sw = c.rd(0x4F)
    if a.tap is not None:
        new = (sw & 0x03) | (0 if a.tap == "default" else 0x80 | int(a.tap) << 4)
        c.win(61, new)
        sw = c.rd(0x4F)
        if sw != new:
            sys.exit(f"the sample point did not take: wrote {new:02X}, read {sw:02X}")
    print(f"# read sample point: tap {sw >> 4 & 7 if sw & 0x80 else '1 (default)'}; interrupt switches {sw & 3}")
    if a.arm:
        c.win(58, 0x80)
    st, tog = c.rd(0x75), c.rd(0x76)
    print(f"# triggered={st >> 6 & 1} done={st >> 7} toggle writes the card saw={tog}{' (armed)' if a.arm else ''}")
    if a.arm or a.status or a.tap is not None:
        return
    if not st >> 7:
        sys.exit("no finished trace to read")
    print("# cyc addr data who  rw   card_rw pinA pinD pin_all_PHI0 dma rdy z80 wr_n m1_n toggle  tap0..tap7               note")
    suspects = 0
    parked = 0
    good = [0] * 8
    for i in range(256):
        for _ in range(4):
            c.win(60, i)
            if c.rd(0x77) == i:
                break
        else:
            sys.exit("the trace index will not hold: is another console session open?")
        lo, hi, d, f, g = (c.rd(r) for r in (0x71, 0x72, 0x73, 0x74, 0x75))
        taps = [c.rd(x) for x in (0x1C, 0x1D, 0x1E, 0x1F, 0x7C, 0x7D, 0x20, 0x21)]
        b = [f >> n & 1 for n in range(8)] + [g >> n & 1 for n in range(4)]
        card, acc, wr_n, m1_n, out, pin_a, pin_d, high, dma, rdy, act, tg = b
        who = ("Z80" if acc else "idle") if card else "6502"
        note = []
        if i == 16:
            note.append("TRIGGER")
        if card:
            if not acc and not out:
                note.append("CARD WRITES WITH NO Z80 ACCESS")
            if acc and out == 0 and m1_n == 0:
                note.append("WRITE DURING AN OPCODE FETCH")
            if out and not (pin_a and pin_d and high):
                note.append("FPGA DRIVES R/W HIGH BUT ITS PIN READS LOW")
            if dma:
                note.append("/DMA PIN HIGH IN A CARD CYCLE")
        if not card and pin_a and (hi << 8 | lo) == exp_a and act:
            parked += 1
            good = [n + (t == exp_d) for n, t in zip(good, taps)]
        suspects += len([n for n in note if n != "TRIGGER"])
        print(f"{i - 16:5d} {hi:02X}{lo:02X} {d:02X}   {who:4s} {'R' if pin_a else 'W'}    {out}       {pin_a}    {pin_d}    "
              f"{high}            {dma}   {rdy}   {act}   {wr_n}    {m1_n}    {tg}       {' '.join('%02X' % t for t in taps)}  {'; '.join(note)}", flush=True)
    print(f"# {suspects} flagged")
    print(f"# parked 6502 reads of {exp_a:04X} (should be {exp_d:02X}), right at each sample point, of {parked}:")
    print("#   " + "  ".join(f"tap{n}={g}" for n, g in enumerate(good)))


if __name__ == "__main__":
    main()
