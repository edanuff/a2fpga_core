# U2TEST: Uthernet II throughput and integrity test

A ProDOS 8 program for the Apple //e and IIgs (plain 6502, 40 columns) that pushes a known
pattern through the emulated Uthernet II in both directions, checks every byte, and reports
bytes, time and KB/s. Its peer is [`tools/u2test_server.py`](../../tools/u2test_server.py) on a
Mac or any host with Python 3 on the same LAN.

Status (2026-12-31): assembled, run on an emulated 6502 against a model of the card
([`sim/u2test`](../../sim/u2test/test_u2test.py)), and booted to its first prompt in MAME's
//e and IIgs. Run on the a2p25 in a //e and a ROM 03 IIgs over USB Ethernet (2026-12-31):
zero data errors; about 45 / 38 KB/s send / receive on the //e and 76 / 72 KB/s on the IIgs.
Not yet run over the Wi-Fi uplink.

## Why MACRAW and UDP, and why its own server

The coprocessor firmware implements the W5100's MACRAW mode only; a TCP or UDP socket OPEN is
parked as CLOSED ([peripheral-cards.md](../../docs/peripheral-cards.md#uthernet-ii--uthernet2sv),
`w5100.c`). So the W5100's own TCP is not available, iperf cannot be spoken without carrying a
whole TCP stack, and every real program for these cards (IP65, Contiki, Marinetti) drives
socket 0 in MACRAW too. U2TEST does the same with a small stack of its own (ARP, a DHCP
client, UDP) and a protocol made for the job:

- UDP with the checksum left at zero in the Apple II's datagrams, so a byte damaged in the
  card's buffers reaches the pattern check and is reported with its offset, instead of being
  dropped by the host's stack and showing up only as a retry.
- No TCP delayed-ACK or window behaviour of the host in the figures.
- The server keeps the time, so no clock is needed on the Apple II and the same figure is on
  both screens.
- The real binary can be run on an emulated 6502 against the real server code (the bench).

Both 8 KB of the W5100's buffer space go to socket 0 (`RMSR` = `TMSR` = 3), so the test covers
all 16 KB that the HyperRAM-buffer option (`A2_FEATURE_U2_BUF_PSRAM`) moves out of block RAM,
and both rings wrap every eight datagrams or so.

## Build

```sh
apple2/u2test/build.sh
```

Needs cc65 (`ca65`, `ld65`; `brew install cc65`) and Python 3. It writes

- `build/U2TEST.SYSTEM`, the SYS file (loads and runs at `$2000`);
- `u2test.po` and `u2test.dsk`, the same 140 KB ProDOS volume `/U2TEST` in block order and in
  DOS 3.3 sector order, holding only the program. Booted, they print how to start it.

The bootable pair, `u2test_boot.po` and `u2test_boot.dsk`, also holds the boot blocks and the
`PRODOS` file of ProDOS 2.4.2 (Apple's, not covered by this repository's licence). It is
rebuilt only when a ProDOS 8 disk image is named, so do that after every change to the
program:

```sh
PRODOS_IMAGE=/path/to/ProDOS_2_4_2.dsk apple2/u2test/build.sh
```

All four images are committed.

## Run

1. On the Mac: `python3 tools/u2test_server.py` (UDP port 6502; `--port N` for another, `-v`
   for more log). Allow incoming connections if macOS asks. Note the Mac's address
   (`ipconfig getifaddr en0`).
2. Put an image on the card's USB stick and mount it: `u2test_boot.po` (or `.dsk`) as the boot disk,
   or `u2test.dsk` / `u2test.po` as a second drive beside a ProDOS boot volume, then from
   BASIC: `-/U2TEST/U2TEST.SYSTEM`.
3. Answer the prompts:
   - `SLOT (1-7) [3]`: RETURN for slot 3, where the cards put the Uthernet II by default. The
     probe writes to the slot's `$C0n4`-`$C0n7`, so do not point it at another card.
   - `IP ADDRESS (RETURN=DHCP)`: RETURN, or type an address and then the netmask and gateway.
   - `SERVER IP`, `PORT [6502]`: the Mac.
4. The menu:

   | Key | Does |
   |---|---|
   | `1` | send test: the Apple II sends, the server verifies |
   | `2` | receive test: the server sends, the Apple II verifies at the data port |
   | `3` | both, once |
   | `4` | both, again and again until a key is pressed, with running totals (soak) |
   | `K` | kilobytes per test (default 256) |
   | `P` | pattern bytes per datagram, 1-1460 (default 1024) |
   | `B` | datagrams per burst, 1-7 (default 4; reduced if the burst would not fit the 8 KB ring) |
   | `H` | server address and port |
   | `D` | stall watch on/off (default off): after a `CARD` event, watch `Sn_CR` for about 5 s more before issuing the command again, to tell a late coprocessor from a lost command |
   | `Q` | quit to ProDOS |

   Any key stops a running test. The six hex digits at the bottom right are the byte position.

## Reading the output

```
SEND 262144 BYTES 4.902 S 52.2 KB/S
RECV 262144 BYTES 5.688 S 45.0 KB/S
```

Bytes are pattern bytes that arrived in order; KB is 1024 bytes; the time is the server's
(send: START received to the last in-order byte; receive: first request to the Apple II's
DONE). Lines follow only when something happened:

| Line | Meaning |
|---|---|
| `DATA ERRORS n FIRST AT offset`, `EXPECTED xx GOT yy` | bytes that did not match the pattern, the stream offset of the first, and its values. In the send test the server found them, in the receive test the Apple II did. **This is the integrity result; it should never appear.** |
| `TIMEOUT n` | waits of about 2 s (at 1 MHz) that ended without the expected answer: a frame lost in either direction |
| `RESENT n` | send test: bursts the server asked to have repeated from an earlier offset |
| `OUT-OF-SEQ n` | datagrams that arrived with another offset than the next one expected (a loss before them, or a duplicate) |
| `BAD-IP n` | received IPv4 frames whose header checksum failed: damage in a header rather than in the pattern |
| `BAD-LEN n` | test datagrams whose length field does not fit the frame |
| `DESYNC n` | the receive ring's two-byte record length was implausible; the socket was reopened |
| `CARD n` | commands (`SEND`/`RECV`/`OPEN`) the coprocessor had not acknowledged (zeroed `Sn_CR`) after about 0.7 s at 1 MHz. Each is issued again, up to four times, which is harmless whether or not the first was executed. Two more lines then say what became of them: |
| `LATE n` | (stall watch on) `Sn_CR` cleared by itself within about 5 s more: the coprocessor was busy, the command was not lost |
| `REISSUED OK n` | accepted when issued again: the coprocessor was alive and had not seen the first one |
| `SEND DONE/LOST a/b` | at the time-out `S0_TX_RD` had (a) or had not (b) caught up with `S0_TX_WR`: the frame went out and only the acknowledgement is missing, or the command was never executed |
| `RECV STALE/OTHER a/b` | `S0_RX_RSR` was still the value read before the frame was consumed (a: not executed), or had changed (b: executed, or another frame arrived meanwhile) |
| `FAILED: NO ANSWER AT offset` | five tries in a row without progress |

Loop mode prints `PASS n DATA ERR e OTHER o FAIL f` after each pass: the total of bad bytes,
of all the other counters, and of failed tests. The server prints one line per test with the
same figures, so a soak can be followed from the Mac.

What limits the figure: the 6502 itself. The inner loops cost 14 (send) and 17 (receive)
cycles a byte, about 71 and 59 KB/s at 1.02 MHz before any header or card latency; the bench's model
(coprocessor answering each `SEND`/`RECV` 1 ms late) gives 53 and 46 KB/s. A IIgs at 2.8 MHz
has more headroom and shows the card's own latency better, as does a small payload (`P`),
where the per-frame cost dominates. Timeouts are counted loops, so they are shorter on a
faster machine (about 0.7 s on a IIgs in fast mode).

`CARD` events with `SEND LOST` / `RECV STALE` and `REISSUED OK` are the signature of the
doorbell race in the ESP32 firmware up to 2026-12-31 (`w5100_poll()` cleared the doorbell
after zeroing `Sn_CR`, so a command written in between lost its doorbell bit); they should be
zero on firmware with the clear moved ahead of the service. Both cards showed `CARD` events
on the first hardware runs (2026-12-31, a2p25 //e and ROM 03 IIgs, zero data errors), about
one per test on the //e; with the firmware change they went to zero on both.

The same runs showed `TIMEOUT` and `OUT-OF-SEQ` from frames lost in the firmware's 8-slot
ingress ring, which also takes every multicast frame on the LAN. With a 32-slot ring that
keeps half for unicast, the losses stopped (`net` on the card's telnet console shows the ring
counters).

Lost frames are not errors of the card by themselves (WiFi drops frames), but a rate that
changes with the gateware does mean something; `B` at 7 with `P` at 1100 fills the receive
ring almost completely and is the hardest case for it.

## Protocol

UDP, the Apple II from port 41717 (`$A2F5`). Every datagram starts with a 12-byte header,
multi-byte fields little-endian:

| Offset | Field |
|---|---|
| 0 | `"U2"` |
| 2 | type |
| 3 | `b3`: test mode (1 send, 2 receive) or burst number |
| 4 | 32-bit stream offset (or total) |
| 8 | 16-bit length |
| 10 | 16-bit `aux` |

| Type | Direction | Use |
|---|---|---|
| `01` START / `81` | A to S / S to A | mode in `b3`, total bytes, payload size, session number in `aux`; echoed |
| `02` DATA | A to S | burst number, offset, length, then the pattern; `aux` bit 0 asks for an ACK |
| `82` ACK | S to A | burst number, next offset the server expects; the Apple II continues from there |
| `03` REQ | A to S | burst number, offset, payload size, `aux` = datagrams wanted |
| `83` DATA | S to A | burst number, offset, length, pattern; `aux` bit 0 marks the last of the burst |
| `04` DONE / `84` RESULT | A to S / S to A | ends the test; the reply carries 24 bytes: ms, KB/s x 10, bytes, bad bytes, first bad offset (32 bits each), expected, got, out-of-sequence count (16 bits) |

Pattern: byte `i` of the data datagram at stream offset `off` is `(i & 255) ^ key(i >> 8)`,
`key(p) = T[T[T[(off0 + p) & 255] ^ off1] ^ off2] ^ off3`, `T[x] = (x * 181 + 67) & 255`, with
`off0`..`off3` the offset's bytes from the low end. Neighbouring bytes always differ, and every
256-byte page of every datagram has another key, so a shifted, repeated or stale byte or
32-bit word shows.

## Files

| File | |
|---|---|
| `u2test.s`, `u2test.cfg` | the program (ca65) and its link layout |
| `mkdisk.py` | writes the ProDOS volume (standard library only) |
| `u2test_boot.po`, `u2test_boot.dsk` | bootable images (ProDOS 2.4.2 + the program) |
| `u2test.po`, `u2test.dsk` | program-only images |
| `build.sh` | assembles and makes the images |
| [`tools/u2test_server.py`](../../tools/u2test_server.py) | the server |
| [`tools/u2test_client.py`](../../tools/u2test_client.py) | a host-side stand-in for the Apple II program: checks the server, measures a path without a card |
| [`sim/u2test/`](../../sim/u2test/run.sh) | the bench (`run.sh`, needs `py65`) |

Notes for whoever changes the program: card accesses go through the `W_LDA`/`W_STA` macros,
which record each operand in a table that `patch_slot` rewrites for the chosen slot. Keep them
absolute: an indexed store's dummy read of the data port would step the W5100 address twice.
The program takes its MAC from what the card preloads in `SHAR`, with the first two bytes
replaced by `02:A2`, so that two cards on one LAN get different DHCP leases and the address is
not the coprocessor's own.
