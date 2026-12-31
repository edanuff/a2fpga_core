#!/usr/bin/env python3
"""vnc_test_server.py - a VNC server that shows an animated test picture.

For exercising a card's Uthernet II with a IIgs VNC client (VNCview GS over
Marinetti): sustained TCP receive while Super Hi-Res is redrawn. It serves
nothing of the host's real desktop and needs no password, so it is safe to
leave listening on a bench LAN. Bench tool, standard library only.

  python3 tools/vnc_test_server.py [port, default 5900] [frames/s, default 5]

Connect the client to this host, display 0. The desktop is 320x200 (the
IIgs Super Hi-Res size): eight colour bars, a checkered band of the same
colours dimmed, a grey ramp, and a striped block that bounces over all of
it. Any stray, stale or misplaced pixel is damage on the way to the screen.

Protocol: RFB 3.3, security "none", Raw encoding only, 8-bit BGR233 by
default and converted when the client sets another true-colour format (or a
colour map). It never sends an update with no rectangles. It logs each
client's version, pixel format, offered encodings, its first 30 requests
with what was sent, and a running total every 10 seconds.

Checked 2026-12-31 with VNCview GS 1.0.2 on a ROM 03 IIgs through the
a2p25 card: full picture in about 4 s, then 2-3 updates/s.
"""
import socket, struct, sys, threading, time
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 5900
FPS = float(sys.argv[2]) if len(sys.argv) > 2 else 5.0
W, H = 320, 200
BW, BH = 48, 32

