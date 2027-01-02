#!/usr/bin/env python3
"""Bench for apple2/u2test: the real U2TEST.SYSTEM binary on an emulated 6502
(py65) against a model of the Uthernet II card, with tools/u2test_server.py
as the peer.

What is modelled
  - the card's four-register indirect interface with auto-increment and the
    8 KB ring wrap (hdl/uthernet2/uthernet2.sv), mirrored over $C0n0-$C0nF;
  - the coprocessor's MACRAW engine (boards/a2mega/src/a2fpga_esp32/w5100.c):
    commands taken from the doorbell about a millisecond late, Sn_CR cleared
    afterwards, the receive ring filled with length-prefixed records, frames
    dropped when it is full, RSR written a byte at a time;
  - a LAN: a DHCP server/router, ARP, and a host that runs the real Server
    class from tools/u2test_server.py on virtual time, so the KB/s printed
    are those of a 1.02 MHz 6502 with this latency model, not of the bench.
The monitor ROM and ProDOS are not: COUT, GETLN1 and friends are trapped.

py65 runs instructions, not bus cycles, so it cannot show the dummy read of
an indexed store. The program avoids those by construction (absolute
addressing patched per slot); that part is checked by reading the listing.
"""
import os
import random
import socket
import struct
import sys

from py65.devices.mpu6502 import MPU
from py65.memory import ObservableMemory

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..", "..")
sys.path.insert(0, os.path.join(ROOT, "tools"))
import u2test_server  # noqa: E402

BIN = os.path.join(ROOT, "apple2", "u2test", "build", "U2TEST.SYSTEM")
CPU_HZ = 1020484

COUT, CROUT, PRBYTE, HOME, GETLN1 = 0xFDED, 0xFD8E, 0xFDDA, 0xFC58, 0xFD6F
SETKBD, SETVID, TEXTINIT, MLI = 0xFE89, 0xFE93, 0xFB2F, 0xBF00

MAC_ROUTER = bytes.fromhex("020000000001")
MAC_HOST = bytes.fromhex("020000000010")
MAC_UPLINK = bytes.fromhex("f44dad07360a")      # what the card preloads in SHAR
IP_ROUTER = bytes([192, 168, 50, 1])
IP_LEASE = bytes([192, 168, 50, 77])
BCAST = b"\xff" * 6


