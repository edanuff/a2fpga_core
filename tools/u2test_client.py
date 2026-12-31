#!/usr/bin/env python3
"""Host-side stand-in for the Apple II U2TEST program.

Speaks the same UDP protocol to tools/u2test_server.py, with the same
burst/ACK logic, so the server can be checked without a card and the
network path between two hosts can be measured as a baseline.

    python3 tools/u2test_client.py 192.168.1.10 --kb 256
"""
import argparse
import socket
import sys

from u2test_server import (HDR, MAGIC, RESULT, T_ACK, T_DATA, T_DONE, T_REQ, T_RESULT,
                           T_SDATA, T_START, T_STARTA, pattern)


class Client:
    def __init__(self, host, port, timeout=2.0, retries=5):
        self.addr = (host, port)
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.sock.settimeout(timeout)
        self.retries = retries
        self.session = 0
        self.bid = 0
        self.corrupt_at = None           # stream offset to damage in the send test

    def tx(self, mtype, b3, offset, length, aux, body=b""):
        self.sock.sendto(HDR.pack(MAGIC, mtype, b3, offset, length, aux) + body, self.addr)

    def rx(self, want):
        while True:
            data, _ = self.sock.recvfrom(2048)
            if len(data) >= HDR.size and data[:2] == MAGIC and data[2] == want:
                return HDR.unpack_from(data) + (data[HDR.size:],)

    def exchange(self, want, check, *msg):
        for _ in range(self.retries):
            self.tx(*msg)
            try:
                while True:
                    r = self.rx(want)
                    if check(r):
                        return r
            except socket.timeout:
                pass
        raise RuntimeError("no answer from %s:%d" % self.addr)

    def start(self, mode, total, psize):
        self.session = (self.session + 1) & 0xFFFF
        self.exchange(T_STARTA, lambda r: r[5] == self.session,
                      T_START, mode, total, psize, self.session)

    def done(self, mode, pos, errors=0):
        r = self.exchange(T_RESULT, lambda r: r[5] == self.session,
                          T_DONE, mode, pos, min(errors, 0xFFFF), self.session)
        return RESULT.unpack(r[6][:RESULT.size])

    def send_test(self, total, psize, burst):
        self.start(1, total, psize)
        pos = tries = 0
        while pos < total:
            start = pos
            self.bid = (self.bid + 1) & 0xFF
            for n in range(burst):
                ln = min(psize, total - pos)
                body = pattern(pos, ln)
                if self.corrupt_at is not None and pos <= self.corrupt_at < pos + ln:
                    body = bytearray(body)
                    body[self.corrupt_at - pos] ^= 0x01
                    self.corrupt_at = None
                last = n == burst - 1 or pos + ln == total
                self.tx(T_DATA, self.bid, pos, ln, 1 if last else 0, bytes(body))
                pos += ln
                if last:
                    break
            try:
                while True:
                    r = self.rx(T_ACK)
                    if r[2] == self.bid:
                        break
                pos = r[3]
                tries = 0
            except socket.timeout:
                tries += 1
                if tries >= self.retries:
                    raise RuntimeError("send test: no ACK at %d" % start)
                pos = start
        return self.done(1, pos)

    def recv_test(self, total, psize, burst):
        self.start(2, total, psize)
        pos = tries = errors = 0
        first = None
        while pos < total:
            self.bid = (self.bid + 1) & 0xFF
            self.tx(T_REQ, self.bid, pos, psize, burst)
            progressed = False
            try:
                while True:
                    _, _, b3, off, ln, aux, body = self.rx(T_SDATA)
                    if b3 != self.bid:
                        continue
                    if off == pos and ln == len(body):
                        want = pattern(off, ln)
                        if body != want:
                            for i in range(ln):
                                if body[i] != want[i]:
                                    errors += 1
                                    if first is None:
                                        first = off + i
                        pos += ln
                        progressed = True
                    if aux & 1 or pos >= total:
                        break
            except socket.timeout:
                pass
            tries = 0 if progressed else tries + 1
            if tries >= self.retries:
                raise RuntimeError("receive test: no data at %d" % pos)
        return self.done(2, pos, errors), errors, first


def show(name, res, local_errors=None, first=None):
    ms, rate10, nbytes, mism, sfirst, exp, got, oos = res
    line = "%s %d bytes %d.%03d s %d.%d KB/s" % (name, nbytes, ms // 1000, ms % 1000,
                                                 rate10 // 10, rate10 % 10)
    if local_errors is None:
        line += "; server saw %d bad bytes, %d out of sequence" % (mism, oos)
        if mism:
            line += ", first at %d expected %02X got %02X" % (sfirst, exp, got)
    else:
        line += "; %d bad bytes" % local_errors
        if local_errors:
            line += ", first at %d" % first
    print(line)
    return mism if local_errors is None else local_errors


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("host")
    ap.add_argument("--port", type=int, default=6502)
    ap.add_argument("--kb", type=int, default=256, help="kilobytes per test (default 256)")
    ap.add_argument("--payload", type=int, default=1024, help="pattern bytes per datagram")
    ap.add_argument("--burst", type=int, default=4, help="datagrams per burst")
    ap.add_argument("--corrupt-at", type=int, default=None, metavar="OFFSET",
                    help="damage the byte at this stream offset of the send test")
    args = ap.parse_args(argv)
    c = Client(args.host, args.port)
    c.corrupt_at = args.corrupt_at
    total = args.kb * 1024
    bad = show("SEND", c.send_test(total, args.payload, args.burst))
    res, errors, first = c.recv_test(total, args.payload, args.burst)
    bad += show("RECV", res, errors, first)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
