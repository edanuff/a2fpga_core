#!/usr/bin/env python3
"""Server side of U2TEST, the Uthernet II throughput and integrity test.

The Apple II program (apple2/u2test) talks to this over UDP. The server
sinks and verifies the pattern of the send test, sources the pattern of the
receive test, times both and returns the figures the Apple II prints.
Standard library only. Protocol: apple2/u2test/README.md.

    python3 tools/u2test_server.py              # UDP port 6502, all addresses
    python3 tools/u2test_server.py --port 7000 --verbose

--drop-every / --corrupt-every damage the data this server SENDS, to check
that the Apple II side reports what it should (bench use).
"""
import argparse
import socket
import struct
import sys
import time

MAGIC = b"U2"
HDR = struct.Struct("<2sBBIHH")          # magic, type, b3, offset, length, aux
RESULT = struct.Struct("<IIIIIBBH")      # ms, KB/s*10, bytes, mismatches,
                                         # first offset, expected, got, out-of-seq
T_START, T_DATA, T_REQ, T_DONE = 1, 2, 3, 4
T_STARTA, T_ACK, T_SDATA, T_RESULT = 0x81, 0x82, 0x83, 0x84
MODE_SEND, MODE_RECV = 1, 2              # named from the Apple II's side
MAX_PAYLOAD = 1460

_T = bytes((x * 181 + 67) & 0xFF for x in range(256))