def base_pixel(x, y):          # canonical 8-bit BGR233: rrr in bits 0-2, ggg 3-5, bb 6-7
    if y < 150:
        bar = x * 8 // W
        r, g, b = (7 if bar & 4 else 0), (7 if bar & 2 else 0), (3 if bar & 1 else 0)
        if (x // 16 + y // 16) & 1 and y >= 100: r, g, b = r >> 1, g >> 1, b >> 1
    else:
        v = x * 8 // W
        r, g, b = v, v, v >> 1
    return r | g << 3 | b << 6
BASE = [bytes(base_pixel(x, y) for x in range(W)) for y in range(H)]

def block_pos(t):
    def tri(v, span): v %= 2 * span; return v if v < span else 2 * span - v
    return tri(int(t * 7), W - BW), tri(int(t * 5), H - BH)

def row(y, x0, w, frame):
    bx, by = block_pos(frame)
    r = bytearray(BASE[y][x0:x0 + w])
    if by <= y < by + BH:
        a, b = max(bx, x0), min(bx + BW, x0 + w)
        if a < b:
            c = 0x3F if ((y - by) // 8 + frame) & 1 else 0xC7
            r[a - x0:b - x0] = bytes([c]) * (b - a)
    return bytes(r)

class Client(threading.Thread):
    def __init__(self, s, addr):
        super().__init__(daemon=True); self.s, self.addr = s, addr
        self.bpp, self.big, self.true = 8, 0, 1
        self.maxs, self.shifts = (7, 7, 3), (0, 3, 6)
        self.lut = None; self.sent_frame = -1; self.nbytes = 0; self.nupd = 0
    def rd(self, n):
        b = b''
        while len(b) < n:
            c = self.s.recv(n - len(b))
            if not c: raise EOFError
            b += c
        return b
    def mklut(self):
        if self.bpp == 8 and (not self.true or (self.maxs, self.shifts) == ((7, 7, 3), (0, 3, 6))):
            self.lut = None; return
        fmt = ('>' if self.big else '<') + {8: 'B', 16: 'H', 32: 'I'}[self.bpp]
        lut = []
        for v in range(256):
            r, g, b = v & 7, v >> 3 & 7, v >> 6
            p = (r * self.maxs[0] // 7) << self.shifts[0] | (g * self.maxs[1] // 7) << self.shifts[1] | (b * self.maxs[2] // 3) << self.shifts[2]
            lut.append(struct.pack(fmt, p & ((1 << self.bpp) - 1)))
        self.lut = lut
    def conv(self, r):
        return r if self.lut is None else b''.join(map(self.lut.__getitem__, r))
    def send_rects(self, rects, frame):
        out = [struct.pack('>BxH', 0, len(rects))]
        for x, y, w, h in rects:
            out.append(struct.pack('>HHHHi', x, y, w, h, 0))
            out.extend(self.conv(row(yy, x, w, frame)) for yy in range(y, y + h))
        data = b''.join(out); self.s.sendall(data); self.nbytes += len(data); self.nupd += 1
    def run(self):
        try:
            self.s.sendall(b'RFB 003.003\n'); ver = self.rd(12)
            self.s.sendall(struct.pack('>I', 1))          # security: none
            self.rd(1)                                    # ClientInit
            name = b'a2fpga test pattern'
            self.s.sendall(struct.pack('>HHBBBBHHHBBB3xI', W, H, 8, 8, 0, 1, 7, 7, 3, 0, 3, 6, len(name)) + name)
            print(time.strftime('%T'), 'client', self.addr[0], ver.strip().decode('ascii', 'replace'), flush=True)
            t0 = time.time(); last = t0
            while True:
                m = self.rd(1)[0]
                if m == 0:
                    f = self.rd(19)[3:]
                    self.bpp, _, self.big, self.true, rm, gm, bm, rs, gs, bs = struct.unpack('>BBBBHHHBBB', f[:13])
                    self.maxs, self.shifts = (rm, gm, bm), (rs, gs, bs); self.mklut()
                    print('  pixel format: %d bpp, true-colour %d, max %s shift %s' % (self.bpp, self.true, self.maxs, self.shifts), flush=True)
                    if not self.true:                     # colour map: BGR233 palette
                        ents = b''.join(struct.pack('>HHH', (v & 7) * 65535 // 7, (v >> 3 & 7) * 65535 // 7, (v >> 6) * 65535 // 3) for v in range(256))
                        self.s.sendall(struct.pack('>BxHH', 1, 0, 256) + ents)
                elif m == 2:
                    n = struct.unpack('>xH', self.rd(3))[0]; enc = struct.unpack('>%di' % n, self.rd(4 * n))
                    print('  encodings offered:', enc, flush=True)
                elif m == 3:
                    inc, x, y, w, h = struct.unpack('>BHHHH', self.rd(9))
                    self.nreq = getattr(self, 'nreq', 0) + 1
                    if self.nreq <= 30: print('  %s request %d: incremental %d area %d,%d %dx%d' % (time.strftime('%T'), self.nreq, inc, x, y, w, h), flush=True)
                    x, y = min(x, W), min(y, H); w, h = min(w, W - x), min(h, H - y)
                    if inc and self.sent_frame >= 0:
                        while int((time.time() - t0) * FPS) == self.sent_frame: time.sleep(0.01)
                    frame = int((time.time() - t0) * FPS)
                    if inc and self.sent_frame >= 0:
                        rects = []
                        for f in (self.sent_frame, frame):
                            bx, by = block_pos(f)
                            ax, ay = max(bx, x), max(by, y); cx, cy = min(bx + BW, x + w), min(by + BH, y + h)
                            if ax < cx and ay < cy: rects.append((ax, ay, cx - ax, cy - ay))
                        if not rects: rects = [(x, y, 1, 1)] if w and h else []
                        self.send_rects(rects, frame)
                        if self.nreq <= 30: print('    sent', rects, flush=True)
                    elif w and h:
                        self.send_rects([(x, y, w, h)], frame)
                    else:
                        self.send_rects([], frame)
                    self.sent_frame = frame
                    if time.time() - last > 10:
                        print('  %s  %d updates, %d KB sent' % (self.addr[0], self.nupd, self.nbytes // 1024), flush=True); last = time.time()
                elif m == 4:
                    self.rd(7); print('  key event', flush=True)
                elif m == 5: self.rd(5)
                elif m == 6: self.rd(struct.unpack('>3xI', self.rd(7))[0])
                else: raise ValueError('message %d' % m)
        except (EOFError, OSError, ValueError) as e:
            print(time.strftime('%T'), 'client', self.addr[0], 'gone (%s); %d updates, %d KB' % (type(e).__name__, self.nupd, self.nbytes // 1024), flush=True)
        finally:
            self.s.close()

srv = socket.socket(); srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); srv.bind(('0.0.0.0', PORT)); srv.listen(4)
print('test-pattern VNC server on port %d, %dx%d, %.0f fps' % (PORT, W, H, FPS), flush=True)
while True:
    Client(*srv.accept()).start()