def ipsum(hdr):
    s = sum(struct.unpack("!%dH" % (len(hdr) // 2), hdr))
    while s >> 16:
        s = (s & 0xFFFF) + (s >> 16)
    return s


class Card:
    """Indirect interface plus the coprocessor's MACRAW engine."""

    def __init__(self, bench, latency=1000):
        self.b = bench
        self.mem = bytearray(0x8000)
        self.mode = 0
        self.ptr = 0
        self.latency = latency
        self.pending = None              # cycle at which the doorbell is served
        self.active = False
        self.rx_wr = 0
        self.rx_size = self.tx_size = 2048
        self.mac = bytes(6)
        self.drop_full = 0
        self.rsr_lo = None               # (cycle, value): low byte lands late
        self.stats = {"tx": 0, "rx": 0, "cmds": 0}
        # reset defaults seeded by the firmware, uplink MAC preloaded in SHAR
        self.mem[0x17:0x19] = b"\x07\xd0"
        self.mem[0x19] = 8
        self.mem[0x1A] = self.mem[0x1B] = 0x55
        self.mem[0x09:0x0F] = MAC_UPLINK
        self.corrupt_rx = None           # (frame number, byte index in frame)
        self.corrupt_len = None          # frame number whose length header breaks
        self.corrupt_tx = None           # (frame number, byte index in frame)
        # The firmware up to 2026-12-31 zeroed Sn_CR and only then cleared the
        # doorbell, three SPI transactions later: a command written in that
        # gap had its doorbell bit cleared and was never served. race_window
        # is that gap in CPU cycles (0 = the corrected order, clear first).
        # The gap is normally shorter than the program's quickest turn-round
        # (about 1200 cycles from one command to the next), so it only bites
        # when the firmware task is held up: race_prob is the share of
        # commands served with the wide gap.
        self.race_window = 0
        self.race_prob = 1.0
        self.race_rng = random.Random(11)
        self.clr_at = None               # cycle at which the late clear lands
        self.raced = False               # a command was written inside the gap
        self.lost_cmds = []              # commands lost that way

    # ---- Apple II side
    def _step(self):
        if self.mode & 0x02:
            p = self.ptr + 1
            if p == 0x6000:
                p = 0x4000
            elif p == 0x8000:
                p = 0x6000
            self.ptr = p & 0xFFFF

    def read(self, addr):
        self.service()
        sub = addr & 3
        if sub == 0:
            return self.mode
        if sub == 1:
            return self.ptr >> 8
        if sub == 2:
            return self.ptr & 0xFF
        v = self.mem[self.ptr] if self.ptr < 0x8000 else 0
        self._step()
        return v

    def write(self, addr, value):
        self.service()
        sub = addr & 3
        if sub == 0:
            if value & 0x80:
                self.mode, self.ptr = 0, 0
            else:
                self.mode = value
        elif sub == 1:
            self.ptr = (self.ptr & 0x00FF) | (value << 8)
        elif sub == 2:
            self.ptr = (self.ptr & 0xFF00) | value
        else:
            if self.ptr < 0x8000:
                self.mem[self.ptr] = value
                if self.ptr == 0x0401:
                    if self.clr_at is not None:
                        self.raced = True        # its doorbell is about to be wiped
                    elif self.pending is None:
                        self.pending = self.b.cycles() + self.latency
            self._step()

    # ---- coprocessor side
    def rd16(self, a):
        return (self.mem[a] << 8) | self.mem[a + 1]

    def wr16(self, a, v):
        self.mem[a] = (v >> 8) & 0xFF
        self.mem[a + 1] = v & 0xFF

    def set_rsr(self, v):
        # high byte now, low byte a little later: a torn value in between
        self.mem[0x0426] = (v >> 8) & 0xFF
        self.rsr_lo = (self.b.cycles() + 40, v & 0xFF)

    def service(self):
        now = self.b.cycles()
        if self.rsr_lo is not None and now >= self.rsr_lo[0]:
            self.mem[0x0427] = self.rsr_lo[1]
            self.rsr_lo = None
        if self.clr_at is not None and now >= self.clr_at:
            self.clr_at = None
            if self.raced:
                self.raced = False
                self.lost_cmds.append(self.mem[0x0401])
        if self.pending is None or now < self.pending:
            return
        self.pending = None
        if self.race_window and self.race_rng.random() < self.race_prob:
            self.clr_at = now + self.race_window
        cmd = self.mem[0x0401]
        self.stats["cmds"] += 1
        if cmd == 0x01:
            if self.mem[0x0400] & 0x0F == 0x04:
                self.rx_size = 1024 << (self.mem[0x1A] & 3)
                self.tx_size = 1024 << (self.mem[0x1B] & 3)
                self.rx_wr = 0
                for a in (0x0422, 0x0424, 0x0428):
                    self.wr16(a, 0)
                self.wr16(0x0426, 0)
                self.rsr_lo = None
                self.wr16(0x0420, self.tx_size)
                self.mem[0x0403] = 0x42
                self.mac = bytes(self.mem[0x09:0x0F])
                self.mf = bool(self.mem[0x0400] & 0x40)
                self.active = True
            else:
                self.mem[0x0403] = 0x00
        elif cmd == 0x20 and self.active:
            rd, wr = self.rd16(0x0422), self.rd16(0x0424)
            n = (wr - rd) & 0xFFFF
            if 0 < n <= 1514:
                frame = bytes(self.mem[0x4000 + ((rd + i) & (self.tx_size - 1))] for i in range(n))
                self.stats["tx"] += 1
                if self.corrupt_tx and self.corrupt_tx[0] == self.stats["tx"]:
                    f = bytearray(frame)
                    f[self.corrupt_tx[1]] ^= 0x10
                    frame = bytes(f)
                self.b.lan.from_apple(frame)
            elif n:
                self.b.problems.append("SEND with %d bytes queued" % n)
            self.wr16(0x0422, wr)
            self.wr16(0x0420, self.tx_size)
        elif cmd == 0x40 and self.active:
            self.set_rsr((self.rx_wr - self.rd16(0x0428)) & 0xFFFF)
        elif cmd in (0x10, 0x08):
            self.mem[0x0403] = 0x00
            self.active = False
        self.mem[0x0401] = 0

    def macraw_rx(self, frame):
        if not self.active or not 14 <= len(frame) <= 1514:
            return
        if self.mf and not (frame[0] & 1) and frame[:6] != self.mac:
            return
        rec = len(frame) + 2
        used = (self.rx_wr - self.rd16(0x0428)) & 0xFFFF
        if used + rec >= self.rx_size:
            self.drop_full += 1
            return
        self.stats["rx"] += 1
        data = bytearray(struct.pack("!H", rec) + frame)
        if self.corrupt_rx and self.corrupt_rx[0] == self.stats["rx"]:
            data[2 + self.corrupt_rx[1]] ^= 0x04
        if self.corrupt_len == self.stats["rx"]:
            data[0] ^= 0x20
        for i, v in enumerate(data):
            self.mem[0x6000 + ((self.rx_wr + i) & (self.rx_size - 1))] = v
        self.rx_wr = (self.rx_wr + rec) & 0xFFFF
        self.set_rsr((self.rx_wr - self.rd16(0x0428)) & 0xFFFF)


class Lan:
    """Router/DHCP server and the test host, on the far side of the card."""

    def __init__(self, bench, host_ip, port=6502, loss=0.0, noise=False, seed=1,
                 host_up=True, server_up=True):
        self.b = bench
        self.host_ip = bytes(host_ip)
        self.port = port
        self.loss = loss
        self.rng = random.Random(seed)
        self.noise = noise
        self.next_noise = 0
        self.noise_gap = (2000, 30000)   # cycles between chatter frames
        self.dhcp_delay = 600            # cycles before the DHCP server answers
        self.host_up = host_up
        self.server_up = server_up
        self.queue = []                  # (cycle, frame) towards the card
        self.apple_mac = None
        self.apple_ip = None
        self.waiting = []                # host datagrams held for ARP
        self.arp_asked = False
        self.ipid = 0
        self.lost = 0
        self.arp_replies_from_apple = 0
        self.dhcp_seen = []
        self.args = type("A", (), {"verbose": False, "drop_every": 0, "corrupt_every": 0})()
        self.log = []
        outer = self

        class Sock:
            def sendto(self, data, addr):
                outer.host_send(data, addr)

        class Out:
            def write(self, s):
                outer.log.append(s)

            def flush(self):
                pass

        self.server = u2test_server.Server(Sock(), self.args, out=Out())
        u2test_server.time.monotonic = lambda: self.b.cycles() / CPU_HZ
        self.on_subnet = self.host_ip[:3] == IP_ROUTER[:3]

    def host_mac(self):
        return MAC_HOST if self.on_subnet else MAC_ROUTER

    def deliver(self, frame, delay=600):
        if self.loss and self.rng.random() < self.loss:
            self.lost += 1
            return
        t = max(self.b.cycles() + delay, self.queue[-1][0] + 300 if self.queue else 0)
        self.queue.append((t, frame))

    def tick(self):
        now = self.b.cycles()
        while self.queue and self.queue[0][0] <= now:
            self.b.card.macraw_rx(self.queue.pop(0)[1])
        if self.noise and now >= self.next_noise:
            self.next_noise = now + self.rng.randrange(*self.noise_gap)
            kind = self.rng.randrange(3)
            if kind == 0:                # ARP request for somebody else
                f = BCAST + MAC_ROUTER + b"\x08\x06" + bytes.fromhex("0001080006040001") + \
                    MAC_ROUTER + IP_ROUTER + bytes(6) + bytes([192, 168, 50, 200])
            elif kind == 1:              # broadcast UDP chatter
                f = self.udp_frame(BCAST, MAC_ROUTER, IP_ROUTER, b"\xff" * 4, 5353, 5353,
                                   bytes(self.rng.randrange(256) for _ in range(self.rng.randrange(20, 400))))
            else:                        # unicast for another station: filtered
                f = bytes.fromhex("0200000000ee") + MAC_ROUTER + b"\x08\x00" + bytes(60)
            self.queue.append((now, f))
            self.queue.sort(key=lambda q: q[0])

    def udp_frame(self, dmac, smac, sip, dip, sport, dport, payload):
        self.ipid = (self.ipid + 1) & 0xFFFF
        ip = struct.pack("!BBHHHBBH4s4s", 0x45, 0, 28 + len(payload), self.ipid, 0, 64, 17, 0,
                         bytes(sip), bytes(dip))
        ip = ip[:10] + struct.pack("!H", 0xFFFF - ipsum(ip)) + ip[12:]
        udp = struct.pack("!HHHH", sport, dport, 8 + len(payload), 0)
        return dmac + smac + b"\x08\x00" + ip + udp + payload

    def host_send(self, data, addr):
        addr = (socket.inet_aton(addr[0]), addr[1])
        frame_args = (addr[0], addr[1], data)
        if self.apple_mac is None:
            self.waiting.append(frame_args)
            if not self.arp_asked:       # the host has to ask the Apple II first
                self.arp_asked = True
                self.deliver(BCAST + self.host_mac() + b"\x08\x06" + bytes.fromhex("0001080006040001") +
                             self.host_mac() + (self.host_ip if self.on_subnet else IP_ROUTER) +
                             bytes(6) + bytes(addr[0]))
            return
        self.deliver(self.udp_frame(self.apple_mac, self.host_mac(), self.host_ip, addr[0],
                                    self.port, addr[1], data))

    def from_apple(self, frame):
        p = self.b.problems
        if len(frame) < 60:
            p.append("runt frame %d" % len(frame))
        if frame[6:12] != self.b.card.mac:
            p.append("source MAC is not SHAR")
        if self.loss and self.rng.random() < self.loss:
            self.lost += 1
            return
        et = frame[12:14]
        if et == b"\x08\x06":
            op = frame[21]
            sha, spa, tpa = frame[22:28], frame[28:32], frame[38:42]
            if op == 1:
                if tpa == IP_ROUTER:
                    mac = MAC_ROUTER
                elif tpa == self.host_ip and self.on_subnet and self.host_up:
                    mac = MAC_HOST
                else:
                    return
                self.deliver(sha + mac + b"\x08\x06" + bytes.fromhex("0001080006040002") +
                             mac + tpa + sha + spa)
            elif op == 2:
                self.arp_replies_from_apple += 1
                self.apple_mac = sha
                for a in self.waiting:
                    self.host_send(a[2], (socket.inet_ntoa(a[0]), a[1]))
                self.waiting = []
            return
        if et != b"\x08\x00":
            p.append("unknown ethertype")
            return
        ip = frame[14:34]
        if ip[0] != 0x45 or ipsum(ip) != 0xFFFF:
            p.append("bad IP header from the Apple II")
            return
        total = struct.unpack("!H", ip[2:4])[0]
        sport, dport, ulen = struct.unpack("!HHH", frame[34:40])
        if ulen != total - 20 or total + 14 > len(frame):
            p.append("IP/UDP length mismatch")
            return
        payload = frame[42:14 + total]
        if dport == 67:
            self.dhcp(frame, payload)
            return
        if not self.on_subnet and frame[:6] != MAC_ROUTER:
            p.append("off-subnet datagram not sent to the router")
        if ip[16:20] == self.host_ip and dport == self.port and self.host_up and self.server_up:
            self.apple_ip = ip[12:16]
            self.server.handle(payload, (socket.inet_ntoa(ip[12:16]), sport))

    def dhcp(self, frame, bootp):
        if len(bootp) < 300 or bootp[236:240] != bytes.fromhex("63825363"):
            self.b.problems.append("malformed DHCP request")
            return
        opts, i, mtype, req = bootp[240:], 0, 0, None
        while i < len(opts) and opts[i] != 255:
            if opts[i] == 0:
                i += 1
                continue
            code, ln = opts[i], opts[i + 1]
            val = opts[i + 2:i + 2 + ln]
            if code == 53:
                mtype = val[0]
            elif code == 50:
                req = val
            i += 2 + ln
        self.dhcp_seen.append(mtype)
        if mtype == 1:
            rtype = 2
        elif mtype == 3 and req == IP_LEASE:
            rtype = 5
        else:
            return
        chaddr = bootp[28:34]
        reply = bytearray(300)
        reply[0:3] = b"\x02\x01\x06"
        reply[4:8] = bootp[4:8]
        reply[10] = 0x80
        reply[16:20] = IP_LEASE
        reply[28:34] = chaddr
        reply[236:240] = bytes.fromhex("63825363")
        o = bytes([53, 1, rtype, 54, 4]) + IP_ROUTER + bytes([51, 4, 0, 1, 81, 128, 0,
            1, 4, 255, 255, 255, 0, 3, 4]) + IP_ROUTER + bytes([6, 4]) + IP_ROUTER + b"\xff"
        reply[240:240 + len(o)] = o
        self.deliver(self.udp_frame(BCAST, MAC_ROUTER, IP_ROUTER, b"\xff" * 4, 67, 68, bytes(reply)),
                     delay=self.dhcp_delay)


class Bench:
    def __init__(self, script, slot=3, card_slot=3, host_ip=(192, 168, 50, 10), **lan):
        self.problems = []
        self.out = []
        self.script = list(script)
        self.key = None
        self.done = False
        self.mpu = MPU()
        mem = ObservableMemory()
        self.mpu.memory = mem
        with open(BIN, "rb") as f:
            code = f.read()
        mem[0x2000:0x2000 + len(code)] = list(code)
        for a in range(0x9000, 0x9F00):  # a SYS file gets no cleared BSS
            mem[a] = 0xA5
        self.card = Card(self)
        self.lan = Lan(self, host_ip, **lan)
        base = 0xC080 + card_slot * 16
        mem.subscribe_to_read(range(base, base + 16), self.card.read)
        mem.subscribe_to_write(range(base, base + 16), self.card.write)
        mem.subscribe_to_read([0xC000], self.kbd)
        mem.subscribe_to_read([0xC010], self.strobe)
        mem.subscribe_to_write([0xC010], lambda a, v: self.strobe(a))
        self.mpu.pc = 0x2000

    def cycles(self):
        return self.mpu.processorCycles

    def text(self):
        return "".join(self.out)

    # ---- keyboard: a key is offered once its cue has been printed
    def kbd(self, addr):
        if self.key is None and self.script and self.script[0][0] == "key":
            _, key, cue = self.script[0]
            if self.text().endswith(cue) if cue == ">" else cue in self.text()[self.mark:]:
                self.script.pop(0)
                self.key = ord(key)
        return 0x80 | self.key if self.key is not None else 0

    def strobe(self, addr):
        if self.key is not None:
            self.key = None
            self.mark = len(self.text())
        return 0

    def rts(self):
        m = self.mpu
        lo = m.memory[0x100 + ((m.sp + 1) & 0xFF)]
        hi = m.memory[0x100 + ((m.sp + 2) & 0xFF)]
        m.sp = (m.sp + 2) & 0xFF
        m.pc = (((hi << 8) | lo) + 1) & 0xFFFF

    def trap(self):
        m = self.mpu
        pc = m.pc
        if pc == COUT:
            c = m.a & 0x7F
            self.out.append("\n" if c == 13 else chr(c))
            m.p |= 0x02                  # the ROM's COUT promises no flags: a
                                         # loop that branched on them printed
                                         # "MAC 02:" on the real machines
        elif pc == CROUT:
            self.out.append("\n")
        elif pc == PRBYTE:
            self.out.append("%02X" % m.a)
        elif pc == GETLN1:
            if not self.script or self.script[0][0] != "line":
                raise RuntimeError("program wants a line, script has %r\n%s" % (self.script[:1], self.text()))
            line = self.script.pop(0)[1]
            for i, ch in enumerate(line):
                m.memory[0x200 + i] = ord(ch) | 0x80
            m.memory[0x200 + len(line)] = 0x8D
            m.x = len(line)
            self.out.append(line + "\n")
        elif pc == MLI:
            self.done = True
            return
        elif pc not in (HOME, SETKBD, SETVID, TEXTINIT):
            raise RuntimeError("jump to %04X\n%s" % (pc, self.text()))
        self.rts()

    def run(self, max_seconds=4000):
        self.mark = 0
        m = self.mpu
        limit = max_seconds * CPU_HZ
        n = 0
        while not self.done:
            if m.pc >= 0xBF00:
                self.trap()
                continue
            m.step()
            n += 1
            if n & 0x3F == 0:
                self.card.service()
                self.lan.tick()
                if m.processorCycles > limit:
                    raise RuntimeError("ran past %d s\n%s" % (max_seconds, self.text()))
        return self.text()


# ---------------------------------------------------------------------------
FAILS = []
RACE_W = 1400                    # cycles: wide enough to catch back-to-back commands


def check(name, cond, detail=""):
    print("  %-58s %s" % (name, "ok" if cond else "FAIL " + detail))
    if not cond:
        FAILS.append(name)


def settings(kb=None, payload=None, burst=None):
    s = []
    for key, val in (("K", kb), ("P", payload), ("B", burst)):
        if val is not None:
            s += [("key", key, ">"), ("line", str(val))]
    return s


DHCP = [("line", ""), ("line", "")]                       # slot default, DHCP
QUIT = [("key", "Q", ">")]


def scenario(title, script, expect=(), absent=(), show=False, **kw):
    print(title)
    b = Bench(script, **kw)
    try:
        text = b.run()
    except RuntimeError as e:
        check("ran to QUIT", False, str(e)[-600:])
        return b, ""
    if show:
        print("    | " + text.replace("\n", "\n    | "))
        for l in b.lan.log:
            if l.strip():
                print("    server: " + l.strip())
    check("no protocol problems seen by the LAN model", not b.problems, repr(b.problems[:3]))
    for e in expect:
        check("prints %r" % e, e in text)
    for a in absent:
        check("does not print %r" % a, a not in text)
    return b, text


def main():
    if not os.path.exists(BIN):
        sys.exit("build apple2/u2test first (apple2/u2test/build.sh)")

    b, t = scenario(
        "1. slot 3, DHCP, 64 KB each way, defaults",
        DHCP + [("line", "192.168.50.10"), ("line", "")] + settings(kb=64) +
        [("key", "1", ">"), ("key", "2", ">")] + QUIT, show=True,
        expect=["MAC 02:A2:AD:07:36:0A", "IP 192.168.50.77 GW 192.168.50.1",
                "SEND 65536 BYTES", "RECV 65536 BYTES", "KB/S"],
        absent=["DATA ERRORS", "TIMEOUT", "FAILED"])
    check("DHCP was DISCOVER then REQUEST", b.lan.dhcp_seen == [1, 3], repr(b.lan.dhcp_seen))
    check("the Apple II answered the host's ARP request", b.lan.arp_replies_from_apple >= 1)
    check("both rings wrapped", b.card.stats["tx"] > 16 and b.card.stats["rx"] > 16)
    check("no frame dropped for a full ring", b.card.drop_full == 0, str(b.card.drop_full))

    b, t = scenario(
        "2. slot 5, static address, server behind the gateway, 1460 x 5, both",
        [("line", "5"), ("line", "192.168.50.20"), ("line", ""), ("line", "192.168.50.1"),
         ("line", "10.1.2.3"), ("line", "7000")] + settings(kb=48, payload=1460, burst=7) +
        [("key", "3", ">")] + QUIT, card_slot=5, host_ip=(10, 1, 2, 3), port=7000, noise=True,
        expect=["IP 192.168.50.20 GW 192.168.50.1", "P PAYLOAD=1460  B BURST=5",
                "H HOST 10.1.2.3:7000", "SEND 49152 BYTES", "RECV 49152 BYTES"],
        absent=["DATA ERRORS", "FAILED"])

    b, t = scenario(
        "3. wrong slot, then the right one; odd sizes (payload 1, 333)",
        [("line", "2"), ("line", "3"), ("line", "")] + [("line", "192.168.50.10"), ("line", "")] +
        settings(kb=1, payload=1, burst=7) + [("key", "3", ">")] +
        settings(kb=9, payload=333, burst=3) + [("key", "3", ">")] + QUIT,
        expect=["NO UTHERNET II IN THAT SLOT", "SEND 1024 BYTES", "RECV 1024 BYTES",
                "SEND 9216 BYTES", "RECV 9216 BYTES"],
        absent=["DATA ERRORS", "FAILED", "TIMEOUT"])

    b, t = scenario(
        "4. 3 % frame loss each way plus LAN noise: completes, data intact",
        DHCP + [("line", "192.168.50.10"), ("line", "")] + settings(kb=96) +
        [("key", "3", ">")] + QUIT, loss=0.03, noise=True, seed=7,
        expect=["SEND 98304 BYTES", "RECV 98304 BYTES", "TIMEOUT"],
        absent=["DATA ERRORS", "FAILED"])
    check("frames really were lost", b.lan.lost > 3, str(b.lan.lost))

    # one bit flipped in the card's receive ring: frame 30 is a data frame of
    # the receive test; byte 54+100 of the frame is payload byte 100
    script = DHCP + [("line", "192.168.50.10"), ("line", "")] + settings(kb=64) + \
        [("key", "2", ">")] + QUIT
    print("5. one bit flipped in the receive ring")
    b = Bench(script)
    b.card.corrupt_rx = (30, 54 + 100)
    t = b.run()
    line = [l for l in t.split("\n") if "DATA ERRORS" in l]
    check("reports exactly one bad byte", bool(line) and " DATA ERRORS 1 FIRST AT " in line[0], repr(line))
    if line:
        off = int(line[0].split("FIRST AT ")[1])
        want = u2test_server.pattern(off - 100, 101)[100]
        check("offset is byte 100 of a datagram", off % 1024 == 100, str(off))
        check("expected/got bytes are right",
              "EXPECTED %02X GOT %02X" % (want, want ^ 0x04) in t, t[-200:])
    check("server log carries the Apple II's count",
          any("Apple II reports 1 bad bytes" in l for l in b.lan.log), repr(b.lan.log[-2:]))

    print("6. one bit flipped in a frame the Apple II sent")
    b = Bench(DHCP + [("line", "192.168.50.10"), ("line", "")] + settings(kb=64) +
              [("key", "1", ">")] + QUIT)
    b.card.corrupt_tx = (40, 54 + 7)
    t = b.run()
    line = [l for l in t.split("\n") if "DATA ERRORS" in l]
    check("the server's finding is printed", bool(line) and " DATA ERRORS 1 FIRST AT " in line[0], repr(line))
    if line:
        check("offset is byte 7 of a datagram", int(line[0].split("FIRST AT ")[1]) % 1024 == 7)

    print("7. a damaged MACRAW length header: resynchronises")
    b = Bench(DHCP + [("line", "192.168.50.10"), ("line", "")] + settings(kb=64) +
              [("key", "2", ">")] + QUIT)
    b.card.corrupt_len = 25
    t = b.run()
    check("test still completes", "RECV 65536 BYTES" in t, t[-300:])
    check("DESYNC 1 reported", " DESYNC 1 " in t, t[-300:])
    check("no data errors", "DATA ERRORS" not in t)

    b, t = scenario(
        "8. loop mode, stopped by a key after pass 2",
        DHCP + [("line", "192.168.50.10"), ("line", "")] + settings(kb=16) +
        [("key", "4", ">"), ("key", " ", "PASS 2 ")] + QUIT,
        expect=["PASS 1 DATA ERR 0 OTHER 0 FAIL 0", "PASS 2 DATA ERR 0 OTHER 0 FAIL 0",
                "LOOP STOPPED AFTER 2 PASSES"],
        absent=["PASS 3 "])

    b, t = scenario(
        "9. host that does not exist; host up but no server",
        DHCP + [("line", "192.168.50.99"), ("line", "")] + settings(kb=4) + [("key", "1", ">")] +
        [("key", "H", ">"), ("line", "192.168.50.10"), ("line", "")] + [("key", "1", ">")] + QUIT,
        server_up=False,
        expect=["NO ARP ANSWER FROM SERVER/GATEWAY", "SEND FAILED: NO ANSWER AT 0"])

    # The DHCP server answers after 60 ms while broadcasts keep arriving. Up
    # to 2026-12-31 the command wait shared its counter with the message
    # waits, so every foreign frame consumed cut the wait to a few polls:
    # all the tries ran out before the OFFER (first attempt NO ANSWER on
    # both cards), and data waits timed out early the same way.
    print("10. slow DHCP server on a chatty LAN")
    b = Bench(DHCP + [("line", "192.168.50.10"), ("line", "")] + settings(kb=16) +
              [("key", "3", ">")] + QUIT, noise=True, seed=3)
    b.lan.noise_gap = (3000, 9000)
    b.lan.dhcp_delay = 60000
    try:
        t = b.run()
    except RuntimeError as e:
        t = str(e)
    check("address leased at the first attempt", "IP 192.168.50.77" in t and "NO ANSWER" not in t, t[-300:])
    check("one DISCOVER, one REQUEST", b.lan.dhcp_seen == [1, 3], repr(b.lan.dhcp_seen))
    check("no early timeouts in the tests", "RECV 16384 BYTES" in t and "TIMEOUT" not in t, t[-300:])

    # Firmware up to 2026-12-31: the doorbell clear lands after Sn_CR is
    # zeroed, and a command written in between is never served. The program
    # must count it (CARD), see that it was not executed, issue it again and
    # finish with the data intact.
    print("11. commands lost to the late doorbell clear (old firmware order)")
    b = Bench(DHCP + [("line", "192.168.50.10"), ("line", "")] + settings(kb=64) +
              [("key", "3", ">")] + QUIT, noise=True, seed=5)
    b.lan.noise_gap = (3000, 20000)
    b.card.race_window = RACE_W
    b.card.race_prob = 0.05
    try:
        t = b.run()
    except RuntimeError as e:
        t = str(e)
    lost = [c for c in b.card.lost_cmds if c in (0x20, 0x40)]
    cards = sum(int(l.split(" CARD ")[1].split()[0]) for l in t.split("\n") if " CARD " in l)
    rok = sum(int(l.split("REISSUED OK ")[1].split()[0]) for l in t.split("\n") if "REISSUED OK " in l)
    check("the model lost commands", len(lost) >= 2, repr(b.card.lost_cmds))
    check("every one counted as CARD and accepted when reissued",
          cards == len(lost) == rok, "lost %d CARD %d REISSUED OK %d" % (len(lost), cards, rok))
    check("both tests complete, data intact",
          "SEND 65536 BYTES" in t and "RECV 65536 BYTES" in t and "DATA ERRORS" not in t and "FAILED" not in t,
          t[-400:])
    check("no frame was sent doubled or dropped by the card", not b.problems, repr(b.problems[:3]))

    print()
    if FAILS:
        print("FAILED: %d check(s): %s" % (len(FAILS), "; ".join(FAILS)))
        return 1
    print("all u2test bench checks passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
