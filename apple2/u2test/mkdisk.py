#!/usr/bin/env python3
"""Make a 140 KB ProDOS disk image holding U2TEST.SYSTEM.

    mkdisk.py U2TEST.SYSTEM out.po [out.dsk] [--boot-from IMAGE]

Without --boot-from the volume holds only the program (start it from a
ProDOS that is already running). With --boot-from, the boot blocks and the
PRODOS file are copied from the given ProDOS disk image (.po/.hdv in block
order, .dsk/.do in DOS 3.3 sector order), which makes the image boot
straight into the test. ProDOS itself is Apple's and is not kept in this
repository. Standard library only; dates are left zero so the output is
reproducible.
"""
import argparse
import sys

BLOCKS = 280
VOLUME = "U2TEST"
# ProDOS block half -> DOS 3.3 logical sector, for .dsk (DOS order) images
DOS_SECTORS = [(0, 14), (13, 12), (11, 10), (9, 8), (7, 6), (5, 4), (3, 2), (1, 15)]


def po_to_dsk(po):
    out = bytearray(len(po))
    for b in range(len(po) // 512):
        track, i = divmod(b, 8)
        for half, sec in enumerate(DOS_SECTORS[i]):
            out[(track * 16 + sec) * 256:(track * 16 + sec) * 256 + 256] = \
                po[b * 512 + half * 256:b * 512 + half * 256 + 256]
    return bytes(out)


def dsk_to_po(dsk):
    out = bytearray(len(dsk))
    for b in range(len(dsk) // 512):
        track, i = divmod(b, 8)
        for half, sec in enumerate(DOS_SECTORS[i]):
            out[b * 512 + half * 256:b * 512 + half * 256 + 256] = \
                dsk[(track * 16 + sec) * 256:(track * 16 + sec) * 256 + 256]
    return bytes(out)


def load_image(path):
    with open(path, "rb") as f:
        data = f.read()
    if path.lower().endswith((".dsk", ".do")) and len(data) == 143360:
        data = dsk_to_po(data)
    return data


def read_file(img, name):
    """Return (bytes, file type, aux type) of a file in the volume directory."""
    def block(n):
        return img[n * 512:n * 512 + 512]

    blk = 2
    while blk:
        d = block(blk)
        for k in range(13):
            e = d[4 + 39 * k:4 + 39 * k + 39]
            kind, ln = e[0] >> 4, e[0] & 15
            if kind in (1, 2, 3) and e[1:1 + ln].decode("ascii") == name:
                key = e[17] | e[18] << 8
                eof = e[21] | e[22] << 8 | e[23] << 16
                if kind == 1:
                    blocks = [key]
                else:
                    def index(n):
                        i = block(n)
                        return [i[j] | i[256 + j] << 8 for j in range(256)]
                    blocks = index(key) if kind == 2 else [b for m in index(key) if m for b in index(m)]
                data = b"".join(block(b) if b else bytes(512) for b in blocks[:(eof + 511) // 512])
                return data[:eof], e[16], e[31] | e[32] << 8
        blk = d[2] | d[3] << 8
    raise SystemExit("no file %s in the boot source image" % name)


def message_boot_block():
    """Boot block for the program-only image: say so and drop to the monitor.

    Both the Disk II and the block-device boot ROMs load block 0 at $0800
    and jump to $0801.
    """
    text = "\rU2TEST IS NOT A BOOT DISK.\rBOOT PRODOS, THEN RUN\r-/U2TEST/U2TEST.SYSTEM\r\r"
    code = bytes([0x01,                  # $0800 sector count for the Disk II ROM
                  0xA2, 0x00,            # $0801 ldx #0
                  0xBD, 0x13, 0x08,      # $0803 lda $0813,x
                  0xF0, 0x06,            # $0806 beq $080E
                  0x20, 0xED, 0xFD,      # $0808 jsr COUT
                  0xE8,                  # $080B inx
                  0xD0, 0xF5,            # $080C bne $0803
                  0x4C, 0x69, 0xFF,      # $080E jmp MONZ
                  0x00, 0x00])
    return code + bytes(ord(c) | 0x80 for c in text) + b"\x00"


class Volume:
    def __init__(self):
        self.img = bytearray(BLOCKS * 512)
        self.next_free = 7               # 0-1 boot, 2-5 directory, 6 bitmap
        self.entries = []
        for i, blk in enumerate(range(2, 6)):
            prev = blk - 1 if i else 0
            nxt = blk + 1 if i < 3 else 0
            self.img[blk * 512:blk * 512 + 4] = bytes([prev & 255, prev >> 8, nxt & 255, nxt >> 8])

    def alloc(self):
        if self.next_free >= BLOCKS:
            raise SystemExit("disk full")
        self.next_free += 1
        return self.next_free - 1

    def put(self, blk, data):
        self.img[blk * 512:blk * 512 + len(data)] = data

    def add(self, name, data, ftype, aux):
        nblocks = max(1, (len(data) + 511) // 512)
        if nblocks == 1:
            kind, key, used = 1, self.alloc(), 1
            self.put(key, data)
        elif nblocks <= 256:
            kind, key, used = 2, self.alloc(), nblocks + 1
            index = bytearray(512)
            for i in range(nblocks):
                b = self.alloc()
                self.put(b, data[i * 512:i * 512 + 512])
                index[i], index[256 + i] = b & 255, b >> 8
            self.put(key, index)
        else:
            raise SystemExit("%s is too large for this tool" % name)
        e = bytearray(39)
        e[0] = kind << 4 | len(name)
        e[1:1 + len(name)] = name.encode("ascii")
        e[16] = ftype
        e[17:19] = key.to_bytes(2, "little")
        e[19:21] = used.to_bytes(2, "little")
        e[21:24] = len(data).to_bytes(3, "little")
        e[30] = 0xE3                     # access: destroy, rename, write, read
        e[31:33] = aux.to_bytes(2, "little")
        e[37:39] = (2).to_bytes(2, "little")
        self.entries.append(e)

    def finish(self):
        h = bytearray(39)
        h[0] = 0xF0 | len(VOLUME)
        h[1:1 + len(VOLUME)] = VOLUME.encode("ascii")
        h[30] = 0xC3
        h[31] = 39                       # entry length
        h[32] = 13                       # entries per block
        h[33:35] = len(self.entries).to_bytes(2, "little")
        h[35:37] = (6).to_bytes(2, "little")
        h[37:39] = BLOCKS.to_bytes(2, "little")
        self.put(2, self.img[2 * 512:2 * 512 + 4] + h)
        for i, e in enumerate(self.entries):
            self.img[2 * 512 + 4 + 39 * (i + 1):2 * 512 + 4 + 39 * (i + 2)] = e
        bitmap = bytearray(512)
        for b in range(self.next_free, BLOCKS):
            bitmap[b >> 3] |= 0x80 >> (b & 7)
        self.put(6, bitmap)
        return bytes(self.img)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("program")
    ap.add_argument("po")
    ap.add_argument("dsk", nargs="?")
    ap.add_argument("--boot-from", metavar="IMAGE")
    args = ap.parse_args()

    vol = Volume()
    if args.boot_from:
        src = load_image(args.boot_from)
        vol.put(0, src[:1024])
        data, ftype, aux = read_file(src, "PRODOS")
        vol.add("PRODOS", data, ftype, aux)
    else:
        vol.put(0, message_boot_block())
    with open(args.program, "rb") as f:
        vol.add("U2TEST.SYSTEM", f.read(), 0xFF, 0x2000)
    img = vol.finish()
    with open(args.po, "wb") as f:
        f.write(img)
    if args.dsk:
        with open(args.dsk, "wb") as f:
            f.write(po_to_dsk(img))
    return 0


if __name__ == "__main__":
    sys.exit(main())