def pattern(offset, length):
    """Payload of the data datagram that starts at stream offset `offset`.

    Byte i is (i & 0xFF) ^ key(i >> 8); the key mixes the page number with
    the four offset bytes through T, so every 256-byte page of every
    datagram is a counter XORed with a different constant.
    """
    o0, o1, o2, o3 = offset & 0xFF, (offset >> 8) & 0xFF, (offset >> 16) & 0xFF, (offset >> 24) & 0xFF
    out = bytearray(length)
    for page in range((length + 255) // 256):
        key = _T[_T[_T[(o0 + page) & 0xFF] ^ o1] ^ o2] ^ o3
        base = page * 256
        n = min(256, length - base)
        out[base:base + n] = bytes(i ^ key for i in range(n))
    return bytes(out)


class Session:
    def __init__(self, sid, mode, total, psize):
        self.sid, self.mode, self.total, self.psize = sid, mode, total, psize
        self.expected = 0
        self.t0 = None
        self.t_last = None
        self.mism = 0
        self.first = 0
        self.exp = 0
        self.got = 0
        self.oos = 0
        self.sent = 0                    # data datagrams sent (receive test)
        self.result = None


class Server:
    def __init__(self, sock, args, out=sys.stdout):
        self.sock = sock
        self.args = args
        self.out = out
        self.sessions = {}
        self.n_sent = 0

    def log(self, msg):
        print(time.strftime("%H:%M:%S ") + msg, file=self.out, flush=True)

    def send(self, addr, mtype, b3, offset, length, aux, body=b""):
        self.sock.sendto(HDR.pack(MAGIC, mtype, b3, offset, length, aux) + body, addr)

    def handle(self, data, addr):
        if len(data) < HDR.size:
            return
        magic, mtype, b3, offset, length, aux = HDR.unpack_from(data)
        if magic != MAGIC:
            return
        body = data[HDR.size:]
        now = time.monotonic()
        s = self.sessions.get(addr)

        if mtype == T_START:
            if s is None or s.sid != aux or s.result is not None:
                if b3 not in (MODE_SEND, MODE_RECV) or not 1 <= length <= MAX_PAYLOAD:
                    return
                s = self.sessions[addr] = Session(aux, b3, offset, length)
                if b3 == MODE_SEND:
                    s.t0 = now
                if self.args.verbose:
                    self.log("%s start %s %d bytes, payload %d" % (
                        addr[0], "SEND" if b3 == MODE_SEND else "RECV", offset, length))
            self.send(addr, T_STARTA, b3, offset, length, aux)
            return
        if s is None:
            return

        if mtype == T_DATA and s.mode == MODE_SEND:
            if offset == s.expected and length == len(body) and offset + length <= s.total:
                want = pattern(offset, length)
                if body != want:
                    for i in range(length):
                        if body[i] != want[i]:
                            if s.mism == 0:
                                s.first, s.exp, s.got = offset + i, want[i], body[i]
                            s.mism += 1
                s.expected += length
                s.t_last = now
            else:
                s.oos += 1
                if self.args.verbose:
                    self.log("%s out of sequence: offset %d len %d/%d, expected %d" % (
                        addr[0], offset, length, len(body), s.expected))
            if aux & 1:
                self.send(addr, T_ACK, b3, s.expected, 0, 0)

        elif mtype == T_REQ and s.mode == MODE_RECV:
            if s.t0 is None:
                s.t0 = now
            psize = min(length, MAX_PAYLOAD)
            count = max(1, min(aux, 64))
            off = offset
            for n in range(count):
                if off >= s.total:
                    break
                ln = min(psize, s.total - off)
                last = n == count - 1 or off + ln >= s.total
                payload = pattern(off, ln)
                self.n_sent += 1
                drop = self.args.drop_every and self.n_sent % self.args.drop_every == 0
                if self.args.corrupt_every and self.n_sent % self.args.corrupt_every == 0:
                    bad = bytearray(payload)
                    bad[len(bad) // 2] ^= 0x40
                    payload = bytes(bad)
                if not drop:
                    self.send(addr, T_SDATA, b3, off, ln, 1 if last else 0, payload)
                s.sent += 1
                off += ln

        elif mtype == T_DONE:
            if aux != s.sid:
                return
            if s.result is None:
                if s.mode == MODE_SEND:
                    nbytes = s.expected
                    t1 = s.t_last if s.t_last is not None else now
                else:
                    nbytes = offset
                    t1 = now
                t0 = s.t0 if s.t0 is not None else t1
                ms = max(1, int(round((t1 - t0) * 1000)))
                rate10 = nbytes * 10000 // (1024 * ms)
                s.result = RESULT.pack(ms, rate10, nbytes, s.mism, s.first, s.exp, s.got,
                                       min(s.oos, 0xFFFF))
                extra = []
                if s.mode == MODE_SEND:
                    extra.append("%d bad bytes" % s.mism)
                    if s.mism:
                        extra.append("first at %d expected %02X got %02X" % (s.first, s.exp, s.got))
                    extra.append("%d out-of-sequence datagrams" % s.oos)
                else:
                    extra.append("Apple II reports %d%s bad bytes" % (
                        length, "+" if length == 0xFFFF else ""))
                    resent = s.sent - (nbytes + s.psize - 1) // s.psize
                    extra.append("%d datagrams sent again" % max(0, resent))
                if nbytes != s.total:
                    extra.append("INCOMPLETE (%d of %d)" % (nbytes, s.total))
                self.log("%s %s %d bytes in %d.%03d s = %d.%d KB/s; %s" % (
                    addr[0], "SEND" if s.mode == MODE_SEND else "RECV", nbytes,
                    ms // 1000, ms % 1000, rate10 // 10, rate10 % 10, ", ".join(extra)))
            self.send(addr, T_RESULT, s.mode, s.expected, 0, s.sid, s.result)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--port", type=int, default=6502, help="UDP port (default 6502)")
    ap.add_argument("--bind", default="0.0.0.0", help="address to listen on (default all)")
    ap.add_argument("--verbose", "-v", action="store_true", help="log starts and sequence errors")
    ap.add_argument("--drop-every", type=int, default=0, metavar="N",
                    help="fault injection: do not send every Nth data datagram")
    ap.add_argument("--corrupt-every", type=int, default=0, metavar="N",
                    help="fault injection: flip a bit in every Nth data datagram sent")
    args = ap.parse_args(argv)

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 1 << 20)
    sock.bind((args.bind, args.port))
    srv = Server(sock, args)
    srv.log("u2test server on UDP %s:%d" % (args.bind, args.port))
    try:
        while True:
            data, addr = sock.recvfrom(2048)
            srv.handle(data, addr)
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
