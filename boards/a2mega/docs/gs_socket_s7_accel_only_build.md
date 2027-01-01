# S7 — the accelerator-only build

Status: on hardware since 2026-11-12 (section 3). The DDR3 build of
section 3b ran on 2026-11-13 and runs the benchmark 12 to 14 times faster
than the machine (section 3c). That run found a defect in the near
memory's empty entry; the build with the fix (m0) is on the card since
18:21 the same day and ran the same benchmark without it (section 3c).
Built since (t0, section 3e): the near memory as lines of sixteen bytes, a
DDR3 read filling a whole line, and every step in the expansion banks two
clks on a hit; three placements at 105 MHz with no violation. **Flashed
2026-11-14 08:53 and run the same morning (section 3f): card memory
verifies with no mismatch, and the benchmark's average is 44.02 MHz where
m0 had 33.34; the sieve and the sort are above 48, the floating point
tests 36 to 38.**
Built since and not on the card (section 3h): a copy of the Mega II's RAM
below `$C000` (banks E0/E1) kept in the DDR3, read in place of the socket
when a request bit asks, switchable at any step. Simulated in full; **at
105 MHz five placements of ten have no violation, which is not closure.**
One clean placement (x0) is on the card since 2026-11-14 15:39 as an
experiment, by Ed's decision: the floating point tests go from 37.81 and
35.76 to 48.14 and 44.51 over ten runs, the average from 44.24 to 47.48;
the switch works while the machine runs.
Built since and not on the card (section 3j): the first-clk write rule
reads the shadow register, so the benchmark's stack and direct page
writes (section 3i) are two clks. Simulated in full; **at 105 MHz two
placements of five have no violation: not closed.** One clean placement
(q1) is on the card since 2026-11-14 19:20 as an experiment, by Ed's
decision: a whole base pass in paced verify shows no mismatch, and the
benchmark's average over ten runs is **50.76 MHz** (x0: 47.48), the
sieve, the sort, Fibonacci and integer math at 52.7 to 52.9; the sum of
its times is 7 % under the AppleSqueezer GS Turbo's published ones.
**Closed since (section 3k): with `Place_Option` 1 and the PHI2 period
counter without its adder, three placements of three at 105 MHz have no
violation (p0, p1, p2). p1 flashed 2026-11-15 and brought up to paced
card memory with the copy, no mismatch, then fast (`1B`): five runs of
the benchmark average 50.75 MHz, q1's figure.** **Since: the firmware
brings it to fast mode by itself (section 3l, on the card), and speed
control is built - paced mode at the machine's pace and the machine's
speed rules (section 3m: simulated, three placements with no violation;
sc1 and its firmware flashed 2026-11-15 15:43; one power-up on the
machine: fast by itself, and a stretch of the boot with the speed
register at normal seen paced by the rules; the a2p25's emulated
Disk II booted and read through them, and the motor rule seen pacing by
itself; a fault of the slot 6 rule seen and the rule changed in the
source, with the repair of a ROM copy that begins under a RDY stall
(simulated; **three placements with no violation, se0 to se2**; se2
flashed 2026-11-16 07:26; **on a power-up that evening the bring-up
stopped on a verify mismatch in bank 01 and left the card on socket
bytes, and Arkanoid locked up in that session: cause not known,
section 3m; **2026-11-21: the lock happens with the accelerator off by
its setting, mode 00, and on p1 built again - it is not of the speed
control work; read with a trace build (section 3n): **not the card's -
slot 4 was set to Your Card for another program's Mockingboard, the ROM
found no mouse firmware, and the game does not test ReadMouse's error;
with slot 4 back on the mouse port it runs (Ed)**; **tv1 - the trace
build with the speed rules' gap closed and the over-held path at its
two clks, three placements with no violation - flashed 2026-11-22
09:01 and loaded (its stamp read from the card); the setting on again
since then, with the machine off; nothing has run on it**); no write, no real drive, no benchmark yet). **Found with it, and not of this build: the copy of E0/E1 has
only what the machine was given since the card began to mirror, and
RAM that nothing has written since power-up reads differently from the
copy than from the machine - about 23,000 bytes on this power-up, and
the Control Panel reads one such line (section 3m, "The cause"). x0,
q1 and p1 have it too. Not fixed.**
**2026-12-30, the full core (`a2mega_138B.gprj`): the accelerator's clock
from 105 to 115 MHz, section 3s.** Three placements with no violation,
one of them run on board #2 (BenchmarkV2 55.44 MHz); merged with main
and placed three times again with no violation. The committed build of
record is of the merge and has not run on a card.

Parents: [`gs_socket_s7_accelerator_scoping.md`](gs_socket_s7_accelerator_scoping.md)
(what the accelerator is) and
[`gs_socket_s7_fast_core_exploration.md`](gs_socket_s7_fast_core_exploration.md)
(§2d: why an accelerator-only card beside an a2p25; "Rung 5": the timing).

## 1. What it is

`a2mega_accel_138B.gprj` builds the a2mega 1.0a3 with the 138B SOM as a CPU
accelerator and nothing else:

- `hdl/twgs/gs_accel.sv`, the accelerator domain as one module: the socket
  PHY, the broker with the near memory and the two-clk step, the `F65C816`
  core with its microcode in block RAM, banks 00/01 and the ROM image in
  block RAM (128 KB each), and `gs_accel_romcopy`, which reads the ROM image
  through the socket.
- The ESP32 connector, for control and telemetry, with everything else it
  serves in the full build tied off.
- The slot side passive: level shifters on as inputs, the data bus never
  turned round, no /IRQ, /INH, /DMA or /RDY, the two daisy chains passed
  through. The one slot line the card can drive is /RESET, through the
  ESP32's reset hold, as in the full build.
- No framebuffer, DisplayPort, slot cards, slot ROM or I/O decode, or OSD.
  The DisplayPort balls are not ports of this top; they take the
  bitstream's unused-pin default (input with pull-up), as in the DP test
  builds. The DDR3 was left out the same way until section 3b, which gives
  it to the accelerator.

Clocks: the 50 MHz crystal; `clk_logic` (the board PLL's 54 MHz) for the
connector; `clk_gs` for the accelerator, from `gowin_gs_pll`, **the S6 socket
PLL, unchanged: 110 MHz**, so the core steps at **55 MHz**. (With the DDR3,
section 3b, the build went to 105 MHz and 52.5 MHz steps, from
`gowin_acc_pll`. The accelerator in the full core, `a2mega_138B.gprj`, is
at 115 MHz and 57.5 MHz steps since 2026-12-30: section 3s.)

> The decision recorded on 2026-11-12 was "108 MHz", made on the statement
> that S6's PHY had run on hardware at 108 MHz. It ran on this PLL, which is
> 110 MHz (50 MHz × 22 / 10; `hdl/a2mega_138b.sdc` constrains it at
> 9.091 ns); "108" is the nominal figure in the PHY's comments and the clock
> of the simulation bench. The build keeps the hardware-proven PLL and PHY
> rather than introduce a new PLL recipe for 2 %. Say so if a true 108 MHz
> is wanted; the same design closes there as well (probe `_n8`).

## 2. Control and telemetry

Through the connector's GS window, with the firmware the S6 build already
has (`gs`, `gs set <idx> <val>`, `gs trace` on telnet). Nothing in the
firmware was changed for this build.

| window register | S6 meaning | here |
|---|---|---|
| 0 CTRL | arm, sweep, listen, trace bits, clear | bit 0 arm, bit 2 listen, bit 7 clear, as S6 (the firmware's auto-arm drives it); the other bits do nothing |
| 2 | address-delay sweep | the same |
| 3 | data-hold sweep tap | nothing |
| 29 | trace trigger address, low | the accelerator's requests (below) |
| 30 | … high | nothing |
| 31 | … bank | **must hold `A5`**, or register 29 is ignored |

Requests in register 29:

| bit | name | effect |
|---|---|---|
| 0 | FAST | local steps at half of `clk_gs`: 55 MHz in this section's build, 52.5 from section 3b, 57.5 since 2026-12-30 (section 3s). Needs CARDMEM. |
| 1 | CARDMEM | the card's memory is the memory of record. In native mode its byte goes to the core and is compared with the socket's (the verify count). |
| 2 | CXROM | internal `$C100–$CFFF` firmware served from the image. Taken when the core is in reset or held (so: at /RES, or set it with COPY). |
| 3 | COPY | 0 → 1: read the ROM image through the socket. The core is held between two steps for about 46 ms. |
| 4 | SLOW | (section 3h; not in the build on the card) reads of the Mega II's RAM below `$C000` in banks E0/E1 come from the card's copy. Needs CARDMEM. May change at any step. |
| 5 | RULES | (section 3m; in the builds on the card since sc1) fast mode gives way to the machine's pace where the speed rules say so. May change at any step. |

Bits 0–2 take effect only once an image has been copied since power-up.
**With register 29 at 00, or without the key, the card is S6 on the new
core: every step a socket cycle, every byte from the socket.** That is the
state after power-up, and after `gs trig` (which writes `FF FF FF` to
29–31: no key).

Telemetry is the S6 window with two fields carrying something else:

| field in `gs` | here |
|---|---|
| status, cycles, stalls, BE-low, PHI2 period and high time, last address | the same |
| hold mismatches | verify count |
| hold samples | `{mode, 5A}`; mode: bit 7 ROM image valid, 6 copy busy, 5 core held, 4 fast, 3 card memory, 2 cxrom, 1 E0/E1 reads from the copy (section 3h), 0 the machine's ROM read as a ROM 3's (section 3p) |

`gs trace` prints 64 lines; here line *n* is telemetry word *n* (read
`bank:addr data` as one 32-bit number): 0 core steps, 1 socket cycles for
the core, 2 posted writes, 3 clks waited for the write buffer, 4 local
reads in place, 5 local reads that waited, 6 `{verify count, 00, mode}`,
7 address of the last verify mismatch, 8 `{copies, the byte read at FF/FB59
(section 3p; 00 before 2026-12-26), sum of the image's bytes mod 65536}`, 9 `{shadow, CYAREG, SLTROMSEL, STATEREG}`, 10 the other
switches, 11 PHY bus cycles, 12 `{the clk rate in 10 kHz units (section 3s;
0000 before 2026-12-30), 0, EXP_DDR, queue overflowed, memory ready,
EXP_BANKS}` (`2CEC057E` on a good start at 115 MHz); with section 3h's build 13 `{E0/E1 verify
count, 00, 0000, built with the copy, the copy whole, SLOW requested, SLOW
in effect}` and 14 the address of the last E0/E1 mismatch. LEDs (active low): heartbeat, socket ours,
core running, fast.

## 3. A bring-up ladder (proposal)

Each step is observable before the next is taken. All four steps were run
once on 2026-11-12 (below), without video and with the machine idling.

1. **S6 equivalence.** Power up beside the a2p25; let the firmware arm as
   it does for S6; register 29 untouched. The machine should behave exactly
   as with the S6 bitstream. This is already new on hardware: the
   `F65C816` core, the broker's native mode and the 110 MHz core clock
   domain (S6's core ran on PHI2).
2. **Key and copy.** `gs set 31 0xA5`, `gs set 29 0x08`. Mode shows copy
   busy, then ROM image valid; word 8 gives the image's byte sum, to be
   compared with the sum of a dump of that machine's ROM. The machine
   pauses for about 46 ms.
3. **Card memory, native.** `gs set 29 0x0A`. The core now takes the card's
   bytes; the verify count must stay 0. A count that moves gives the
   address in word 7.
4. **Fast.** `gs set 29 0x0B`. LED 3 on; words 0 and 1 show steps running
   ahead of socket cycles.

Things to know before step 3:

- Banks 00/01 on the card hold what the core has **written since the
  socket was armed**. Anything else differs from the machine's RAM: RAM
  written before a re-arm without a power cycle, RAM written by slot DMA.
  Step 3 is where that shows.
- /RES during a copy cuts it short (image not valid; copy again). A warm
  reset keeps a valid image and the card's RAM.
- The step that was held and every byte in the near memory are not trusted
  after a copy: the near memory is emptied before the core goes on.

### First hardware run, 2026-11-12

ROM 01 IIgs, the card alone (no a2p25: no video, no boot device), slot
powered, firmware of Sep 13 2026 arming as for S6 (mode 4). Bitstream sha256
`48c06bbc…c8c04baa`, source 857d136c, flashed over USB with read-back verify.
Read over telnet with `gs`, `gs events` and `gs trace`.

| step | what was done | result |
|---|---|---|
| 1 | power-on, register 29 untouched | startup beep, then the ROM's no-device beep. Signature `5A`, mode 00. The core ran the ROM to the "No device connected!" screen and sat in its sliding-apple loop (FF:A55E–A5AA, polling `$C019`); 280 M steps, one socket cycle each, 0 stalls. Event log: release, arm 36 ms later, no /RESET fall afterwards |
| 2 | `gs set 31 0xA5`, `gs set 29 0x08` | mode 80, 1 copy, image sum `7EE8` = the sum of a ROM 01 image; the machine carried on |
| 3 | `gs set 29 0x0A` | mode 88; verify count 0 after 76 M cycles |
| 4 | `gs set 29 0x0B` | mode 98; rates over 12.7 s of wall clock: 3.566 M steps/s, 0.510 M socket cycles/s for the core, 1.020 M PHY cycles/s, 2.55 M local read hits/s, 0 misses, 119 posted writes/s (the loop's two text-screen writes per frame); 0 stalls; the core stayed in the same loop |

What this does and does not show:

- The loop is bound by the bus, not by the core: each pass reads `$C019`,
  a slow soft switch, so it runs 7 steps per socket cycle and one socket
  read per two Mega II cycles (a native pass takes four). It is no measure
  of the 55 MHz step rate: the longest local run in it is six steps.
- Fast mode has no byte-for-byte check, and there was no video. The
  evidence that the core stayed right is that it stayed in the loop, with
  the expected two forwarded writes per frame.
- Nothing but the idle loop has run: no program, no disk, no interrupts
  beyond what the ROM enables at that screen, no reset while fast.
- The telemetry words are read a byte at a time and are not latched: a
  word can be off by `0x100` or `0x10000` when a carry lands mid-read. Read
  twice before trusting a difference.

### With the a2p25 in slot 3, the same day

The same card and bitstream, an a2p25 in slot 3 for video and storage (a
USB stick on its hub), Marble Madness booting from the stick.

| step | result |
|---|---|
| power-on, two cards holding /RESET | the a2mega let go at 450 ms, the a2p25 held the line until 8.49 s (waiting for its stick), the firmware armed 26 ms after the rise; no /RESET fall afterwards. The game boots and plays on the new core: 2.07 M steps/s, one socket cycle each, 0 stalls |
| `gs set 29 0x08` with the game running | 1 copy, sum `7EE8` again |
| `gs set 29 0x0A` | verify count 0 after 95 M cycles, about 3.3 M bytes served by the card and compared |
| `gs set 29 0x0B` | the game keeps playing, with no artifacts and its music at tempo, but **slower**: 1.449 M steps/s against 2.077 M native. 1.184 M socket cycles/s for the core in 2.367 M PHY cycles/s: one idle cycle behind every cycle of the core |

Two things this showed:

- **The game runs from banks 02 and 03.** The card holds banks 00/01 and
  the ROM; expansion RAM on the card is S7d. Only about 3 % of the game's
  cycles are reads the card can serve, so fast mode has little to give it.
  Speed shows on software that lives in banks 00/01: eight-bit programs.
- **A defect: in fast mode a socket step behind a socket step waited a
  whole PHI2 cycle behind an idle one.** The sequencer decides a fast-mode
  step in its third clk; the PHY issues in the second. Fixed in the source
  after this run (scoping doc §10.5); the card still carries the build
  without the fix (aoz). The idle loop's "one socket read per two Mega II
  cycles" above is a different thing and stands: there the core runs six
  local steps between two reads, and an idle cycle is already on the bus
  when the next read is known.

A benchmark, the same evening, the same build (aoz, without the fix): a
TML Pascal program that times six tests at the machine's speed, waits for
the speed to be changed, and times them again. Times in 60ths of a second;
fast mode was switched on at its prompt (copy, card memory with a verify
count of 0, then fast).

| test | base | fast mode | ratio |
|---|---|---|---|
| 10 iterations of the sieve | 413 | 437 | 0.95 |
| selection sort of 500 strings | 1159 | 1060 | 1.09 |
| 100 iterations of a floating-point test | 475 | 49 | 9.7 |
| 15,000 Gamm units (floating-point mix) | 1545 | 314 | 4.9 |
| 10 iterations of Fibonacci calls | 2021 | 1794 | 1.13 |
| 5,000 iterations of integer math | 1564 | 1083 | 1.44 |

The program rates the floating-point test at 26 MHz and the Gamm mix at
13 MHz against a base it takes as about 2.5 MHz; its average is 8.5 MHz.
The split is the memory map again. The floating-point work is done by
SANE in the ROM, on a stack and direct page in bank 00: all the card's.
The sieve, the sort and the calls are the program's own code and data in
expansion RAM: every step a socket cycle, and with this build's defect a
socket step behind a socket step waits a cycle, so the sieve came out
slower than base.

**The same benchmark on fx2, the build with the fix** (flashed 19:38 the
same evening; the same machine, cards and firmware; the base pass run
again and within one tick of the first on every test):

| test | base | aoz, fast | fx2, fast | fx2 ratio | the program's MHz |
|---|---|---|---|---|---|
| 10 iterations of the sieve | 413 | 437 | 322 | 1.28 | 3.24 |
| selection sort of 500 strings | 1159 | 1060 | 805 | 1.44 | 3.63 |
| 100 iterations of a floating-point test | 476 | 49 | 41 | 11.6 | 31.35 |
| 15,000 Gamm units | 1546 | 314 | 253 | 6.1 | 16.25 |
| 10 iterations of Fibonacci calls | 2020 | 1794 | 1417 | 1.43 | 3.59 |
| 5,000 iterations of integer math | 1564 | 1083 | 863 | 1.81 | 4.57 |

The program's average went from 8.49 to 10.44 MHz. Every test is faster
than on aoz, by 1.20 to 1.36, and none is below base. At the program's
prompt the core takes 0.844 M socket cycles a second of the same 1.86 M
(aoz: 0.668 M), and steps 12.4 M times a second (aoz: 9.7 M). The build
ran the boot, the ROM copy (sum `7EE8`) and card memory (verify count 0)
as aoz did.

After fast mode has run, register 29 must not go back to 00 without a
reset: the machine's copy of banks 00/01 is stale by design. `0x0A` is the
way back to PHI2 pacing, and its verify count then means nothing.

## 3a. Banks 02/03 in block RAM (2026-11-12, not flashed)

`gs_accel` has a parameter `EXP_BANKS`, 0 or 2, and the board top sets 2:
expansion banks 02 and 03 in block RAM, beside banks 00/01 and on the same
terms. They follow every write of the core from the moment the socket is
armed; with card memory on they are the memory of record, and in native
mode each byte they give the core is compared with the socket's (the same
verify count). A stopgap for S7d's DDR3: 64 more blocks, 243 of 340.

- **Two banks, not four**, because the near memory's tag (`NEAR_KW = 4`:
  A14–A17) reaches bank 03 and no further. Four would want a wider tag
  and a new floorplan for the near blocks.
- **The machine must have banks 02/03 itself** (a memory card in a ROM 01
  machine). The card does not add memory the machine lacks.
- **A step in banks 02/03 is three or four clks, not two**: the first-clk
  cheap view covers banks 00/01 and the ROM only, so these steps are
  decided from the full decode. About 27 to 37 MHz against 55.
- Telemetry word 12 is `EXP_BANKS` (2 on this build, 0 on aoz and fx2).

**The far memories now have two clks in each direction.** The first build
with the 64 extra blocks failed 44 paths by up to 0.482 ns, everywhere:
the banks and the ROM image are 192 blocks all over the die, and three of
their paths were still single-clk, pulling the broker and the core apart.

| path | before | now |
|---|---|---|
| read data, blocks → the broker's `alt_q` | one clk | two: the broker waits a clk longer on a far read (`FAR_CLKS = 2`) and does not look at the data in the clk after its launch |
| RAM write, the broker's registers → blocks | one clk | through one more register per data bit in `gs_accel`: the write lands a clk later |
| read and write enables | one register to every block | a copy per data bit (`RA_COPIES = 8`) |

A step served by the near memory is unchanged. The late write is safe
because the broker cannot launch a far read until three clks and more
after it makes a write; the bench stops any run in which a read is
launched within two. In simulation the far data reads wrong in the clk it
is not yet valid, in the bench's model and in `gs_accel`, so a broker that
looked early would show. Cost: 60,000 steps of the test program take
9.455 ms against 9.444.

Verification: the suite is 102 runs, 14 of them with `gs_accel` holding two
banks and compared pin for pin with the bench's design in every clk
(native, paced, fast, toggling, with internal slot firmware, warm resets, a
machine with six expansion banks behind it, dense RDY stalls, and a ROM 01
boot): 247,013,471 clks; over all 49 runs with the module beside the
design, 535,896,565 clks. The test program runs code from bank 02 and, because
everything it wrote there stayed in the near memory, pushes those entries
out and reads the bytes back from the expansion blocks themselves, onto
the socket. Six mutations of the new logic, all detected (three were not
until that test existed). A bench fault found on the way: the final
comparison of the card's RAM could be taken in the clk the last step's
write was landing.

Timing, three placements of the committed source:

| build | failing | worst slack |
|---|---|---|
| fe1 (the far paths as they were) | 44 | −0.482 |
| **fe2, the committed source** | **0** | **+0.007** |
| fep1 (a telemetry constant changed) | 0 | +0.003 |
| fep2 (changed again) | 0 | +0.012 |

In fe2 the far data has 8.96 ns of slack on its two-clk path; the step
paths are where they were (core → core +0.21, near memory → core +0.08).
Size: 6,764 logic cells, 3,468 FF, 243 block RAMs. Build stamp
`20261112202241`, bitstream sha256 `6761a20a0f4d85f3…974a5dfb27`.

**On hardware** (flashed 21:10 the same evening; telemetry word 12 reads 2;
ROM copy sum `7EE8`; card memory at PHI2 pace for 17 s, about 24 M bytes
served and compared, verify count 0; then fast). The same benchmark:

| test | base | fx2, fast | fe2, fast | fe2 ratio | the program's MHz |
|---|---|---|---|---|---|
| 10 iterations of the sieve | 413 | 322 | 318 | 1.30 | 3.28 |
| selection sort of 500 strings | 1159 | 805 | 795 | 1.46 | 3.68 |
| 100 iterations of a floating-point test | 476 | 41 | 38 | 12.5 | 33.83 |
| 15,000 Gamm units | 1546 | 253 | 240 | 6.4 | 17.14 |
| 10 iterations of Fibonacci calls | 2020 | 1417 | 1401 | 1.44 | 3.64 |
| 5,000 iterations of integer math | 1564 | 863 | 853 | 1.83 | 4.63 |

The program's average went from 10.44 to 11.03 MHz: one to seven percent
per test. The two banks work (nothing wrong in 24 M compared bytes, a
clean run), and they are not where this program lives: with the program
waiting at its prompt the socket shows accesses to bank 04, twice in some
fifty samples, and none above it. Where a program is loaded on this
machine was the thing not known, and two banks do not reach it. Not
sampled while a test was running.

## 3b. Expansion memory on the DDR3, at 105 MHz (2026-11-13)

The benchmark of section 3a runs from bank 04: sampled at PHI2 pace (every
step on the socket), 70 % of the steps of its sieve, sort, call and integer
tests are in bank 04 and 30 % in bank 00; four of 1,062 samples are in bank
7F. Two banks of block RAM stop one short. This build puts every expansion
bank, 02 to 7F, in the board's DDR3 - S7d as the scoping doc has it.

**What is in the build.** The full build's DDR3: its PLL block
(`board_plls`, the clock chain calibration was proven with), its reset
sequencer and calibration watchdog, `DDR3_Memory_Interface_Top`,
`ddr3_ports` and `ddr3_port_cdc`, with the accelerator as the only client
(port 1 is tied off). In the accelerator's clock: `gs_accel_exp`, one queue
of writes and reads in program order, and in the top a byte-to-word
adapter (the arbiter's words are 32 bits; a read's byte lane is kept until
its word comes back). `gs_accel` is built with `EXP_DDR = 1`,
`EXP_BANKS = 126`, `NEAR_KW = 9`.

**The near memory tags every bank.** Its entry is the byte, the tag as it
was (two bits that say ROM and "A12 moved", and A14–A17), and A18–A22. The
first fourteen bits are read with the core's next address, in the same
fourteen blocks as every build before this one, and they are all the
first-clk decision needs. RAM above bank 03 is marked in the two bits that
were {ROM, A12 moved}: both set, a pair nothing else uses (ROM is {1, 0},
and nothing moves A12 above bank 03). A step of the cheap view is never in
those banks, so its entry matches exactly when the old fourteen bits match.
The five high address bits are in five blocks of their own, read a clk
later at the step's address - a register - and written a clk after the
rest of the entry; only the registered full compare uses them, and it has
the time. A first version spent a fifteenth bit ("an address bit above A17
is set") in the first-clk compare; this one costs that compare nothing.

**Waiting for the memory.** A near miss in an expansion bank queues a read
and waits for it: a fast step in place (the broker's count stands while
`lm_rwait_i`), about 25 clks in the bench's model. A PHI2-paced step cannot
stand still, so its socket cycle is not taken as complete until the byte is
there; the cycle - a read of RAM - is issued again meanwhile. It may not
take the socket's byte instead: after fast mode the machine's copy is
stale (a first version did, and a toggling run stopped at once). Writes go
into the same queue; when it is within six entries of full every fast step
that could write there waits at its strobe.

**Granted only when it is safe.** Card memory needs the DDR3 calibrated and
a queue that has never overflowed, as well as a ROM image. If the DDR3
does not come up, the card is S6 on the new core and stays so. Telemetry
word 12 is `{EXP_DDR, queue overflowed, memory ready, EXP_BANKS}`: `057E`
on a good start. (Since 2026-12-30 its upper half is the clk rate, section
3s: `2CEC057E`; the firmware's own checks read the lower half.) The DDR3's sequencer state and retry count are in the
firmware's debug registers, as in the full build.

**The card's copy is what the core wrote since the socket was armed**, as
for banks 00/01. The DDR3 does not start at zero. In PHI2-paced card-memory
mode every byte the near memory gives is compared with the socket's, and
so is every byte fetched from the DDR3 (the verify count).

**A defect found on the way, never built into a bitstream that ran.** When
the queue was nearly full the broker held a fast step at its strobe. A
step whose socket request had been raised ahead (the early request of
section 3) was held too, its socket cycle completed with the step still
undecided, and the cycle would have been issued twice. The bench did not
fill the queue often enough to show it. It does now: `+wbforce` forces
"nearly full" in long bursts, and a check stops the run if a step's socket
cycle completes before the step is decided. Six of six such runs failed
before the fix and pass after it: a step whose request is already at the
socket is not held by the queue.

**Verification (simulation).** The broker suite, 140 of 140 runs;
the decode sweep (981,101,952 vectors), the replica benches and both
socket benches pass on the same source. The bench's
memory answers reads 8 to 39 clks late and is not always ready
(`gs_exp_mem_sim`; `+xlat`, `+xgap` make it slower than the core writes);
both the bench's design and `gs_accel` beside it have one, and the pins
are compared in every clk. New in the test program: banks 04 and 08
against bank 00 at one near-memory index; a 96-byte block move into bank
02; a reset dropped on a step that is waiting for its byte (`+resetx`).
Seven mutations of the new logic: six detected (the marking of high banks
among them); the seventh (a byte that comes back to a step a reset removed
is not dropped) changes nothing at any latency the DDR3 could have - the
byte is back before the reset is over - and stays as a safeguard. The S6
pin comparison is off in PHI2-paced runs of this configuration: a cycle
issued again is not S6. Nine runs are at 105 MHz (`b105_2s`).

**Timing: 110 MHz did not hold, 105 MHz does.** The rule is three
placements of one source with no failing path, against a clock uncertainty
of 0.5 ns (so "+0.03" below is 0.53 ns of real margin, and a small negative
number is a path that works with less than the margin asked for). Seven
rounds of the source:

| round | what changed | failing paths (worst slack, ns) in each placement |
|---|---|---|
| 1 | first build | 560 (−2.529) |
| 2 | the queue's "nearly full" and "waiting" as registers | 0 (+0.019), 97 (−0.281), 20 (−0.092) |
| 3 | the queue registered at both ends; high tag bits written a clk late | 0 (+0.018), 0 (+0.028), 88 (−0.986) |
| 4 | the {1, 1} marking in place of a fifteenth tag bit | 43 (−0.391), 26 (−0.152), 98 (−0.753) |
| 5 | the PHY's enable as a register; the queue in one block RAM | 11 (−0.031); the others not built |
| 6 | one write-enable register for the far memories; dead register copies removed | 80 (−0.513), 8 (−0.131), 0 (+0.038) |
| 7, 110 MHz | the defect's fix; cycle completion from registers a clk ahead | 140 (−1.788), 138 (−1.497), 1 (−0.075) |
| **7, 105 MHz** | **the same source, `ACC_CLK_105`** | **0 (+0.029), 0 (+0.037), 0 (+0.028)** |

At 110 MHz the same source lands anywhere from one path 0.075 ns short of
the margin to 140 paths 1.8 ns short, by placement. The DDR3's controller
sits on the left edge of the device and the socket on the bottom and lower
right; the accelerator is pulled between them, and its paths are mostly
wire (5 to 7 ns of 8.5). The failing families differ from placement to
placement (the core's two-clk loop through the near memory, the far
memories' write side, the PHY's enable to the broker), which is the sign
of a design at the edge and not of one bad path. So the build as committed
runs the accelerator at **105 MHz: 52.5 MHz steps**, from a second PLL
recipe (`gowin_acc_pll`, 50 MHz × 21 / 10), selected by `ACC_CLK_105` in
`accel_only_defines.v`; `gen_sdc.py` reads the same line for the period.
Comment the line out and regenerate the constraints for 110 MHz. The
block-RAM build of section 3a (on the card today) closed at 110 MHz and
is unchanged by this.

Changes made for timing that are in every build from now on, each exact
and checked in simulation where it is a register standing for a function:
the PHY's `enabled` is a register (asserted equal to the old function in
every clk); the ROM copy's two terminal comparisons are registered flags;
the broker's cycle-completion conditions are registered a clk ahead of the
PHI2 fall event (asserted equal at every fall event); the far memories'
write enables come from one register; the queue is one block RAM (this
device has no distributed RAM, so a small memory is otherwise built from
registers).

Size: 11,131 logic cells, 11,416 FF, 192 of 340 block RAMs (the two banks
of section 3a are gone; the near memory is 14 + 5 blocks; the queue is
one). Build k0: stamp `20261113103322`, bitstream sha256
`4aad21337ff394c4…b620fb41072f`.

**Not known, not done.** Whether the DDR3 calibrates in this build on the
card: nothing but the full build has run it. The socket PHY has run on
hardware only at 110 MHz; at 105 MHz its points are the same counts of a
clk 4.8 % longer (in simulation at 100, 105, 108 and 110 MHz). The round trip's real length.
What a program's working set does to a 16K-entry cache of single bytes when
a miss costs 25 clks and brings one byte (the arbiter returns a 32-bit
word, of which three bytes are dropped). Not run on hardware. (It has
been since: section 3c.)

## 3c. The DDR3 build on hardware: a crash, its cause, the benchmark (2026-11-13)

k0 was flashed at 14:14 with the IIgs off (first attempt, verified) and
the card power-cycled. ROM 01 machine, the a2p25 beside it, as section 3.

**What worked at once.** Telemetry word 12 reads `057E`: the DDR3
calibrated, the queue never overflowed, 126 banks. The socket PHY at
105 MHz: armed 22 ms after the slot's /RESET rose, no stall. Key and copy:
one copy, sum `7EE8`.

**The first switch to card memory crashed the machine.** GS/OS was up and
the benchmark at its prompt. Register 29 = `0x0A` (card memory at PHI2
pace, verify on): inside two seconds the verify count was at its ceiling
(65,535), the core was executing in bank 67, the keyboard dead. Back to
`0x08` (socket bytes; fast mode had not run) and a reset.

**What the monitor cleared.** From the IIgs monitor, with card memory on
for the reads: a 64K fill of bank 02 and its dump; single bytes in every
lane of the DDR3's word in banks 02, 04 and 08; a bank of `EA` executed
end to end (65,535 steps) and a bank of `AD` (21,845 instructions) in bank
04. Nothing wrong. Then GS/OS again with the benchmark at its prompt, in
card memory at PHI2 pace: eleven short pulses, then 7 s, 30 s and 240 s
without a mismatch. So the DDR3, the queue, the byte lanes and the tagging
of the high banks are good on hardware, and the crash did not come back.

**The cause: an entry that held nothing carried the tag of RAM at
7F/C000-FFFF.** An empty near-memory entry was marked by a tag of all
ones. That was no byte's tag while the tag held A14-A17: RAM has a zero in
the first of its two leading bits, ROM in the second. Section 3b marks RAM
above bank 03 with both set, and all ones became a real tag: {1, 1} and
A14-A22 all ones is the top 16K of bank 7F. The entries are empty at
power-up (the block RAM's zeros, stored inverted) and after a ROM copy,
which empties all 16,384. A read of 7F/C000-FFFF then found its index
empty and took the empty entry's byte for the memory's. GS/OS keeps code
and data at the top of the last bank (the socket showed `7F/C363` in use),
so the first card-memory run after the copy went wrong at once. The
monitor's fills had rewritten every one of the 16,384 indices with real
entries, which is why nothing failed afterwards: the fault needs an entry
that is still empty.

The bench did not have it. Its expansion memory stopped at 16 banks, its
runs used 8, and an empty entry's byte was 00, the same as memory nothing
had written.

**The fix.** The empty entry has a tag of its own (`NM_EMPTY` in
`gs_accel_broker`): with the split tag, {1, 1} and A18-A22 all zero, a
combination no byte has, because {1, 1} is only ever written for RAM with
one of those bits set. (Without the split tag it stays all ones.) The
broker writes it on a flush and for a byte the tag cannot name. In
`gs_accel` the five high address bits are now stored as they are and the
fourteen others inverted as before, so a block RAM's power-up zeros read
as exactly that tag. No logic is added; the first-clk compare is as it
was.

In the bench: the expansion memory reaches bank 7F (`EXP_MAX = 126`); an
empty entry's byte is `EE`; one byte of bank 7F holds `D9` in every memory
model before anything runs. The test program has T24: it reads that byte
(nothing has written it), writes and reads 7F/E100 against bank 00's
6100 at the same index, and reads both again on every pass of its loop,
so a ROM copy in the middle of the run (`+recopy`) empties the near memory
under them. Two builds have all 126 banks at 105 MHz (`b105_2t`, and
`b105_2k` with the ROM image empty for `+mode=copy`), `gs_accel` beside
the design in both. And in every simulation build the broker checks at
elaboration that the empty tag is no RAM page's and no ROM page's, for the
parameters it is built with.

Before the fix, on those builds: PHI2-paced, fast and toggling runs fail
at the read of the unwritten byte (the broker delivers the empty entry's
`EE`), and the copy-again run fails at 7F/E100 in the first loop pass
after the second copy ("the broker delivered 00, the ideal machine holds
7e") - the crash of this section. With the broker fixed and `gs_accel`'s storage left as it
was, the pin comparison fails (`gs_accel` answers 00 out of an entry its
block RAM powered up with). With the fix, the broker suite passes 152 of
152 runs (the 140 of section 3b, eight of T24's on the two new builds, and
a ROM 01 boot with 126 banks in native, paced, fast and copy mode: the
step hash `6012b76169ecc820` and the 128,393-write stream of every other
boot). The decode sweep (981,101,952 vectors), the replica benches and
both socket benches pass.

**The benchmark on k0** (the bitstream with the defect, after the
monitor's fills, so with no empty entry left; fast mode on at 15:10:41).
The program was run twice, both passes in fast mode. 60ths of a second;
"machine" is the base pass of section 3, "fe2" the block-RAM build of
section 3a:

| test | machine | fe2, fast | k0, first pass | k0, second pass | against the machine | against fe2 | the program's MHz |
|---|---|---|---|---|---|---|---|
| 10 iterations of the sieve | 413 | 318 | 33 | 33 | 12.5 | 9.6 | 31.59 |
| selection sort of 500 strings | 1159 | 795 | 88 | 88 | 13.2 | 9.0 | 33.22 |
| 100 iterations of a floating-point test | 476 | 38 | 35 | 35 | 13.6 | 1.09 | 36.73 |
| 15,000 Gamm units | 1546 | 240 | 130 | 130 | 11.9 | 1.85 | 31.63 |
| 10 iterations of Fibonacci calls | 2020 | 1401 | 158 | 158 | 12.8 | 8.9 | 32.24 |
| 5,000 iterations of integer math | 1564 | 853 | 115 | 114 | 13.6 | 7.4 | 34.61 |

The program's average is 33.34 MHz (fe2: 11.03). The four tests that run
the program's own code in bank 04 are nine times faster than on fe2, which
took every one of those steps from the socket; they are now within ten
percent of the floating-point test, whose work is in the ROM and bank 00
and was the card's already. One tick is three percent of the short tests.
At the program's prompt the core steps 15.4 M times a second and takes
0.45 M socket cycles a second of the machine's 1.68 M; 9.5 M reads a
second are answered by the near memory and 0.5 M are not. The queue in
front of the DDR3 did not overflow (word 12 still `057E`).

**The fixed source, built.** Three placements at 105 MHz, no setup or hold
violation in any (worst slack +0.024, +0.002 and +0.018 ns; the tool
stops when the constraint is met). Size as k0 (11,050 logic cells, 11,416
FF, 192 block RAMs). Build m0: stamp `20261113175022`,
bitstream sha256 `aaa7ca899b7fcd5a…bdfa95db0a7fa73711`. (On k0 a ROM
copy or a power cycle leaves empty entries again; a 64K fill from the
monitor after the copy and before card memory goes on,
`00<02/0000.FFFFZ`, rewrites every index - the card follows every write -
and is what the run above rested on.)

**The fixed build on hardware** (m0 flashed 18:17 to 18:21 with the IIgs
off, first attempt, verified; the card power-cycled). Word 12 `057E`, no
stall, copy sum `7EE8`. Then the step that crashed k0, with nothing
written from the monitor: GS/OS up, the benchmark at its first prompt,
card memory at PHI2 pace straight after the copy for 5 s and for 60 s -
verify count 0, no mismatch address. The benchmark's base pass was run on
socket bytes (register 29 = `0x08`), so it is the machine's; at the
program's prompt for the speed, card memory for 20 s more (verify count
still 0) and fast mode at 18:34:35:

| test | base | m0, fast | ratio | the program's MHz |
|---|---|---|---|---|
| 10 iterations of the sieve | 413 | 33 | 12.5 | 31.59 |
| selection sort of 500 strings | 1159 | 88 | 13.2 | 33.22 |
| 100 iterations of a floating-point test | 476 | 35 | 13.6 | 36.73 |
| 15,000 Gamm units | 1546 | 130 | 11.9 | 31.63 |
| 10 iterations of Fibonacci calls | 2020 | 158 | 12.8 | 32.24 |
| 5,000 iterations of integer math | 1564 | 114 | 13.7 | 34.61 |

The program's average is 33.34 MHz, and every time is k0's: the fix adds
no logic and costs nothing. The base pass is the base pass of section 3
to the tick. Rates at the prompt as on k0 (15.4 M steps a second, 0.45 M
socket cycles). The build has no stamp that can be read over telnet: that
m0 is what runs rests on the verified flash, the power cycle (the verify
count, which only a reconfiguration clears, was back at 0) and the step
that no longer fails. No access to bank 7F was among the socket samples
taken during the 65 s, so the bench (T24) and the benchmark are the
evidence for that RAM, not those seconds alone.

Entered as 52.5 MHz, the program expects the sieve in 19.9 ticks and gets
33; its average of 33.34 MHz is 64 % of the step rate. What the rest is
spent on (socket cycles, near misses that bring one byte from the DDR3)
is not measured yet.

**Not known, not done.** A run longer than
the benchmark. The round trip's real length, and what a larger working
set does to the 16K entries. The DDR3's power-on self-test writes sixteen
bytes of its pattern at 40/0000 before the card is armed; nothing reads
them back before writing, as far as is known, and they are still there.

## 3d. Where the step rate goes (2026-11-13, m0 on the card)

The benchmark's 33 MHz against 52.5 MHz steps, measured: the card's
counters (telemetry words 0 to 5 and 11) logged over the console 2.4 times
a second while the program ran ten rounds twice, both passes in fast mode
(20 rounds, 567 samples inside the run). The tests show as plateaus; the
two shortest (sieve, 0.55 s; floating point, 0.58 s) are a sample or two
each and the sieve is not resolved.

| test | steps, M/s | the program's MHz | socket cycles, M/s | reads not in the near memory, M/s | clks per step |
|---|---|---|---|---|---|
| selection sort | 32.7 | 33.22 | 0.008 | 0.007 | 3.21 |
| Fibonacci calls | 31.8 | 32.24 | 0.008 | 0.003 | 3.30 |
| integer math | 33.9 | 34.61 | 0.008 | 0.002 | 3.09 |
| floating point (10 samples) | 35.4 | 36.73 | 0.204 | 0.376 | 2.97 |
| Gamm units | 31.1 | 31.63 | 0.193 | 0.579 | 3.38 |
| at the program's prompt | 15.4 | | 0.453 | 0.498 | 6.83 |

**The program's MHz is the step rate**, test for test, within four
percent. To pass 48 on this program the core has to step 48 M times a
second while it runs.

**In the three tests that only compute, the loss is one thing: a step in
banks 04 to 7F takes four clks, not two.** They take 8,000 socket cycles a
second (about one percent of the time) and miss the near memory a few
thousand times a second, and still average 3.1 to 3.3 clks a step. The
bench says why (`---- step lengths`, new in `tb_gs_broker`, with code and
data in bank 04 called from the test program's loop): a read or a write in
banks 04-7F that hits the near memory completes in exactly 4 clks, every
time, where a step of the cheap view completes in 2. Section 3b chose
that: the five high tag bits are read a clk after the rest and only the
registered compare sees them, so no step in those banks is the cheap
view's. With 2 clks for a step elsewhere and 4 there, 3.1 to 3.3 clks a
step is 55 to 65 % of the steps in bank 04 and above - the program's code
and data (section 3b sampled 70 % of its steps in bank 04). Of the time:
62 % is the two clks every step has, 37 % the two more on steps in the
high banks, 1 % socket cycles.

**In the two floating-point tests** 41 % (Gamm) and 33 % of the time is
not a two-clk step: 0.2 M socket cycles a second and 0.4 to 0.6 M reads a
second that are not in the near memory. The counters cannot split the two
(no counter of clks, only of events; a fit over the two tests gives about
80 clks for a socket cycle and 50 for a miss, from ten samples of one of
them). What the socket cycles are is not known; a toolbox call goes
through bank E1, the machine's, and that is the first guess.

**At the prompt** the program polls the keyboard: 0.45 M socket cycles a
second, each a cycle at the machine's slow rate.

**What follows.** A two-clk step for a near-memory hit in banks 04-7F
would take the three computing tests from 3.2 to about 2.05 clks a step:
some 51 M steps a second, 51 on the program's scale. It needs the high
tag bits in the first-clk decision (or one bit that stands for them), and
that compare is the path the 105 MHz build closes by 0.02 ns; a three-clk
step there (35 MHz in those banks, about 40 M steps a second on these
tests) is the smaller change. For the floating-point tests: counters of
clks by kind of step, to split socket cycles from misses before choosing.
The first is written (next paragraph); the rest is not done.

**The two-clk step in the expansion banks: written, verified in
simulation, not durable in timing (2026-11-13, evening).** The tag is
whole again (`NEAR_SPLIT = 0`, now a parameter of `gs_accel`; the split
tag of section 3b is kept as the other value): data, {ROM, A12 moved} and
A14-A22, nineteen blocks, all read with the core's next address. The
cheap view (`gs_mmu_decode` `fast_exp`) takes a read or a write in any
bank the card backs while only banks 00/01 shadow (CYAREG bit 4 clear):
plain RAM at its own address. The five tag bits this adds to the first-clk
compare are compared against the address register directly, gated by
A23, not through the cheap view: a RAM step's high bits are the
address's, a ROM step's are zero and its bank has A23 set or is 00/01.
Where expansion steps are the cheap view's, every cheap step waits for
room in the expansion memory's queue. The empty entry is all ones again.

In the bench a hit in banks 04-7F is two clks (the test program's bank 04
code: 51,528 two-clk steps where the split tag had 40,093, no four-clk
read left). 155 runs pass, the ROM 01 boot with 126 banks at the same step
hash; the decode sweep has 85,994,305 expansion vectors (the physical
address, no ROM, no fold, the bank's own bit 0) and no failure; replica
and socket benches pass. Seven mutations of the new logic, all detected -
one (the bank bit taken from RAMRD in an expansion bank) only after the
sweep gained a check and the test program a write in bank 04 with RAMRD
and RAMWRT set.

Timing, with all nineteen blocks placed (R46 / R64, sites 16 to 22): the
rule is three placements with no violation, and it is not met.

| clock | placement 0 | placement 1 | placement 2 |
|---|---|---|---|
| 105 MHz | +0.002 | 73 paths, -1.069 ns | +0.002 |
| 100 MHz (`ACC_CLK_100`, new) | +0.012 | 25 paths, -0.743 ns | +0.034 |

The failing placement is the same perturbation at both clocks, and what
fails in it is not the new logic alone: three-level paths in the PHY and
the ROM copy with 7 ns of wire, the near memory to the core, the core to
the near address. A first build with three of the blocks left to the
placer (it put them in R28) and the high tag bits through the cheap view
failed by 0.79 ns on 95 paths. So: the design was at the edge with
fourteen near blocks, and nineteen tip some placements over; 5 % of clock
does not buy it back. Not flashed. Ideas not tried: a ten-bit tag (ROM
coded as "A12 moved" with A22, eighteen blocks, no site 16); a three-clk
step for these hits on the split tag's fourteen blocks (about 40 M steps a
second on the computing tests where two clks would give 51 M).

**A defect found on the way, in the source only so far.** The bank 04
code changed which step a second ROM copy lands on in the bench's
copy-again run, and that run failed: the step that was held for the copy
read its byte from the socket. `gs_accel_romcopy`'s `valid_o` drops when
a copy starts, the grants of fast mode and card memory dropped with it,
and the one step held across the copy ran as a socket step - of a machine
whose RAM is stale once the card's memory has been the memory of record.
A first copy is not affected (nothing has been granted yet), and neither
is anything this page's ladder does; it takes a second copy asked for in
fast mode. Now the grants stand on `usable_o`: a complete image, or a
complete image being copied again (nothing is written before the core is
held, and it is held until the copy is complete). In the bench the second
copy can be asked for at any step (`+recopyat`): 45 points on two builds
pass, two of them fail without the change, and three are in the suite
(155 runs, all passing). **m0, on the card, has the defect; the change is
not built.**

## 3e. The near memory as lines of sixteen bytes (2026-11-13/14)

The DDR3 answers every read with sixteen bytes, and the near memory of
sections 3b to 3d kept one of them. It also kept an 11-bit tag beside
every byte: 19 bits a byte, nineteen blocks for 16 KB, and nineteen blocks
on the core's next address are what the two-clk step of section 3d could
not carry on every placement. This build (`NEAR_LINE` in the broker and
`gs_accel`; the default of the board top, `ACC_BYTE_CACHE` in the defines
goes back) makes the near memory lines.

**What it is.** 1,024 lines of 16 bytes, one tag for a line: eight blocks
of 1K x 16 for the eight words of a line, one block of tags. Nine blocks,
with ten or eleven address bits each where the entries had nineteen with
fourteen. A hit is as it was: the tag read with the core's next address,
compared whole in the step's first clk. Each data block's read port is a
byte wide (the primitive's ports need not be one width) and gives its
word's byte; which word is picked by address bits 3 to 1, a register.

**A miss brings the line.** Every far read is of sixteen bytes:

- the DDR3's through the arbiter's burst read, which is one read of the
  memory handed over as its four words (the top collects them; the queue,
  `gs_accel_exp` with `LINE`, is otherwise as it was, writes one byte each);
- the block memories' (banks 00/01, the ROM image) because they are now
  sixteen bytes wide: for each word of a line as many blocks of 1K x 16
  as there were blocks of 16K x 1 for a bit, a byte write being one byte
  of one of them. The same 64 + 64 blocks.

The broker takes its byte as before and the line is written into the near
memory in one clk, the clk before the step ends, through a register (the
far memories' two thousand outputs are muxed where they are; 128 bits go
to the blocks beside the core).

**A line is there whole or not at all, and always equal to the far
memory.** A write always goes to the far memory. In the near memory it
changes its byte if the line is there - the tag read at the launch of the
write's own step says so - and does nothing if it is not: there is no
write that installs. Two cases empty the line instead: the tag read at the
launch is not to be trusted (it was written at or since the launch), and
the byte lives under another index ($Cxxx of banks 00/01, kept under the
$Dxxx index as before). A read launched in the clk of, or before, any
write to its line is not used. The ROM copy empties 1,024 tags.

**`gs_bram16be`.** Written as an array with two write enables, a 1K x 16
memory became two blocks under GowinSynthesis, one a byte: the first build
used 318 of the 340. The primitive (SDPB) has the byte enables in the low
address bits of its write port; the module instantiates it and simulation
has the array.

**In the bench** (the test program, 126 banks, fast mode, against the
whole-tag byte memory of section 3d): 545 far reads where there were
4,213; 249 reads of the expansion memory where there were 2,338; 98.6 %
of local steps two clks. The ROM 01 boot fills 225 lines where it filled
2,433 bytes and reaches the same step hash with the identical write
stream, on the DDR3 build and on two builds with block RAM alone.
176 runs pass (21 new), the decode sweep and the other benches are as they
were. Eight mutations of the line logic, all detected - one (a write made
in the very clk the next read of its byte is launched) after the test
program gained self-modifying code in a page whose writes are not the
cheap view's ($6200).

**Not in any bench:** the top's collecting of the four words (the order of
the arbiter's beats is read from its source, `ddr3_ports`). On hardware
the PHI2-paced card memory of the ladder checks it: every byte the DDR3
returns is compared with the machine's. A PHI2-paced step fills no line
(a line is filled by a fast step), so in that mode every read of an
expansion bank goes to the DDR3 - slower, and a longer test of it.

**Timing: three placements at 105 MHz with no violation, after six
rounds.** The array form (318 blocks, no floorplan) failed by 7.6 ns.
With the primitive and the nine blocks placed (R46 / R64 sites 18 and 19,
the tags in R46[20]) 34 paths failed by up to 0.18 ns and the build took
half an hour. Then the fill register, the byte-wide read port and a copy
of the far write data for each word: 14 paths, 0.18 ns. Then the first-clk
compare in two registers (`fh_q`: the tag's address bits against the
address register; `fx_q`: the four bits the cheap view makes) and the
verify copy of the card's byte declared the two-clk path it is: two
placements of three clean, the third 1.31 ns short on 97 paths; the same
source at 100 MHz (`ACC_CLK_100`), two of three, the third 0.22 ns short.
That one named the cause: its worst path, the tag block to the compare,
was 2.0 ns of logic and 5.6 ns of wire - the tags were in R46 beside the
core and the broker is placed below it, twenty rows away. With the tag
block in R64[20], on the core's second copy of its next address like the
odd words there:

| placement | 0 | 1 | 2 |
|---|---|---|---|
| worst slack, ns | +0.000 | +0.002 | +0.006 |

(The tool stops when the constraint is met.) 13,088 logic cells, 11,842
FF, 182 of 340 block RAMs. Build t0: stamp `20261114020946`, bitstream
sha256 `dd5d16229b2438a8…6339edea96909e7720`. **Flashed 2026-11-14
08:50 to 08:53, IIgs off, first attempt, write verified; section 3f is
its run on the machine.** It carries
everything since m0: the line memory, the two-clk step in every bank the
card holds, and the ROM copy's grant across a second copy (section 3d).
What to expect of it on the benchmark is section 3d's arithmetic - about
2.05 clks a step where the computing tests have 3.2; section 3f has what
the machine gave.

## 3f. The line memory on the machine (2026-11-14, t0 on the card)

Flashed 08:50 to 08:53 with the IIgs off, the card power cycled, ROM 01.
The ladder of section 3, in order:

| step | result |
|---|---|
| DDR3 | word 12 = `057E` |
| ROM copy (register 29 = `08`) | one copy, sum `7EE8` |
| card memory, paced, verify (`0A`), 5 s | no mismatch |
| the same, 60 s | no mismatch; the last bus address seen in banks 00, 02, 03, 04, E0, E1, FE, FF |
| the same, 4 s, then fast (`0B`) at the benchmark's prompt | no mismatch; the machine runs on |

Paced card memory fills no line, so every read of bank 04 in those holds
went to the DDR3 through the top's four-beat line assembly and was
compared with the machine's byte. That assembly has no bench; this is
its first test, and it is a narrow one (what the machine read in 70 s at
a prompt and through one base pass's start).

The benchmark's fast pass (one round, 52.5 entered) ran to its report.
Counters over the pass, sampled each 0.42 s:

| | |
|---|---|
| the pass, first test to report | 8.74 s |
| core steps | 315.1 M = 36.05 M a second = 2.91 clks a step |
| socket cycles for the core | 1.564 M |
| near memory hits / misses | 202.3 M / 0.359 M |
| best samples (no socket cycles) | 45 to 49 M steps a second = 2.15 to 2.33 clks a step |
| samples with socket cycles (0.2 M a second) | 30 to 37 M steps a second |
| verify mismatches, word 7 | 0 |

So the computing stretches run at 45 to 49 M steps a second where m0 had
31 to 34 (section 3d), and the stretches with socket cycles are where m0
had them, about 35. One round is too short to give each test its own
rate: a test lasts one to six samples. At the prompt the rate is 15.6 M a
second as before (the prompt's loop is socket cycles).

The program's report for the same pass (TML Pascal benchmark, one run,
times in its ticks; the base pass with register 29 = `08`, the fast pass
with 52.5 entered; m0's column is section 3c's):

| test | base | t0 | m0 | t0 against base | "Actual MHz" t0 | m0 |
|---|---|---|---|---|---|---|
| sieve, 10 iterations | 413 | 21 | 33 | 19.7 | 49.65 | 31.6 |
| selection sort, 500 strings | 1159 | 60 | 88 | 19.3 | 48.72 | 33.2 |
| floating point, 100 iterations | 476 | 34 | 35 | 14.0 | 37.81 | 36.7 |
| Gamm, 15000 units | 1546 | 115 | 130 | 13.4 | 35.76 | 31.6 |
| Fibonacci calls, 10 iterations | 2020 | 110 | 158 | 18.4 | 46.31 | 32.2 |
| integer math, 5000 iterations | 1564 | 86 | 114 | 18.2 | 45.88 | 34.6 |
| the program's average | | | | | **44.02** | 33.34 |

(m0's "Actual MHz" here is 52.5 x expected / measured from its times, as
the program computes it.) Two tests are above 48 and the average is 84 %
of the 52.5 MHz step rate, where m0 had 64 %. The two floating point
tests are the ones with socket cycles in the counters above, and they
hold the average down: 34 and 115 ticks where two clks a step would give
24 and 78.

## 3g. What the floating point tests wait for (2026-11-14, t0 on the card)

A second run, ten rounds, the card in fast mode throughout. The program's
times: sieve 20.8, sort 59.4, floating point 33.9, Gamm 115.1, Fibonacci
109.8, integer 85.6; average 44.24 MHz. (Its base column in that run is
not a pass the counters saw - one pass of 88 s is all that ran - and
means nothing.)

During the run the console read the address of the last cycle the card
put on the socket about ten times a second (`last_addr` in `gs`), with
the telemetry words between. A park cycle is a read of `FF/0000`, so
bank FF in a sample is an idle socket and any other bank is a cycle of
the core's. The three address bytes are read one after another and come
from different cycles: the bank is a fair sample of where the socket's
time goes, a whole address is not.

| stretch | steps, M/s | socket cycles, M/s | misses, M/s | PHY cycles, M/s | bank of the sample |
|---|---|---|---|---|---|
| Fibonacci, integer (18 s, 168 samples) | 45.8 | 0.008 | 0.001 | 2.83 | FF 100 % |
| floating point, Gamm (13 s, 120 samples) | 34.9 | 0.219 | 0.132 | 2.31 | FF 74 %, E1 21 %, E0 5 % |
| between tests (15 s, 136 samples) | 28.4 | 0.288 | 0.014 | 2.11 | FF 60 %, E1 38 %, E0 2 % |
| the prompt (220 s, 2,040 samples) | 15.6 | 0.461 | 0.183 | 1.63 | FF 41 %, E1 31 %, E0 26 % |

What it says:

- **The core's socket cycles in the floating point tests are in banks E1
  and E0, and nowhere else.** Those are the machine's slow memory: the
  machine stretches each such cycle to its 1 MHz side. From the PHY
  count, an idle cycle is 351 ns and a cycle of the core's in these
  tests 1.2 us.
- **They are the whole of what the floating point tests lose.** The
  socket is the core's for 26 % of the time (the samples), 0.26 s in a
  second (the counts), and the core also waits for the idle cycle in
  progress before each one. 105 M clks less 30 % leaves 2.1 clks a step
  for the 34.9 M steps: the same step the computing tests have.
- The page and low bytes that are not a park cycle's fall in page 00
  (`00` to `03`, `64` to `6A`, `C0`, `C1`, `DE`, `EF`, `FF`), page 03
  (`C0`, `C8`, `CA`) and page 1D. That is the look of the tool
  dispatcher: `JSL $E10000`, the vector there, the tool locator's
  pointers at `E1/03C0` and up, a table in `E1/1Dxx`. SANE is a tool
  set, and every floating point operation is a tool call. It is a
  reading of torn samples, not a trace.
- Between tests the cycles are spread over `E1/2000` to `9FFF`: the
  program drawing on the super hi-res screen. Not in any test's time.
- The computing tests take 2.29 clks a step with no socket cycle and no
  miss to speak of: one step in seven or so is longer than two clks, and
  the counters do not say which.

Two things would raise the average, then:

1. The card holding a copy of the RAM of banks E0/E1 and answering
   reads from it, writes still going to the machine. The replica already
   has the Mega II's side of the map (`gs_mmu_decode`, `slowram_*`), the
   posted write already exists, and paced card memory would verify the
   copy as it verifies banks 00/01. It makes memory fast that is slow on
   the machine and on a TransWarp GS: a decision, so a request bit. By
   the arithmetic above the two floating point tests would come to 24
   to 26 and 81 to 85 ticks and the average to about 49.
2. Finding the steps of plain computing code that take more than two
   clks (the bench has a histogram of step lengths).

### A second benchmark: A2Desktop's (the same day)

A2Desktop's benchmark desk accessory (`src/desk_acc/benchmark.s` in
a2stuff/a2d) reads the card at about 36 MHz. Its loop counts passes in
one video frame, and one pass is 176 cycles of plain code (a counter and
a 32-turn spin, put there so that a IIgs's slow read is a small part)
and **one read of `$C019`**, with 97 passes a frame taken as 1 MHz. On
the card that is 176 local steps and one socket cycle in I/O space,
which the machine fits to its 1 MHz side. So a pass can only be a whole
number of the Mega II's cycles (0.98 us): 176 steps at 52.5 MHz are
3.35 us, the read takes the rest of five cycles, 4.90 us, and the frame
holds 3,406 passes: 35.1. Four cycles would read 43.9 and want the 176
steps and the read inside 3.92 us, about 62 MHz of steps; six would
read 29.3. The reading therefore says nothing fine: a band of step
rates some 15 MHz wide reads 35.1, from the mid or high 40s to about 60
(where the band's ends are depends on the fixed part of the read, which
is not measured: 0.6 to 1.4 us is the range considered). This is arithmetic
from the source and the counters above, not a measurement of the loop:
with the accessory open the card shows the core's socket time in bank
00's I/O page (`C019` the most common low byte), each such cycle about
1.8 us of socket time.

### What the machine itself offers for slow memory (the same day)

Looked up after the two benchmarks, in the Apple IIGS Hardware Reference
(second edition, chapter 2) and Apple IIGS Technical Notes #70 and #72:

- **No switch makes banks E0/E1 fast.** "Because the memory controlled
  by the Mega II contains the display buffers, it always runs at the
  1.024-MHz speed." A Mega II cycle is taken for "all external and most
  internal I/O operations", shadowed video writes, inhibited memory
  accesses and "Mega II memory accesses to banks $E0 and $E1".
- **The machine's own answer is shadowing**: a fast copy in banks 00/01
  that is read at full speed, with each write repeated into E0/E1. The
  Shadow register (`$C035`) chooses the regions - the text pages, the
  hi-res pages, super hi-res, the auxiliary hi-res pages, and I/O with
  the language card - and bit 4 of the Speed register (`$C036`) extends
  it to every RAM bank ("for proper operation of the Apple IIGS
  operating system, this bit must always be set to 0"). QuickDraw II
  uses it when asked: bit 15 of the MasterSCB given to `QDStartUp`
  "requests that QuickDraw II use the memory at $012000 to shadow onto
  the real screen memory at $E12000", which "speeds up QuickDraw II,
  since memory in bank $01 can be read at full speed" (TN #72). The
  regions are video and I/O only: nothing shadows `E1/0000` to `1FFF`,
  where the tool dispatcher's vectors and tables are.
- **Some I/O is fast by design**: "Certain registers internal to the FPI
  (the DMA register, the Speed register, and the Shadow register) are
  read and written at high speed. Similarly, reading the interrupt ROM
  addresses ($C071 through $C07F) does not slow the system. In addition,
  two registers (the State register and the Slot ROM Select register)
  ... are written at 1.024 MHz and read at 2.8 MHz". `$C019` is not
  among them. On the card these all go to the socket, where the machine
  gives them a fast cycle; the replica holds the same registers, so
  their reads could be answered on the card.
- The cost of one slow cycle is the manual's: up to 1 us of waiting
  (0.5 average) for a single Mega II cycle, and consecutive ones at
  1.024 MHz. TN #70 describes the notches of the A2Desktop reading:
  "one loop writing data to the graphics memory may run at the same
  speed as a second loop with a higher cycle count".
- The ZipGS's registers (`$C058` to `$C05F`, from the 6502bench symbol
  file) have a language card cache bit, delays for slots, speaker,
  paddles and counters, and nothing for E0/E1. What the TransWarp GS
  does there was not found in a document that could be read (its
  manuals are scans, its programmer's reference did not load).

So a card copy of E0/E1 RAM for reads is the machine's shadowing idea
carried to memory Apple did not shadow. It has no official switch.

## 3h. A copy of the Mega II's RAM on the card (2026-11-14, built and simulated; timing not closed; not flashed)

Section 3g: what the floating point tests lose is socket cycles in banks
E0/E1, the machine's slow memory, most of them the tool dispatcher's
reads. The machine's own answer to slow memory is a fast copy that is
read while writes go to both (shadowing, section 3g), and this is that,
for the RAM of E0/E1 itself. Ed's decisions: the copy in the DDR3 behind
the ordinary near memory, not in block RAM; and a switch that can be
turned on and off while the machine runs, to be a setting of the OSD.

**What it is.** The card keeps a copy of the Mega II's RAM below `$C000`
of banks E0/E1 - 96K: no I/O, no slot space and no language card are
there - in the DDR3's first 128K, which the 126 expansion banks leave
free (the card's banks 00/01 are block RAM). To the far path, the fills
and the near memory it is two more banks of expansion memory; its lines
have tags of their own, taken from codes the ROM's tags leave unused, so
the tag is no wider and the step's first clk has nothing new in it but
one term of the socket-only test.

**The copy follows the machine in every mode, whatever the switch says:**

- a write to E0/E1 is the socket cycle it always was, and its byte goes
  to the copy when that cycle completes (as a native step's write does:
  a step that /RESET cuts short writes neither);
- a write the FPI shadows from a bank the card holds - stored there and
  posted to the socket, as before - is repeated in the copy at E0 + the
  low 17 bits of its address, a clk later (a step is two clks and no
  read is launched within two clks of a write, so that clk is free even
  when the write is the expansion memory's own: a shadowed write in an
  expansion bank, `CYAREG[4]`). If the near memory holds that line of
  the copy it gets the byte too: the same index, the same byte of the
  line;
- a write the FPI shadows from a bank the card does not hold is a socket
  cycle and a write of the copy alone.

**The switch only says where a read comes from** (request bit 4, SLOW):
the socket, as before, or the copy - a local read like any other, a near
hit (four clks: not the cheap view's two) or a far read that brings its
line from the DDR3. The broker takes it when the core steps. Neither
the machine's RAM nor the copy is ever stale, so it may change at any
step, in either direction, any number of times. That is unlike FAST,
which leaves the machine's banks 00/01 behind and cannot be taken back
without a reset.

It is granted when card memory is in effect, the DDR3 was ready at the
machine's last reset, and nothing has been lost from the DDR3's queue
since (telemetry word 13). What the machine's RAM held from before that
reset the copy does not have: after a power-up that is RAM nothing has
written.

**Checking it on the machine** is paced mode with the switch on
(register 29 = `1A`): every read of that RAM is then the card's and is
compared with the byte the socket returns, as banks 00/01 are in `0A`.
Mismatches in E0/E1 have a count of their own (word 13) and the address
of the last (word 14). Unlike the count for banks 00/01 it means
something at any time, also after fast mode has run. While such a step
waits for the DDR3 its socket cycle, a read of RAM, is issued again, as
an expansion bank's is.

What is not in it, and was said to be when the switch was proposed: a
comparison while the switch is off in fast mode. It would need a far
read beside each socket cycle, in the sequencer's tightest part.

**Departures from the machine, all with the switch on:** reads of E0/E1
below `$C000` take four clks or a DDR3 read where the machine takes a
cycle of its 1 MHz side - software that times itself by the slow memory
sees it; and the machine no longer sees those reads at all (park cycles
in their place). Writes, `$C000` and up, and everything with the switch
off are as before, cycle for cycle. One exposure is the posted write's:
a shadowed write that /RESET drops from the buffer is in the copy, as it
is in the card's bank 00/01, and not in the machine.

**The model it rests on.** Which byte of the Mega II's RAM an access to
E0/E1 or a shadowed write reaches is the replica's decode
(`gs_mmu_decode`, the MiSTer core's), with the bank latch and the IIe
switches. Nothing on the card depended on that part of it before. It
agrees with the bench's machine, which is the same model; the machine
itself checks it in paced mode. One case where the Hardware Reference
reads differently from the model: a shadowed write to bank 01 with the
bank latch off, where the model has the Mega II take the bank bit and
the manual has it ignore it.

**Simulation.** The board-configuration builds of the broker bench
(`b105_2t`, `b105_2k`) keep the copy in every run and compare it with
the ideal machine's Mega II RAM at the end, and gs_accel's with the
design's; the `k_`, `j_` and `m_*_c` runs read from it (`+slow=1`) or
switch the request through the run (`+slow=2`): every mode, resets,
stalls, the DDR3 slow and its queue held, the ROM image read through the
socket, the card backing no bank, two and 126. The test program has a
test of every way into that RAM (T25: a shadowed write with the copy's
line in the near memory and without, a read-modify-write in the bank,
the bank latch off with the IIe switches, ALTZP, a block move over
itself). As everywhere in this bench, every byte delivered to the core
is compared with the ideal machine's and every socket cycle with the
cycles the program owes.

Results, on the source of the last timing round (y, below): the broker
suite 210 of 210 runs; in the ROM 01 boot of 3,000,000 steps the runs
with the copy read (`m_fast_c`), switched through the run (`m_fast_sw`:
the request changed 6,507 times), paced with it (`m_paced_c`) and with
the ROM copied (`m_copy_c`) reach the native run's point (step hash
`6012b76169ecc820`) with its stream of 128,393 writes; the test program's
six `j_` runs likewise. `gs_accel` beside the bench's design in 143 runs,
2,038,229,843 clks of pin comparison, no difference. The decode sweep
runs every Mega II and expansion vector three times (no copy, the copy
with the switch off, and on): 1,875,164,248 tests, no failure. Replica,
socket, arming and the ten core benches pass. Twenty-six mutations of
the new logic (the decode's rules, the store at the cycle's end, the
repeat of a forwarded write, the twin update of a cached line, the tags,
the address map, the grant), each run through thirteen runs: all
detected.

What the switch changes in simulation: the test program, which spends
much of its time in E0/E1, averages 20.49 MHz with it and 7.04 without
(4,123 reads of that RAM, 313 of them far reads). The ROM 01 boot hardly
reads that RAM: 6.58 MHz with it, 6.52 without.

**Timing and size.** **Three placements with no violation at 105 MHz were not
reached, so by this project's rule the build does not count and nothing
was flashed.** Ten placements over four rounds, five clean:

| round | source | placements |
|---|---|---|
| v | an earlier source | +0.006 (one build) |
| w | the first complete source | 13 paths, -0.212; +0.008; +0.001 |
| x | the write registers' two clks stated (below) | +0.000; 24 paths, -0.201; +0.002 |
| y | x and the registered tag (below) | 48 paths, -0.348; 52 paths, -0.354; stopped at 40 min in routing |

Round w's failure was the new logic: the step's address through the full
decode into the write registers (`whit_r`), nine levels. Those registers
are loaded with a value that is used no sooner than the third clk of a
step, so the paths into them are two-clk paths; that is now said in the
constraints (`gen_sdc.py`) and held to in simulation (`wr_bad`: what
they load earlier reads wrong, and a write made with it shows). In
round x that path has 6 to 8 ns to spare, and what failed in x1 is what
was at the edge before this section: the tag block to the first-clk
compare, the compare to the core's clock enable, in a placement that
spread the core over thirty rows. Round y took the two later compares
off the tag block's outputs (`rtag_q`, a registered copy of the tag for
the full decode's compare and the write's): no help - both placements
that finished failed across the design (the PHY to the ROM copy, the
DDR3 controller's own write buffer, the core's two-clk paths), with the
worst path the same tag compare at 2.0 ns out of the block RAM, 1.6 ns
of logic and 5.7 ns of wire.

So: t0 closed three of three with +0.000 to +0.006, which is no margin,
and about 150 more logic cells beside the core make it a coin toss per
placement. The new logic adds one term to one first-clk signal
(`fast_sock`); the rest of what fails is not its logic but its
neighbours. Section 3e has the same history: there the cure was a
floorplan change, and 100 MHz did not buy the failing placement back.
Not tried: more floorplan for the first-clk compare and its register;
100 MHz for this build; the first-clk test without its new term (reads
of E0/E1 then start from the registered decode with the switch on).

The source in the tree is round y's (the regression and the mutations
above are of it). `ACC_NO_SLOW_COPY` in the defines builds without the
feature; that build has not been placed since `rtag_q` and the new
constraints went in. (The card ran t0 until the experiment below.)

Size: 13,236 logic cells, 11,929 FF, 182 of 340 block RAMs (t0: 13,088
logic cells, the same 182).

**Not known.** What the benchmark gives with it (by section 3g's
arithmetic the two floating point tests come to 24 to 26 and 81 to 85
ticks and the average to about 49: an estimate from 120 samples). How
the copy compares with the real machine's Mega II RAM: the paced verify
has not been run. Whether anything the machine does writes that RAM
behind the processor's back (a card that does DMA would).

### On the machine: x0, as an experiment (2026-11-14 afternoon)

Ed's decision: flash one placement that has no violation, to learn what
the copy is worth before more time goes into the timing. x0 is round x's
first placement (+0.000 ns; that source closed two of three), so **this
is a build that does not meet the three-placement rule, on the card as a
measurement and nothing more.** Its source is the tree's without
`rtag_q` (the full regression passed on it too). Flashed 15:39 with the
machine off.

Ladder: word 13 reads `0C` (built with the copy, the copy whole); ROM
copy, sum `7EE8`; paced verify of banks 00/01 for 40 s, no mismatch;
then paced verify with the copy (`1A`): 60 s at the benchmark's prompt
and through part of a base pass, word 13's count 0 and word 14 0, with
E0 and E1 among the sampled socket addresses. (Part, because the card
was put in fast mode for a minute in the middle of that base pass by
mistake - told the prompt was up when it was not. A whole base pass in
`1A` is still owed, and that run's base times are not the machine's.)

Fast with the copy (`1B`), 52.5 entered, one run, against section 3f's
one run without it:

| test | ticks without | ticks with | Actual MHz without | with |
|---|---|---|---|---|
| sieve | 21 | 21 | 49.65 | 49.65 |
| string sort | 60 | 59 | 48.72 | 49.55 |
| floating point, 100 iterations | 34 | 28 | 37.81 | 45.91 |
| 15,000 Gamm units | 115 | 93 | 35.76 | 44.22 |
| Fibonacci | 110 | 110 | 46.31 | 46.31 |
| integer math | 86 | 86 | 45.88 | 45.88 |
| average | | | 44.02 | 46.92 |

Ten runs, the same evening, against section 3f's ten without it:

| test | ticks without | ticks with | Actual MHz without | with |
|---|---|---|---|---|
| sieve | 20.80 | 20.90 | 50.12 | 49.89 |
| string sort | 59.40 | 59.10 | 49.21 | 49.46 |
| floating point, 100 iterations | 33.90 | 26.70 | 37.92 | 48.14 |
| 15,000 Gamm units | 115.10 | 92.40 | 35.73 | 44.51 |
| Fibonacci | 109.80 | 109.40 | 46.39 | 46.56 |
| integer math | 85.60 | 85.20 | 46.09 | 46.31 |
| average | | | 44.24 | 47.48 |

The two tests that wait for the slow memory gain 27 and 25 % over ten runs; the others
do not move. Less than section 3g's arithmetic gave (24 to 26 and 81 to
85 ticks): that took every socket cycle in E0/E1 away, and what the
telemetry shows in the Gamm stretch is 43.5 M steps a second where it
was 34.9, socket cycles 0.052 M a second where they were 0.219 (so about
a fifth of them remain: writes, and whatever is at `$C000` and up), and
read misses up from 3.8 to 5.3 for each thousand steps: about three in
ten of the reads that moved to the copy go to the DDR3 for their line.

The switch while the machine runs, at the report's keypress prompt,
register 29 changed `1B`, `0B`, `1B` with eight seconds in each:

| | copy read | not | copy read again |
|---|---|---|---|
| core steps, M/s | 30.93 | 15.64 | 30.93 |
| socket cycles for the core, M/s | 0.151 | 0.460 | 0.151 |
| read misses, M/s | 0.459 | 0.183 | 0.459 |

That loop runs twice as fast with it. The E0/E1 mismatch count is still
0 after it.

Not done: a whole base pass in paced verify with the copy; what the remaining socket cycles of the floating point tests
are; and the timing, which is where section 3h left it.

## 3i. The computing tests' other clks: writes to the program's stack (2026-11-14, x0 on the card)

Against the AppleSqueezer GS Turbo's published times for this benchmark
(22, 62, 27, 91, 107, 82 ticks; stock 410, 1151, 472, 1535, 2006, 1553)
section 3h's ten runs (20.9, 59.1, 26.7, 92.4, 109.4, 85.2) are level in
total - 18.23 times the stock machine for both - ahead on the sieve, the
sort and the first floating point test, and behind on Gamm, Fibonacci
and integer math, by 1.5 to 4 %. Those last are the tests section 3g
left at 2.29 clks a step with almost no socket cycle and no miss: in the
Fibonacci stretch of section 3h's log, 46.0 M steps a second, 0.004 M
socket cycles, 0.001 M misses - 2.28 clks a step, which is one step in
seven at four clks if that is what they are.

**They are writes the cheap view does not take.** A step is two clks
when the first-clk view (`gs_mmu_decode` `fast_rw`) says it is the
card's alone. For a write in banks 00/01 that view excludes every page
that CAN be shadowed - `$0400-$07FF` and all of `$2000-$9FFF` - without
looking at the shadow register, and such a write waits for the full
decode: four clks (the bench's "local write" class). On the machine:

- the shadow register reads `1E` with the benchmark up (telemetry word
  9): hi-res 1 and 2, super hi-res and the auxiliary hi-res pages all
  inhibited. Nothing in `$2000-$9FFF` is shadowed;
- the program's direct page and stack are in that range. In paced mode
  (every step a socket cycle, so the last socket address is the last
  step's) 342 samples at the report's prompt have 94 in bank 00: pages
  38 (18 samples), 3C (6) and 66 (4) beside the zero page, the system's
  stack in BE/BF and the firmware in C3 to C5. The first mismatch of
  the old verify count after fast mode was at 00/3BEC.

So every push, every store to a local and every store through the
direct page in this program is a four-clk step. Recursion and integer
arithmetic on stack frames are mostly that; the sieve and the sort
write to arrays in the program's own bank (an expansion bank: two clks)
and lose less. It is an inference from the rule, the register and the
addresses - the telemetry does not count writes - but nothing else in a
stretch without socket cycles or misses takes more than two clks except
an internal cycle at `$Cxxx` and a write at `$D000` and up.

**What would take it away:** the cheap view asking two things the
replica already holds - main `$2000-$5FFF` is shadowed only if
`shadow[1]` or `[2]` is clear, main `$6000-$9FFF` never, auxiliary
`$2000-$9FFF` only if `shadow[3]` is clear or an auxiliary hi-res page
is shadowed (`shadow[4]` clear with `[1]` or `[2]`). Two terms of the
shadow register and the bank bit the view already makes for the tag.
The decode sweep proves a cheap view a subset of the full decode on
every vector, so the rule cannot be wrong unnoticed. The bound is the
program's own "expected time" column for 52.5 MHz: 19.9, 55.7, 24.5,
78.3, 97.0, 75.2 ticks. Not built: it is logic in the step's first clk,
where this design has no margin (section 3h).

## 3j. The write rule with the shadow register in it (2026-11-14 evening; simulated in full; timing not closed; one clean placement, q1, on the card as an experiment)

Section 3i's rule, in its smallest form, is in the source:

```
wire f_hgrq = shadow[1] & shadow[2] & shadow[3];
```

and the cheap view's write rule leaves `$2000-$9FFF` of banks 00/01 to
the full decode only when `f_hgrq` is 0. With hi-res 1, hi-res 2 and
super hi-res all three inhibited nothing in that range of either bank
can be shadowed (the auxiliary hi-res pages need bit 1 or 2 clear as
well as bit 4), so the write is the card's alone and the step is two
clks. That is the benchmark's case: its shadow register is `1E`. It is
not the fuller rule of section 3i: a program with super hi-res
shadowing on (the desktop: `shadow[3]` clear) still pays four clks for
a write to main `$6000-$9FFF`, which that rule would take. The text
pages are as before: never cheap. The same commit takes `rtag_q` of
round y out again (section 3h: it did not help), so the source is
round x's with this rule; x0 on the card does not have it.

**Simulation.**

| check | result |
|---|---|
| decode sweep, 1,875,164,248 vectors, with the rule checked for equality (a write in the range is cheap exactly when the register's bits 1 to 3 are all set) | 0 failures; 991,042 such writes taken in the first clk, none of them shadowed by the full decode; 2,644,827 more are shadowed nowhere and stay at four clks (the fuller rule's share) |
| new test T26 in the bench's program: writes at 00/3BEC, 6100, 9FFF and 01/3BEC under `1E`, then one write right after each change of `$C035` to `16`, `0E`, `1C`, `1E`, `1A` (hi-res 1, hi-res 2 and super hi-res each enabled alone, main and auxiliary, RAMWRT on for one), and the twelve bytes the Mega II's banks and the card's must hold after | in every run of the regression |
| the bench counts the range's writes in fast mode and fails a run in which fewer than 5 are two-clk steps | 8 of 28 in the plain fast runs (the others are T26's writes under the settings where the rule must not take them, and earlier tests') |
| full regression: 210 bench runs, both replicas, socket and arm benches, 10 core benches | all pass |
| planted faults: the 26 of section 3h and six in the new rule (ignores bit 3, bit 1, bit 2; always takes; never takes; polarity) | 32 of 32 detected, each of the six by the sweep and by the bench |

**Timing at 105 MHz: not closed.** Three placements of this source
(z0, z1, z2):

| placement | worst slack | violations | the worst paths |
|---|---|---|---|
| z0 | -0.033 | 5 | the PHI2 period counter into its telemetry register; the tag hit into the core's X; the address register into the first-clk read decision |
| z1 | +0.006 | 0 | |
| z2 | -0.045 | 4 | the address register into the first-clk write decision (eight levels of logic, and 2.6 ns of wire to one of its four copies); the registered decode into the core's enable; a line's data into the line register |

One of three. The misses are a tenth of rounds w to y's (-0.2 to
-0.35), and no two placements fail on the same path, but that is what
"no margin" looks like and the rule is three of three. z2's worst path
is the decision this rule is in. z0's worst is not the accelerator's at
all: the period counter is a diagnostic and can take a register stage.
Size: 12,900 logic cells of 69,120, 11,918 flip-flops, 182 block RAMs.
None of the three is on the card. z1's bitstream was not kept (the roll
script keeps only the first; the build stamp is in the netlist, so it
cannot be made again). A fourth build would be a new placement.

### On the machine: q1, as an experiment (2026-11-14 night)

Ed's decision, as for x0: measure what the rule is worth before more
time goes into the timing. The committed source was built until a
placement had no violation, every bitstream kept: q0 -0.080 (10
violations), **q1 +0.002, none**. Of this source's five placements two
are clean; q1 is not a closed build. Flashed 19:16 to 19:20 with the
machine off.

| step | result |
|---|---|
| key, `gs set 29 0x08` | mode 80, 1 copy, sum `7EE8` |
| `0x0A`, 15 s | mode 88, verify count 0 |
| `0x1A` (paced verify with the copy), then **the benchmark's whole base pass of ten runs in that mode** | mode 8A, word 13 `0F`; verify count 0, copy verify count 0 at the end. This is the pass section 3h's experiment did not complete |
| the program idle at its prompt (the address samples match the prompt's of section 3i), then `0x1B` | mode 9A; 33.24 M steps a second at the prompt (x0: 30.93) |
| the accelerated pass, ten runs | below; verify words unchanged after it |

The program's report, ten runs, 52.5 entered, beside x0's ten runs
(section 3h) and the AppleSqueezer GS Turbo's published ticks:

| test | x0 ticks | **q1 ticks** | Squeezer | x0 MHz | **q1 MHz** |
|---|---|---|---|---|---|
| sieve | 20.9 | **19.8** | 22 | 49.89 | **52.66** |
| string sort | 59.1 | **55.3** | 62 | 49.46 | **52.86** |
| floating point | 26.7 | **27.1** | 27 | 48.14 | **47.43** |
| Gamm | 92.4 | **89.8** | 91 | 44.51 | **45.80** |
| Fibonacci | 109.4 | **96.3** | 107 | 46.56 | **52.90** |
| integer math | 85.2 | **74.6** | 82 | 46.31 | **52.89** |
| sum / average | 393.7 | **362.9** | 391 | 47.48 | **50.76** |

The sum is 7.2 % under the Squeezer's and 19.64 times the stock
machine's 7,127 (the Squeezer: 18.23). Five tests are ahead of it; the
first floating point test is level (27.1 against a published 27) and
is 0.4 tick slower than x0's ten runs, which this build gives no reason
for and ten runs at one tick's grain do not settle.

Section 3i's inference holds. The log of the pass (telemetry every 0.4
s) has the stretches with no socket cycle and no miss at 52.0 to 52.7 M
steps a second: 2.00 to 2.02 clks a step, where x0 had 46.0 (2.28). Four
tests now read above the 52.5 entered because the program's scale is
the stock machine's nominal 2.8 MHz and those tests are at this
design's bound: every step two clks. What is left is in the two
floating point tests: their stretches run 2.3 to 3.4 clks a step with
0.05 to 0.29 M socket cycles and up to 0.24 M misses a second; the
whole pass averages 44.98 M steps a second.

The report's base column (673, 1857, 487, 1679, 3066, 2211) is the pass
in paced verify, not the stock machine's, so its improvement column
means nothing here; the MHz column does not use it. Every earlier base
pass was run on socket bytes (register 29 = `08`: the machine's own
memory at the machine's pace) and gave 413, 1159, 476, 1546, 2020,
1564. Paced card memory is slower than the machine by design since the
DDR3 build (section 3b, "Waiting for the memory"; section 3e): a paced
step fills no line, so every read of an expansion bank goes to the
DDR3, and its socket cycle is issued again until the byte is there. The
ratios say the same: 1.64, 1.60, 1.53 and 1.42 on the four tests that
run in the program's own bank, 1.02 and 1.09 on the two that run in ROM
and the tools. Checked on q1 the same night: after a power cycle, with
the card at its power-up state (mode 00, no copy; PHI2 averaging 2.66
MHz), the first round of a base pass was back in the machine's range on
every test (Ed's reading of the screen; the pass was not run to its
report). A second report followed from that state (ten runs; the base pass on
socket bytes before the card was brought up at the program's speed
prompt: copy sum `7EE8`, 10 s of each verify with no mismatch, `1B`):
base 413, 1159, 476, 1545, 2021, 1564 - the machine's, as on every
earlier build - and accelerated 19.8, 55.2, 27.1, 89.8, 96.3, 74.6:
52.66, 52.96, 47.43, 45.80, 52.90, 52.89, average **50.77 MHz**. The
first report repeats to a tenth of a tick on five tests, so the
floating point test's 27.1 against x0's 26.7 is this build's and not
chance; its cause is not known. Against its own base pass q1 is 20.9,
21.0, 17.6, 17.2, 21.0 and 21.0 times the machine, 19.8 on the sum.

It matters beyond the benchmark: paced
card memory is the only way back from fast mode without a reset, so a
speed setting of "off" would today be slower than the machine for a
program in expansion RAM.

## 3k. Closing the timing (2026-11-14 night; closed: three placements at 105 MHz with no violation; p1 flashed 2026-11-15)

### The first round: a guard band, not kept

**What the kept placements say.** The tightest paths of the thirteen
placements kept since the copy of section 3h, grouped by the registers
they start and end at: the placements that fail do so in more than
twelve different groups, and no two in the same one - the near memory
back into the near memory through the core, the instruction register
into the near address, the address register into each of the first-clk
decisions, the tag block into the hit copy, the hit copy into the core's
A, X and Y, the line index into the line register, the copy machine's
state, the PHI2 period counter. Every placement without a violation ends
between +0.000 and +0.03 ns (the tool stops when the constraint is met),
and the failing ones of section 3j's source end 0.03 to 0.08 ns short.
So there is no one path to shorten. A registered copy of the shadow
bits' AND was not built: the path it would shorten starts at the bank
bits of the address register, and that path was already at +0.006 in x0,
before the rule existed.

**Two changes, built together (round g).**

- The PHI2 period counter of the telemetry counts from 1, so the period
  is the register itself and the adder into `ph2_period_o` (z0's worst
  path) is gone. Checked against the old form in a bench of its own:
  40,000,000 clks, 2,314 captures (4 after a wrap of the count), the two
  outputs equal in every clk. The full regression passes on this source
  (210 bench runs, both replicas, socket and arm benches, 10 core
  benches). The 32 planted faults were not run again; the change is in
  the telemetry only.
- The place and route was asked for 0.1 ns more than the rule on the
  accelerator's clock (0.6 ns of setup uncertainty where the rule is
  0.5), so that it stops later. A report made that way shows every slack
  0.1 ns less than the rule's.

| placement | in the report (0.6) | by the rule (0.5) | |
|---|---|---|---|
| g0 | 0 violations, +0.020 | +0.120 | the first placement of this design with margin beyond the rule |
| g1 | 93 violations, -0.669 | -0.569, 65 of the listed paths short | the whole broker: tag block to the hit copy, the address register to every first-clk copy, the hit to the broker's state |
| g2 | none | none | the router did not finish in 40 minutes and the build was stopped |

One of three, and the two that fail do so by far more than any placement
at 0.5 did. In g1 the first-clk copies and the core's enable copies sit
beside the core (rows 47 to 53) while the logic that makes them is
twenty rows away in the broker (rows 67 to 75): each of those paths ends
in 2.1 to 2.9 ns of wire, and one net of fan-out 20 crosses the broker
twice (2.8 and 3.8 ns). In g0 two of the four copies are beside the core
and two beside the broker, and the enable copies are in the broker. The
0.1 ns did what was asked of it once and cost two placements; it is
taken out again (the constraints are the committed ones, 0.5). The
period counter change stays.

Kept: g0 (stamp `20261114200313`, sha256 `a423257a45663c0c…514dae15251e8`,
no violation at 0.6) and g1 (`20261114202509`, `d231c5143ada1a7c…c3c037f520b11c`,
failing). Neither is on the card; the card runs q1.

### The second round: the placement option, closed

The same source with the 0.5 ns rule as committed and one change in the
place and route: `Place_Option` 1 in
`impl/a2mega_accel_138B_process_config.json` (it was 0; `Route_Option`
stays 0). The tool's command file of the last build shows
`-place_option 1 -route_option 0`. Three placements, p0 to p2, each with
its own build stamp in the netlist:

| placement | setup violations | hold violations | worst slack beyond the 0.5 ns | the tightest path | built in |
|---|---|---|---|---|---|
| p0 | 0 | 0 | +0.010 | a line's data into the core's P | 13 min |
| p1 | 0 | 0 | +0.009 | the broker's run copy into the last-address telemetry register | 21 min |
| p2 | 0 | 0 | +0.004 | the PHY's enable into the copy machine's sum | 18 min |

**Three of three: the rule is met.** Every clock of the design is at
zero in each (the accelerator's, the logic clock, the DDR3's two, the
50 MHz input, PHI2). What that does and does not say: the slack beyond
the 0.5 ns is still a hundredth, as in every clean placement of this
design, because the tool stops when the constraint is met; the margin is
the 0.5 ns of the rule. Section 3j's source closed two of five with the
old option; this source differs from it in the period counter (one of
the failing groups) and the option, and which of the two did more is not
separated. A source change from here is a new closure. A round with
`Route_Option` 1 was prepared and not needed.

Size: 13,215 logic cells, 11,918 flip-flops, 12,644 of 69,120 logic
slices, 182 of 340 block RAMs (p1). The logic is the simulated logic of
section 3j with the period counter change: the regression above is this
source's.

Kept: p1 (stamp `20261114213411`) and p2 (`20261114215549`); section 5
has the sums. p0's bitstream was not kept: an older file of that name
in the scratch directory was read-only, the copy failed, and the next
build replaced the file. Its timing report is kept.

### p1 on the card (2026-11-15)

p1 was flashed over USB with the IIgs off (read-back verify, first
attempt, 10:40), the board power-cycled, the IIgs switched on. That p1
is what runs rests on the checked sum of the file, the verified flash
and the power cycle. The ladder, at a prompt:

| step | result |
|---|---|
| before anything | no stall, PHI2 386.5 ns a cycle (the machine's range; the counter's change is a 256th of a clk a cycle and cannot be seen here, the bench comparison of the first round is its proof) |
| DDR3 | word 12 = `057E` |
| ROM copy (register 29 = `08`) | mode 80, one copy, sum `7EE8` |
| card memory, paced, verify (`0A`), 12 s | mode 88, verify count 0, no mismatch address |
| the same with the copy of E0/E1 (`1A`), 15 s | mode 8A, both verify counts 0, word 13 = `0F` (the copy whole, SLOW in effect) |

Then fast (`1B`) with the machine idle at a prompt (Ed's word, and the
bus addresses of six seconds were a prompt's: the ROM's banks, 00, the
program's bank 04, E0/E1): mode 9A, no stall, the machine runs on. Over
10.6 s at that prompt: 33.3 M core steps a second, 0.162 M socket cycles
a second for the core, 21.95 M line hits and 0.49 M misses a second.

The benchmark on p1, five runs averaged (Ed, the same morning):

| test | accelerated, ticks | MHz | q1, ten runs: ticks | q1 MHz |
|---|---|---|---|---|
| sieve | 19.80 | 52.66 | 19.8 | 52.66 |
| string sort | 55.20 | 52.96 | 55.2 | 52.96 |
| floating point | 27.20 | 47.26 | 27.1 | 47.43 |
| Gamm | 89.80 | 45.80 | 89.8 | 45.80 |
| Fibonacci | 96.20 | 52.95 | 96.3 | 52.90 |
| integer | 74.60 | 52.89 | 74.6 | 52.89 |
| sum, average | 362.8 | **50.75** | 362.9 | 50.77 |

p1 is q1 to the report's resolution: an average of five runs moves in
steps of 0.2 tick, and the two tests that differ differ by 0.1. No base
pass was run: the program was told to use its stored times for an 8 MHz
TransWarp GS (153.4, 422.6, 168.2, 560.4, 733.4, 517.2), so the base and
improvement columns of this report are against that card and not this
machine. The MHz column does not use them: on every report it is a
constant of the test divided by the accelerated time. So the build that
meets the timing rule on three placements measures what the experiment
measured, past the Squeezer's 391 ticks by the same margin.

## 3l. Fast by itself: the bring-up in the firmware (2026-11-15; tested against a model; flashed; one power-up on the card reached fast mode by itself)

Until now fast mode was reached by hand over telnet, one register write
at a time. The ESP32 firmware now runs the same ladder after every arm
(`gs_socket.c`, `gs_accel_*`), each step checked before the next:

| step | register 29 | goes on when | if not |
|---|---|---|---|
| wait | untouched | the gateware shows its signature and the socket's /RES has been high for 2 s | waits |
| ROM copy | `00`, `08` | the image is valid | copies again (a /RES cuts a copy short), three tries, then stops on `00` |
| card memory at the machine's pace | `0A` | 1 s with the verify count unmoved | back to `08`, and it says where the mismatch was |
| the same with the copy of E0/E1 | `1A` | 1 s with the copy's verify count unmoved | fast without the copy (`0B`) |
| fast | `1B` | | |

So about 4.5 s after the machine's reset ends it is in fast mode, with a
second or two at the paced rate on the way (slower than the machine for a
program in expansion RAM; section 3j). Rules it keeps:

- **The wait is there for the ROM's cold or warm start test**, which
  must read the machine's own RAM: the card's memory holds only what the
  core has written since the socket was armed, and after a machine power
  cycle with the card still powered it holds the last session's bytes.
- **Machine off clears register 29**, so every power-up starts on the
  machine's own memory and copies the ROM again.
- **After fast mode has run, register 29 never goes back to `00` or
  `08`** while the machine is on. "Off" is paced card memory.
- A build without the copy of E0/E1, or a copy that is not whole, goes
  fast without it. A DDR3 that is not ready is "card memory not
  granted": it stops on `08`.
- An ESP32 restart under a machine in fast mode adopts what it finds and
  writes nothing. Gateware without the signature (S6, the full core) is
  never written to.
- A hand write of register 29 or 31 (`gs set`) stops the ladder until
  `gs accel go`.

The setting is one byte of the saved settings, `gs_accel_off`, 0 by
default: **the accelerator is on unless it is turned off**, as a
TransWarp GS is. Telnet (`:` for the command line):

| command | |
|---|---|
| `gs accel` | state, mode in effect decoded, ROM copies and sum, both verify counts and their last addresses, the expansion memory |
| `gs accel on` / `off` | the saved setting. `off` with fast mode in effect goes to paced card memory at once; from the next power-up the machine runs at its own pace |
| `gs accel slow` / `fast` | paced card memory and back, at any time, setting unchanged |
| `gs accel go` | run the ladder now (also after a failure, a hand write, or with the setting off) |
| `gs accel delay <ms>`, `verify <ms>` | the wait and the length of each verify step (not saved) |

`gs` gains one line with the state, and each step is logged on the
console (`ACCEL: ROM IMAGE VALID, SUM 7EE8` ... `ACCEL: FAST`).

**Tested** on the host against a model of the register window
(`tests/host/test_gs_accel.c`, run by `tests/host/run.sh`): twelve
scenarios - a normal start, the setting off, a verify mismatch, a
mismatch in the copy, a build without the copy, a /RES in the ROM copy,
machine off and on again while fast, an ESP32 restart under fast mode,
slow and fast and the setting at run time, a hand write, S6 gateware, a
DDR3 that is not ready - each with the writes to register 29 compared
and the rule about `00` after fast mode checked on every write. The
firmware builds for the 1.0a3 board (1,136,343 bytes, 86 % of the slot).

**On the card (2026-11-15, 12:57), and what exactly.** The card's ESP32
ran the firmware of 2026-09-13 (its banner; commit `e96b40cf`, the S6
auto-arm). The repository's firmware has moved two months on since - the
a2p25 variant, the USB host and the stick as the volume, the reset hold
until media is mounted, self-update with a different partition table -
and none of that has run against this gateware. So the card was not
given the repository's firmware: it was given **its own source,
`e96b40cf`, with this section's change to four files applied** (the diff
of `gs_socket.c`, `gs_socket.h`, `settings.h`, `telnetd.c` in the commit
that adds this section; those files but `telnetd.c` are the same in both
trees, and the patch applies to all four as it is), built with that
tree's Makefile (BOARD_REV 103, the `no_ota` partition table the card
has): 1,046,971 bytes, sha256 `d1533014030e9934…591574e8fb77c1f10`.
Uploaded over the ESP32's USB with the IIgs off, the USB serial number
checked against the card's network address first. It came up
(`A2MEGA ESP32 NOV 15 2026 12:55:17`), joined the network with its saved
settings, and waits for the machine's clock with the socket off;
`gs accel` answers, setting ON. Moving this card to the repository's
firmware is a step of its own.

**The first power-up with it (2026-11-15, about 13:05).** The IIgs was
switched on with nothing typed at the card. Its console, in order:
machine clock up, reset released, armed 20 ms after the slot reset read
high; `ACCEL: WAITING FOR /RES HIGH 2000 MS`, `COPYING THE ROM (TRY 1)`,
`ROM IMAGE VALID, SUM 7EE8`, card memory at the machine's pace, the same
with the copy of E0/E1, `ACCEL: FAST`. `gs accel` afterwards: mode 9A,
one copy, both verify counts 0 with no mismatch address, the DDR3 ready
with 126 banks; no stall. Counters over 8.6 s a minute later: 33.2 M
core steps a second, 0.162 M socket cycles a second for the core, 21.95
M line hits and 0.49 M misses a second - this morning's figures at a
prompt in fast mode. So the ladder ran inside the boot, where it had
never run, and the two verify seconds saw no mismatch there. On the
screen the machine booted normally (Ed).

**A control-reset in fast mode (the same session).** The first reset
taken in fast mode on hardware. The card's event log has it whole: the
slot's /RESET and the socket's /RES fell together, the core went into
reset in the same 2 us, the lines rose 179.2 ms later and the core ran
again 2 us after that. Afterwards: still `ACCEL: FAST`, mode 9A, the
ROM image still the one copy (no second copy, as meant: a warm reset
keeps the image and the card's memory), no stall, both verify counts 0,
and the idle rates as before the reset (33.2 M core steps and 0.162 M
socket cycles a second), the bus in the ROM's banks and E0. The
firmware wrote nothing: there is nothing for it to do at a reset.

**Not done, not known.**

- One power-up and one control-reset. The model is mine, and only the card can say where it is
  wrong; this run agreed with it on the normal path. None of the other
  paths (a mismatch, a /RES in the copy, machine off and on with the
  card powered, an ESP32 restart, `slow` and `fast`, the setting off)
  has run on the card.
- **No speed control (S7e).** Fast mode does not follow the machine's
  speed register or slow down for a disk drive: code between accesses to
  a drive runs at the card's rate. The a2p25's disk cards are polled and
  do not care; a real 5.25 or 3.5 drive does, and a write to one in fast
  mode could damage the disk's data. `gs accel slow` before using one,
  until the card does this itself.
- "Off" is slower than the machine once fast mode has run (section 3j).
- A restart through Control-Open-Apple-Reset in fast mode has not been
  taken on hardware (a control-reset has, above).
- The `gs` line for PHI2 still assumes a 110 MHz clock; on this 105 MHz
  build its periods read 4.5 % short. (Changed in source 2026-12-30: the gateware
  reports its clk rate and the firmware divides by it, section 3s. That
  firmware has not been loaded on a card; the older one reads 4.5 % long
  on the 115 MHz build.)

## 3m. Speed control: paced at the machine's pace, and the machine's rules (2026-11-15; simulated; three placements with no violation; sc1 flashed 15:43; the first and the motor rule seen at work with an emulated Disk II; a fault of the slot 6 rule seen and the rule changed, three placements with no violation, se2 flashed 2026-11-16; a power-up with it stopped on a verify mismatch and Arkanoid locked up, cause not known)

Section 3l makes fast mode the card's normal state, and that leaves two
things wrong. "Off" is slower than the machine (section 3j: paced card
memory is the only way back from fast mode, and a paced program in
expansion RAM read every byte from the DDR3). And fast mode runs the
code between two accesses to the machine at the card's rate, whatever
that code is: a disk drive's read and write loops count cycles.

### A paced step fills its line

The near memory's lines were filled by fast steps alone: the fill hung
on the fast step's own count. A paced (native, card memory of record)
step's far read now fills its line too (`gs_accel_broker`, `nf*`): once
the data has been steady for two clks after the expansion memory lets
go, once, and not in the clk the step ends. Fast mode is untouched - the
new registers are never set in it - and so is paced mode's rule that a
socket cycle is not taken as complete until the byte is there; only the
first read of a line waits now. Every byte a line gives a paced step is
compared with the socket's, as before, so the ladder's verify seconds
now check line contents and not single bytes.

In the bench, the test program paced with 126 expansion banks:

| | before | now |
|---|---|---|
| reads that went to the expansion memory | 9,026 | 289 |
| socket cycles issued again while a byte was on its way | 4,626 | 139 |
| line fills | 0 | 614 |
| time for the 60,000 steps (native: 26.85 ms) | 28.63 ms, 6.6 % over | 26.92 ms, 0.3 % over |

And the ROM 01 boot paced (3 M steps): 2,144,414 reads, each a far read
before; now 225 line fills and 2,144,189 reads out of lines, every one
compared with the machine's byte, none different.

### The machine's speed rules

`gs_accel_rules.sv`, asked for by **register 29 bit 5**. With the bit
clear nothing changes. With it set, fast mode gives way to paced card
memory - every step a socket cycle, timed by the machine's own PHI2,
which the FPI slows or not by its own rules - while:

| | |
|---|---|
| the speed register (`$C036`) has bit 7 clear | the machine was asked for its normal speed: the Control Panel's setting, or a program's |
| the motor latch of slot 4, 5, 6 or 7 is set (`$C0n9` on the bus since `$C0n8`) and that slot's detect bit in the speed register is set | the FPI's own rule for dropping to 1 MHz |
| slot 6's motor latch is set and the 3.5 drive is selected (`$C031` bit 6) | the IWM's enable for a drive the ROM serves at the machine's fast rate by loops timed for it; the machine does not slow for it, so the first two rows do not see it |

(As changed on 2026-11-15, "The slot 6 rule changed" below. **sc0 to
sc2, and so the card, have the rule as first built:** slot 6's latch
paces by itself whatever its detect bit says, and `$C031` is not
looked at.)

The latches follow the bus as the FPI's do (any cycle the socket shows
at those addresses in banks 00, 01, E0, E1; an I/O access is a socket
cycle in every mode) and clear at /RES. The change of mode is the
broker's own, at a step boundary, a step or two after the access - the
switch the bench has always made at random points (`+mode=toggle`).
Telemetry word 10 is now `{16'h0, motor latches of slots 7-4, 00, rules
asked, slow by them, the other switches}`; the mode byte's fast bit
drops while the rules hold. (From the changed rule on, bit 7 of the
other switches is `$C031` bit 6.)

**Not among the rules:** the speaker (`$C030`: a program that times
sound with loops plays it too high in fast mode, as on any accelerator
with that option off), a linger after the motor goes off, slot DMA,
interrupts. And nothing on the machine's side can ask for a speed yet:
no Zip or TransWarp registers, no desk accessory (scoping 2.5).

**The firmware** asks for the rules with fast mode (`3B` where section
3l wrote `1B`; gateware without them ignores the bit); `gs accel rules
on|off` at run time, and `gs accel` shows the rules, the speed register
and the four latches.

### Simulated

The test program has a T27: a stretch of local code under each cause,
and one under slot 5's latch with its detect bit clear, which must stay
fast. The bench has its own instance of the rules for the hand-wired
design and compares gs_accel beside it pin for pin (so the two must
change mode at the same step), checks that a step is paced within three
steps of the rules' asking and fast again within three of their letting
go, that each cause paced a stretch, and that the fourth stretch ran
fast (260 fast steps). Eleven new runs (`q_*`, `j_rules`, `m_rules`):
with and without the copy of E0/E1, toggling, the FPI held at 1 MHz, a
warm reset, RDY stalls, `+mode=copy`, the line memory on block RAM, the
write stream compared with the other modes', and the ROM 01 boot - where
the rules paced 275,398 of the 3 M steps (the ROM runs that much of its
start at normal speed) and the run reached the same point with the same
writes as every other.

**The broker bench: 221 runs, all pass** (210 before), on the final
source. Three faults planted in copies of the source:

| planted | |
|---|---|
| a paced fill that does not wait for the expansion memory's data | 17 runs fail (a stale byte delivered) |
| the rules forget slot 6's motor | 9 runs fail |
| any motor latch paces, whatever its detect bit | **passed at first**: the check asked for one fast step in that stretch, and the first step or two after the access are fast before the mode changes. The check counts now (100 or more); 9 runs fail |

Not run again: the decode sweep, the replica, socket, arm and core
benches (nothing they build was changed), and the 32 earlier faults.

### Timing

Three placements of the final source, the committed options
(`Place_Option` 1), 105 MHz, the 0.5 ns rule:

| | setup / hold violations | worst slack beyond the rule | on |
|---|---|---|---|
| sc0 | 0 / 0 | +0.031 | a line's data into the core's P |
| sc1 | 0 / 0 | +0.035 | the near memory's index into its hit register |
| sc2 | 0 / 0 | +0.014 | the PHY's enable into the copy machine's sum |

**Three of three.** Size (sc1): 13,249 logic cells, 11,931 flip-flops,
12,755 of 69,120 logic slices, 182 of 340 block RAMs - 34 cells and 13
flip-flops more than p1.

### Flashed (2026-11-15 15:43)

sc1 written to the card's flash with the machine off, 15:39 to 15:43,
the first attempt, verified by the loader's read back. Then the
firmware of section 5 (`4691e43a…`) over the same USB port, the port's
serial number checked against the test card's first. The firmware
answers on the network with the machine off: `gs accel` reads "no
accelerator gateware seen, or the socket is not armed | setting ON",
and its usage line has `rules on|off`. The gateware has not been loaded
yet: that wants the board's power off and on.

### The first power-up (2026-11-15 15:48)

The board's power off and on, then the machine on. The console: ROM
copy on the first try, sum 7EE8, paced card memory, the same with the
copy of E0/E1, FAST. No command was typed. Three readings after it:

| when | mode | speed register | what |
|---|---|---|---|
| 15:48:36 | - | `82` | the ladder's last line is FAST |
| a few seconds on | `8A` | `02` | `gs accel`: "paced by them now"; last address 00:C0E1; fast asked, not in effect |
| 15:49:42 | `9A` | `82` | fast in effect; 33.3 M steps/s, 0.162 M socket cycles/s, 21.96 M hits/s, 0.493 M misses/s |

So something in the start-up cleared bit 7 for a stretch with slot 6's
soft switches in use, and the card ran that stretch at the machine's
pace and went back to fast when the bit was set again: the first rule,
on the machine, with nothing typed. Which code it was has not been
looked up. The last line's rates are those of section 3l's idle prompt.
No motor latch was set in any reading. The copy of E0/E1: built, whole,
verify count 0. The card memory's verify count reads 65535 (last
7F:F50F, later 00:AE16): once fast mode has run the machine's RAM is
stale by design and a step paced by the rules is compared with it, so
that count says nothing after the first fast step; before the rules it
could not move in fast mode at all. The count for E0/E1 is the one that
still means something.

### The Control Panel's speed at Normal (15:53), and fourteen mismatches not explained

Ed set the Control Panel's system speed to Normal. Read at 15:53:55 and
again at 15:55:21, the machine idle:

| | fast, 15:49 | Normal, 15:53 |
|---|---|---|
| mode | `9A` | `8A`, "paced by them now" |
| speed register | `82` | `02` |
| core steps | 33.3 M/s | 1.085 M/s |
| socket cycles for the core | 0.162 M/s | 1.016 M/s |
| PHI2 cycles | 2.449 M/s | 1.023 M/s |
| line misses | 0.493 M/s | 0.017 M/s |

The rule does what it was built to do: the card runs at the machine's
1 MHz. About 6 % of the steps are not socket cycles; a guess, not
checked, is the firmware's interrupt handlers setting the speed bit for
their own length, which the rule follows both ways.

**Not explained: the count of mismatches in the copy of E0/E1 reads 14
(last address E1:1D6B), where it read 0 at 15:49:42.** It did not move
between the two readings ninety seconds apart. The count only moves in
paced steps, so the fourteen fell between the speed bit clearing and
15:53:55: the rest of the Control Panel's session, its exit, or the
first of the idle after it. The bench holds this count at zero in every
run, the rules' runs too, and a paced pass of the whole benchmark held
it at zero on q1. ROM 01 has no long reference to E1:1D6B itself (it
has many to E1:1DB0-1DD6). What it could be, none of it checked: a line
of the copy stale after the new paced fill; a write in fast mode that
reached the copy and not the machine, or the reverse; a comparison
taken before a slow DDR3 read had answered (a false count: the step
itself waits). The core uses the copy's byte, and the machine went on
running. Until it is explained, the copy of E0/E1 with the rules is not
known to be right.

### The fourteen, narrowed (16:04 to 16:12)

A log of the counters about once a second while Ed worked the Control
Panel, and then four changes of mode by command with the machine idle
at Normal:

| what | count for E0/E1 |
|---|---|
| speed set back to Fast (Control Panel opened while paced) | 14, unchanged |
| speed set to Normal, 16:05:41 | 28 within a second |
| ... again, 16:06:44 | 42 |
| ... again, 16:07:06 | 56 |
| ... again, 16:08:01 | 70 |
| a second or less at Normal, twice (16:06:10, 16:07:03) | unchanged |
| `gs accel rules off`, then fast and `gs accel slow` four times at the idle prompt, 2 to 16 s of fast between | 70, unchanged |

Fourteen each time the Control Panel sets the speed to Normal and
leaves it there, the last address E1:1D6B each time, and none from a
change from fast to paced by itself. So it is not the change of mode
and it is not chance: some code that runs when that option is set reads
E1:1D6B, or bytes that end there, and the copy's byte is not the
machine's. The simplest reading is one byte that differs and stays
different, read fourteen times at each change of the option; opening
the Control Panel while paced and setting Fast would not show it,
because nothing is compared once the card is fast. ROM 01 has no
absolute or long reference to E1:1D6B (the Desk Manager's own variables
are at E0:1D61 to 1D74, through its data bank), so the reader has not
been found. Fast mode with the speed register at Normal (the rules not
asked) ran here for the first time, sixteen seconds at the longest,
with nothing seen wrong. Next: the monitor's verify command over E0 and
E1 with the card paced reads every byte through the comparison, which
counts the bytes that differ and so audits the whole copy.

### The audit, and the cause: RAM the copy never had (16:20 to 16:51)

Ed restarted the machine to BASIC at 16:20 (the card paced, `1A`) and
ran the monitor's dump and verify with the card paced:

| command | mismatched reads | bytes, about |
|---|---|---|
| `E1/1D60.1D6F` | 32 | all 16; the screen shows FF for each |
| `E1/0000<E1/0000.BFFFV` | 37,044 | 18,500; none above E1:9F0F |
| `E0/0000<E0/0000.BFFFV` | 9,976 | 5,000; nearly all of 0000-02FF; none above 7FFF |

Then the same lines read three ways:

| line | the machine (`0A`, mode 88) | the copy, paced (`1A`) | the copy, fast (`1B`) |
|---|---|---|---|
| E1:1D60-1D6F | 00, all | FF, all | FF, all |
| E0:0000-000F | 00, all | (counted as different) | `96 D5 8A C8 B4 AD 83 58`, twice |
| E1:0000-000F | - | - | `5C AF 00 FE 5C A3 00 FE 5C 75 00 FE 5C 69 00 FE`, the machine's vectors |

The fast path, which this build did not change, reads the same FF from
the DDR3 as the paced path: the paced fill is not at fault (a suspicion
of an hour, written to Ed, and wrong). The copy is as section 3h built
it: **there is no pass that reads the machine's RAM into it.** It holds
the writes the card has mirrored, and section 3h says so ("what the
machine's RAM held from before that reset the copy does not have: after
a power-up that is RAM nothing has written"). Where nothing has written
since the card began to mirror, the machine's RAM holds what it held
(00 in every byte looked at) and the DDR3 holds what it powered up
with (FF, or a pattern). Section 3h took it that nothing reads such
RAM. The Control Panel does: fourteen reads of E1:1D60-1D6F each time
the speed is set (which of its code, not found), and they get FF where
the machine gives 00. Whether that changed anything it did is not
known; nothing was seen.

So the 47,122 are a difference that is real and old, not a fault of the
rules or of the paced fill: x0, q1 and p1 (on main) have it in fast
mode, where nothing compares. It is a fault of fidelity all the same -
a program that reads slow RAM it has not written, and there is at least
one in the ROM, gets a byte the machine would not give. What would
close it: a pass at bring-up that reads E0/E1 below $C000 through the
socket into the copy with the core held, as the ROM image is copied
(96K slow cycles, about a tenth of a second), "whole" then meaning that
pass has run; and a bench whose machine RAM and expansion memory do not
start out equal, which is why no run has ever shown this. Not built.

Ed's question, and it sharpens this: nothing but this card's core can
write the machine's RAM, so nothing was "set" there before the
bring-up, and nothing goes wrong at a change of speed either (four
changes by command made no mismatch; the change is only when the
Control Panel reads such a byte with the comparison on). The two
memories start out different and only written bytes are made equal.
The bench's ROM 01 boot agrees that these bytes are not written: in
its three million steps the ROM writes six pages of E1 directly (00-03,
0F, 15), none of E0, and never 1Dxx. What the DDR3 holds there is
whatever it held before: the card was without power for a few seconds
only between the flash and this power-up, and the mismatches in E1 end
at 9F0F, the end of the super hi-res screen, so much of it is probably
the copy of the session before (not checked). On the machine itself
such RAM is whatever its chips came up with, which no program can count
on either; so this is a narrow difference - a program that reads slow
RAM nothing has written gets other bytes than this machine's - and not
a corruption of anything written.

The card was left at `3B` by `gs set 29 59` (the firmware's ladder in
its manual state until the next power-up), the Control Panel's speed at
Normal.

### The a2p25's Disk II in slot 5: a boot and a catalog (17:57 to 18:01)

The first drive through the rules is the a2p25's own (slot 5 by the
default map; the detect bit of slot 5 is set on this machine, the speed
register reads `82`). The Control Panel's speed at Fast, the counters
read about twice a second:

| what | mode | speed register | slot 5's latch | steps |
|---|---|---|---|---|
| the prompt, before | `9A` | `82` | 0 | 33.5 M/s |
| `PR#5`, twenty seconds of drive | `8A` | `02` | 1 (0 in four readings between) | 1.0 M/s |
| after it; it booted | `9A` | `82` | 0 | 33.5 M/s |
| `CATALOG`, a second and a half | `8A` | `02` | 1 | 1.0 M/s |
| after it; it listed | `9A` | `82` | 0 | 33.5 M/s |

Both read correctly, paced at the machine's 1 MHz for as long as the
drive ran and fast again by themselves. **But neither isolates the
motor rule:** the speed register read normal in every reading with the
motor on. The machine's software clears the bit itself. ROM 01 does it
before it enters the firmware of a slot set to "Your Card" (FE/9C9x:
the slot's bit of SLTROMSEL, then `TRB` of `$80` on `$C036`; the boot
path the same at FF/BACD, set again at FF/BA4E), and something did it
again for the catalog (which code, not looked for; the Disk II firmware
of `hdl/disk/diskii.hex` has no reference to `$C036`). So for a Disk II
in a slot the first rule already covers what was run, and that the ROM
uses the bit on purpose to run card firmware at 1 MHz is an argument
for the first rule as built. (At the BASIC prompt with the speed at
Normal the bit reads set in about a third of the readings: the ROM's
text firmware saves it, sets it and restores it, FF/CB8C.) A boot the
same way with the speed still at Normal, earlier, also read correctly:
the disk's timing holds in paced mode.

**A fault of the slot 6 rule, found by reading (seen on the machine
at 20:05, next section).** The rule paces on slot 6's latch whatever the detect bit
says, for the 3.5 drive. The a2p25's hard disk card sits in slot 6 by
the default map and its register 9 is the unit's size
(`hdl/disk/hdd.sv`, read by the card's ROM in a ProDOS STATUS call):
a read of `$C0E9`. That sets the latch, and the card is then paced until
something touches `$C0E8`, the data register - the next block read.
The latch for slot 6 has not read set in any log of today. What the
rule should ask instead: slot 6 like the other slots, by its detect
bit, and the 3.5 drive by what selects it (`$C031` bit 6), which the
replica does not track yet. Not built.

### Four reads from the monitor: the motor rule alone, and the slot 6 fault seen (20:05)

To take the speed bit out of it, the latches were set by hand from the
monitor at the DOS prompt of the same boot, the Control Panel's speed
still at Fast, the counters read about twice a second:

| read | what it is | mode | speed register | latches (slots 7-4) | steps |
|---|---|---|---|---|---|
| before | | `9A` | `82` | 0 | 33.6 M/s |
| `C0D9` at 20:05:09 | slot 5's motor on | `8A` | `82` | 2 | 1.02 M/s |
| `C0D8` at 20:05:16 | slot 5's motor off | `9A` | `82` | 0 | 33.6 M/s |
| `C0E9` at 20:05:27 | the hard disk card's size register | `8A` | `82` | 4 | 2.6 M/s |
| `C0E8` at 20:05:35 | its data register | `9A` | `82` | 0 | 33.7 M/s |

**The motor rule works by itself.** With the speed register at `82` in
every reading, slot 5's latch paced the card for the seven seconds it
was set (fifteen readings) and the card was fast again within half a
second of the read that cleared it.

**The slot 6 fault is real.** One read of `$C0E9` set slot 6's latch and
the card stayed paced for the eight seconds until `$C0E8` was read
(sixteen readings). Nothing else on this machine would have cleared it:
after a ProDOS STATUS call to the hard disk the card is paced until the
next block read. The fix is as written above and is not built.

The two paced stretches ran at different rates, 1.02 M and 2.6 M steps
a second. That fits the machine's own pace in each: the machine slows
itself to 1 MHz for slot 5's motor (its detect bit is set) and does not
for slot 6's latch (its detect bit is clear), so the second stretch was
paced against a machine still at its fast speed. Socket cycles were not
counted in this log, so that is a reading of the step rate and not a
measurement of the machine. The count of E0/E1 mismatches did not move
(47122, section above).

### The slot 6 rule changed (2026-11-15, 20:10 to 23:00): simulated; the first round two placements of three, the round with the copy's repair three of three; se2 flashed 2026-11-16

**The change.** Slot 6's latch is one of four now: it paces with its
detect bit (`$C036` bit 2), as the FPI has it, and with the 3.5 drive
selected (`$C031` bit 6), and not by itself. The replica tracks
`$C031` bit 6 (written in an I/O bank, cleared at /RES) and shows it as
bit 7 of its switch byte, so nothing has a new port. Three source
files: `gs_accel_rules.sv`, `gs_mmu_replica.sv`, one line of
`gs_accel.sv`.

**Why the 3.5 drive by its select bit.** ROM 01's 3.5 driver, on entry
(FF/5DB3): `LDA $C036`, `AND #$FB`, `ORA #$80`, `STA $C036`, then `LDA
#$40`, `STA $C031`; the IWM's enable (`$C0E9`) is read a few
instructions later in the same routine. On the way out (FF/5644): `BIT
$C0E8`, `STZ $C031`. So the ROM itself takes slot 6's detect bit away
and asks for the fast speed before it touches the drive - the machine
does not slow for a 3.5 drive and the first two rules cannot see one -
and the select bit is set for exactly the call. Read from the ROM
image; **no 3.5 drive has been run**, and a driver that is not the
ROM's (GS/OS's) has not been read.

**Simulated.** T27 has six stretches now: the speed register normal;
slot 6's latch with nothing else (must stay fast: the hard disk's
case); the same with `$C031` = `$40` (paced); `$C031` cleared again
(fast); slot 6's detect bit (paced); slot 5's latch without and with
its detect bit. The bench asks that each of the four causes paced a
stretch as the only cause, and counts the fast steps under a latch with
no rule (slot 5's 260, slot 6's 518; 100 or more wanted of each). The
replica's bench has the bit in its reference model, with directed
facts and in the random sequences (6 M checks for each ROM, none
failed).

**The broker bench: 221 runs, all pass**, on the committed source
(`ba398b71`). The first run of it had one failure, `c_recopy`, and not
of the rules: the longer test program moved the second ROM copy so
that a RDY stall fell on the last idle cycle of the hold. The card
then issues the park address (`FF0000`) while the stalled cycle
(`FE0000`) repeats on the bus with the bank byte not driven again -
right, and as it always was - and the bench's FPI, which keeps the
bank through a stall, called the next cycle `FE0000` and found nobody
owed it. The bench knows that case now.

Five faults planted in copies of the source, the program suite and
the replica's bench on each:

| planted | |
|---|---|
| the rule as first built (slot 6's latch paces by itself) | 9 runs fail: 1 fast step in the hard disk's stretch |
| the 3.5 select ignored by the rule | 11 runs fail |
| slot 6's detect bit ignored | 9 runs fail |
| `$C031` never tracked | 9 runs fail; the replica's bench fails (1.5 M checks) |
| `$C031` tracked from bit 7 | 11 runs fail; the replica's bench fails |

**Timing, the first round: not closed.** Three placements of `ba398b71`, the committed
options, 105 MHz, the 0.5 ns rule:

| | setup / hold violations | worst slack beyond the rule | on |
|---|---|---|---|
| sd0 | 0 / 0 | +0.024 | the near memory's tag into its hit register |
| sd1 | **19** / 0 | **-0.231** | the same path; the other eighteen are the line memory's and the broker's usual ones |
| sd2 | 0 / 0 | +0.003 | a line's data into the line memory's address |

**Two of three.** None of the nineteen paths is of the rules or of the
new bit; they are the paths every placement of this build has been
measured on. What it says is what the margins of sc0 to sc2 (+0.031,
+0.035, +0.014) already said: this build closes by hundredths of a
nanosecond, and a placement can land on the other side. With
`Place_Option` 1 that is eight clean placements of nine (p0 to p2, sc0
to sc2, sd0 to sd2). By the rule this page keeps - three of three of
the final source - sd is not a closed build, and another draw of three
would not make it one. sd0 and sd2 are each a placement with no
violation and are kept; neither is flashed.

**Found beside it, older than it, not fixed: a ROM copy that begins
under a RDY stall takes its first byte from the wrong bank.** The hold
begins at a step's end; in fast mode an idle cycle (a read of
`FF0000`) is on the bus then. If RDY is low at that cycle's fall the
PHY repeats it, with the address lines as the broker now gives them
(`FE0000`: the same low sixteen bits) and the bank byte not driven
again, so the bus reads `FF0000` once more - and the broker, which has
marked the repeat as the copy's first read, hands that byte to the
copy as the byte of `FE0000`. Made to happen in a scratch copy of
`ba398b71` (the bench stalls the cycle the second copy is asked in):
six runs of eight end with one byte of the image different and the
sum one off; the two others began their hold after a cycle of the
core's own. The suite never does it (its stalls and its copy request
come from one loop, never together: sixteen copies under stalls every
2 to 7 cycles, none wrong). It needs a copy asked for from fast mode -
the power-up copy is asked for in native mode, where the cycle before
the hold is the core's own and has completed - and RDY low on that one
cycle, which on this machine is a slot card's doing; and the
firmware's check of the sum would see it. In every build with the ROM
copy up to sd.

**Repaired (`42b046a0`).** The broker's mark of a cycle as the hold's
is not taken again when the PHY repeats a stalled cycle: the repeat
stays the park read it was, its byte goes to nobody, and the copy's
first read is the next cycle, with its own bank byte. One line of
`gs_accel_broker.sv`. The bench has the stall as an option
(`+holdstall`: RDY low on the cycle the second copy is asked in), four
runs with it - two on the line memory, the board's configuration - and
each must count a hold that began under a stalled idle cycle (of ten
start points tried on the line memory seven are one; the suite uses
two). The bench also takes a stalled cycle's repeat for the cycle it
was, which replaces the correction for `c_recopy` above; the idle
check is as strict as it was.

**The broker bench: 225 runs, all pass**, on `42b046a0`; the four
runs each with one such hold and the image identical. Three faults
planted in copies of it:

| planted | |
|---|---|
| the repair taken out | 4 runs fail: the four with the stall, and no other |
| the mark dropped at every repeat (a stalled read in the middle of a copy too) | 22 runs fail |
| the slot 6 rule as first built, again | 9 runs fail |

**Timing, the round of the final source: three of three.** Three
placements of `42b046a0`, the committed options, 105 MHz, the 0.5 ns
rule:

| | setup / hold violations | worst slack beyond the rule | on |
|---|---|---|---|
| se0 | 0 / 0 | +0.022 | the PHY's clock toggle into the broker's far-bank copy |
| se1 | 0 / 0 | +0.029 | a line's data into the line memory's address |
| se2 | 0 / 0 | +0.039 | the PHY's clock toggle into the record of the issued address |

Closed by the rule of this page, and by no more than the others: the
margins are hundredths of a nanosecond, and sd1 of the round before -
the same logic but for one line - missed by 0.231. With `Place_Option`
1 that is eleven clean placements of twelve. Size (se2): 13,255 logic
cells, 11,932 flip-flops, 12,666 of 69,120 logic slices, 182 of 340
block RAMs - 6 cells and 1 flip-flop more than sc1.

### se2 flashed (2026-11-16 07:22 to 07:26)

se2 written to the card's flash over USB with the machine off, the
first attempt, verified by the loader's read back. The one probe on
USB had the test card's serial number, and the file written had se2's
sha256 (section 5). The firmware is as it was (`4691e43a…`): the
change needs none. **The gateware has not been loaded yet, and nothing
of this build has run on the machine:** that wants the board's power
off and on, then the ladder to fast mode, and the four reads of the
section above again - `C0E9` must leave the card fast now, `C0D9` must
still pace it.

### A power-up with se2: the bring-up stopped on a verify mismatch, and Arkanoid locked up (2026-11-16, read 19:57 to 20:03)

Ed, at the machine without a log running: Arkanoid, launched by
accident, locks up "with the accelerator on"; the machine was left in
that state. What the card said, read over telnet and changing nothing:

- **The card was not accelerating.** The firmware's console for this
  power-up: ROM image valid, sum 7EE8; card memory at the machine's
  pace; the same with the copy of E0/E1; then `ACCEL: VERIFY MISMATCH
  AT 01:FBC3 (6) - ON SOCKET BYTES`. Mode 80 since: every step a socket
  cycle, every byte the machine's (2.54 M steps and 2.54 M socket
  cycles a second). The first second of card memory passed; the count
  moved in the second with the copy of E0/E1, and it is the main count
  (banks 00/01 and expansion RAM), not the copy's (0).
- So six reads in that second gave the core the card's byte where the
  machine's differed, the last at `01:FBC3`. Which of the two was right
  is not known, nor the other five addresses, nor the bytes: the
  telemetry keeps the last address and the count.
- The event log has one power-up and no reset after it. If the step
  counter has not wrapped, the core began to run at about 19:54:40,
  three minutes before Ed's message; the counter wraps every 28
  minutes, so that is not certain.
- At 20:03 the program is not stopped: 120 samples of the bus address
  are 81 in bank 02 and 37 in bank 01, about half of them in
  `02:8000-81FF` and `01:8000-81FF`, the rest spread over both banks;
  none in E0/E1 or at `$C0xx`. The replica's switches then: shadow 57
  (I/O and language card shadowing inhibited in banks 00/01), speed
  register 92, state register 0C, all four motor latches set.

Not known: whether Arkanoid was running when the count moved (it would
have to be the boot disk, or started within seconds); whether the lock
up comes from those six bytes, or happens on socket bytes with no card
memory at all (which would make it older than this section); whether
sc1 or p1 does the same. A mismatch of the main count in a bring-up is
new on this card: every earlier power-up with the ladder read 0, but
none of them is known to have had this program in the two verify
seconds. The source differs from sc1's in the speed rule, one tracked
bit of `$C031` and the copy's first byte under a stall; none of that is
in the path of a read in paced card memory, and that is reading, not a
test.

**Two more runs, with a log (20:08 and 20:26).** The build stamp read
from the card is `20261115224949`: se2 runs. The disk in use boots
straight into Arkanoid (Ed; the first run had started it later, from
something else).

- *Power cycle, 20:08.* The core runs from 20:08:14 and the game is
  loading within two seconds (shadow `1E` by 20:08:16.5). Copy done
  20:08:17, sum 7EE8; card memory on at 20:08:18.08; by 20:08:18.52 the
  count is 4, last `02:000B`, and the firmware is back on socket bytes.
  Not the first run's address. The game loads on socket bytes for 70 s
  (the speed bit and the language card switching as a loader's would),
  sets shadow `57` and speed register `92` at 20:09:30, all four motor
  latches read set at 20:09:31, and nothing changes after that: locked,
  in its attract mode (Ed). The bus profile is the first lock's.
- *Control-Open-Apple-Reset, 20:26:50* (the firmware does nothing at a
  reset: mode 80 throughout, the count still 4). The whole load again
  on socket bytes, shadow `57` / `92` at 20:28:06.9, the latches set by
  20:28:08.2, locked at the same place (Ed).

**So the lock does not need card memory.** In the second of these runs
no byte of the card's reached the core between the reset and the lock
(the machine's RAM was not cleared between them, but the game loads
itself again). What is left: the core, the broker's native mode and the
PHY as this build has them; this placement of them; or something
outside the card. Not separated. The verify mismatches are a second
fact, not explained either: two power-ups of se2, two addresses
(`01:FBC3`, `02:000B`), where every power-up of the earlier builds read
0 - none of them with this disk.

**A gap in the speed rules, seen in passing.** The motor latches take
`$C0n8/9` in banks 00 and 01 whatever the shadow register says. With
its bit 6 set there is no I/O in those banks, only RAM, and Arkanoid
sets the four latches that way; with a detect bit set in the speed
register (it leaves `92`: slot 5's) that would pace the card in fast
mode until the same RAM at `$C0n8` is touched. Not fixed, and not the
lock: the rules do nothing on socket bytes.

**Left for the night (20:41).** se2 on the card. **The card's saved
setting is OFF** (`gs accel off`, set at 20:10 for a run that was not
made as planned): the next power-up stays on the machine's own bytes
with register 29 never written. `gs accel on` with the machine running
and the ladder stopped runs the ladder at once, so it was not set back
under Ed's hands; set it back with the machine off. The beside-card
a2p25 has the hard disk fix (Ed), not the Mockingboard build. Two
tests are open, neither made: Arkanoid started with the card in paced
card memory by hand (`gs set 29 10` at an idle prompt) and the verify
count logged up to the lock - 0 clears the socket's data path, a moving
count names the RAM that differs from what the core wrote; and sc1
flashed back with the same disk, then se0, to tell this build from the
ones before and source from placement.

**A fourth lock, with the setting off (2026-11-21, read 08:30 to
08:40).** Ed booted the same disk with the card as it was left and
Arkanoid hung as before. Read without changing anything: `ACCEL: OFF BY
SETTING`, **mode 00** (no ROM image, no ROM copy made, sum 0000), every
verify count 0, the socket armed by the automatic sequence as in every
run. Register 29 was never written in this power-up. The lock is the
same one: shadow 57, speed register 92, state 0C, all four motor
latches set, 2.546 M socket cycles a second, and of 200 bus samples 64
in `02:8000-81FF` and 34 in `01:8000-81FF`, the rest spread over banks
01 and 02, none in E0/E1 and none at `$C0xx`. So the lock needs nothing
of the accelerator beyond what every power-up of this build does: the
F65C816 core stepping on socket cycles through the broker and the PHY.
The first open test above (paced card memory with the verify count)
no longer bears on the lock; it still bears on the two verify
mismatches. `01:8000-81FF` is super hi-res pixel memory (lines 153 to
156) and super hi-res shadowing is on in shadow 57, so the program may
be drawing there from bank 02; that is a reading of the addresses, the
program has not been read. What it is waiting for is not known. Still
not known: whether this disk runs on this machine with its own CPU, and
whether any earlier build of the card runs it.

**The scratch directory was emptied by the system between 11-16 and
11-21** (macOS clears files under `/tmp` that have not been read for
three days; every directory is there, no file is). Gone: the kept
bitstreams of every round (p1, p2, sc0 to sc2, sd0, sd2, se0, se1), the
test card's firmware binary, the logs named in this page, and the
telnet helpers. se2 is on the card and in `impl/pnr`. A build before
se2 for the second open test has to be made again from its commit, and
its placement will not be the one that was measured. Bitstreams to keep
go beside the others in `boards/a2mega/impl/pnr` from here on, as
`a2mega_accel_138B_<round>.fs` (that pattern is ignored by git).

**p1 locks too (2026-11-21, 16:40 to 17:00).** p1 was built again from
its commit (p1r, section 5: the report repeats p1's to the last figure)
and flashed with the machine off; the stamp read from the running card
is `20261114213411`. Ed booted the same disk with the setting still
off: Arkanoid hung at the same place. Read: mode 00, verify 0, shadow
57, speed register 92, state 0C, 2.542 M socket cycles a second, and of
200 bus samples 69 in `02:8000-81FF` and 36 in `01:8000-81FF`, none in
E0/E1 or at `$C0xx` - the lock of se2 to the sample counts. (The motor
latches read 0: p1 has no speed rules.) So the lock is not of the speed
control, the slot 6 rule, the copy's repair or se2's placement: the
build that was benchmarked and merged has it. What is left is what p1
and se2 share - the F65C816 core, the broker's socket steps, the PHY -
or something outside the card. One thing not yet tried on hardware and
in Arkanoid's path: the program inhibits I/O and language card
shadowing (shadow bit 6), and a machine in that state gives a vector
pull ROM only if its FPI reads the socket's VP pin, which the card
drives through U15 (`gs_socket_65816_scoping.md` section 3.3 took the
motherboard not to use VP; the S7 scoping page, decision 13, left it to
be checked). That is a suspicion; no vector pull of this program has
been seen. Not known still: whether the disk runs on this machine with
its own CPU. p1r is on the card, the setting off; se2 is in
`impl/pnr` as the default file and by name.

### Not done, not known

- **No write, no real drive.** The drive read through the rules is the
  a2p25's emulated Disk II (a boot, a catalog, and the latches set by
  hand); nothing has been written through them, and
  the bench's machine has no drive. The latches and the detect bits are
  as the MiSTer core's model of the FPI has them (`clock_divider.v`:
  tracked whatever the detect bits say, gated by them); slot 6 holding
  without its detect bit is this card's own, for the 3.5 drive. A real
  5.25 or 3.5 drive is the test, with a disk that can be lost.
- **The changed slot 6 rule and the copy's repair have not been seen
  at work on the machine** (se2 is in the card's flash since 2026-11-16
  07:26; the one power-up read with it never reached fast mode, the
  subsection above). With sc1, a ProDOS STATUS call to a hard disk
  card in slot 6 left the card paced until the next block read; that
  se2 does not is simulated, not seen. The 3.5 drive's rule is from
  reading the ROM: no 3.5 drive has been run, with either rule.
- **An open choice: the first rule.** Scoping 2.5 says the speed
  register's normal setting paces the card ("the Control Panel's
  Normal/Fast setting keeps meaning what it means"), and that is what is
  built. The MiSTer core's accelerator model says the opposite of the
  real cards: a ZipGS or TransWarp GS stays fast with bit 7 clear and is
  slowed through its own registers, and the Zip's desk accessory clears
  the bit in its speed test expecting the card to stay fast. As built,
  the Control Panel's speed setting is an off switch on the machine's
  side (Normal: 1 MHz, as on a stock machine) and code that drops to 1
  MHz to count cycles gets what it asked for; a program that clears the
  bit and expects an accelerator to ignore it loses its speed until it
  sets the bit again. Which a TransWarp GS does is Ed's to say; making
  the first rule a request bit of its own is a small change and a new
  timing closure.
- Paced mode at the machine's pace is the bench's figure; the benchmark's
  base pass in paced mode on the card is the measure (section 3j's was
  1.4 to 1.6 times the machine's on four tests).
- A ROM 3 machine; the speaker; anything the machine itself can set.

## 3n. A trace of the socket's cycles, to read Arkanoid's lock (2026-11-21; simulated; three placements with no violation; not flashed)

Section 3m ends with the lock on two builds, in mode 00, and nothing
that shows what the program is doing when it stops. The telemetry has
one bus address at a time. This build puts the S6 bench's bus trace
back, deeper, in the accelerator's clock domain.

**What it is.** `hdl/twgs/gs_accel_trace.sv`, in `gs_accel` under its
`TRACE` parameter, on in a project of its own:
`a2mega_accel_138B_trace.gprj` (the accelerator-only project's sources
with `hdl/accel_only/accel_trace_defines.v`; `Place_Option` 1 as that
project). A ring of 8,192 entries in block RAM, one for a cycle the core
had on the socket: bank and address as the broker issued them, R/W, VP,
VPA and VDA from the issue, and the data pads and /IRQ as the broker's
PHI2-fall flops had them at the fall that ended the cycle. Local steps
of fast mode are not socket cycles and are not in it. It only reads:
the one change in the design it sits in is two outputs on the broker,
the PHI2-fall flops of the data pads and /IRQ, so that no second set of
flops hangs on the pads. The source of se2 is otherwise as it was; the
project without `ACC_TRACE` synthesises as before (checked; not placed
again).

**What is kept and when it stops** is set through window registers 29
to 31 under keys of their own (31 = 50, 51, 52; the accelerator's
requests are the same registers under A5, so the setup is for a card
that is not asked for card memory - mode 00, as the lock is): every
cycle, opcode fetches, vector pulls, or vector pulls and the opcode
fetches that do not follow the one before; a trigger that stops the
ring a chosen number of kept entries later - an opcode fetch at an
address, any cycle at an address, a vector pull with shadow bit 6 set,
or 131,072 cycles with none in an I/O page (what the lock looks like
from outside). CTRL bit 3 (`gs freeze`, `gs run`; `gs trace` sets it)
stops it by hand. At power-up it keeps every cycle and has no trigger,
so a machine that has locked needs only `gs freeze`.

**Read** with the firmware the card has: `gs trace` shows telemetry
words at lines 0 to 31 as before (15 to 17 are the ring's state) and a
page of 32 entries at lines 32 to 63, oldest first, in the S6 trace's
form; its STALL column reads "/IRQ low" and BE0 "vector pull". `gs`
shows the ring standing still and the trigger fired where the S6 trace
showed them. `boards/a2mega/tools/gs_trace.py` does the setup, reads
the whole ring over telnet (256 pages) and lists it as 65C816
instructions with the data cycles beside them.

**Simulated.** The module's own bench (`hdl/twgs/sim/trace`): a
program-shaped stream of 593,357 cycles against the bench's model of
the filter, the triggers and the ring, 64,000 entries read back through
the page and index, no difference; eight planted faults (the flow test's
window, the count after the trigger, the quiet count by one, the oldest
entry's place, the entry taken two clks late, the slot key without its
sixteen clks, the I/O test without bit 6, /IRQ stuck) each fail it. The
broker bench with `gs_accel` and its trace beside the hand-wired design
(`b105_2a`, six runs: native, paced, fast, toggling, a reset in a
write, RDY stalls): about 350,000 entries compared with the cycle the
machine's side of the bench latched - no difference - and gs_accel's
pins equal to the design's in every clk as in every such build. The
whole regression with the six: **231 runs of 231 pass**, the ROM 01
boots and the test program at the same points with the same write
streams.

**Timing: three placements of three with no violation** on any clock
(105 MHz, the 0.5 ns rule as committed):

| placement | setup | hold | worst slack beyond the 0.5 ns | the tightest path |
|---|---|---|---|---|
| tr0 | 0 | 0 | +0.011 | the microcode row into the broker's internal-I/O flag |
| tr1 | 0 | 0 | +0.010 | the near memory's index into the broker's `nh_dq` |
| tr2 | 0 | 0 | +0.017 | the PHI2 high-time counter into its telemetry register |

No tight path is the trace's. 13,587 logic cells, 12,267 flip-flops,
201 of 340 block RAMs (tr2): 19 blocks are the ring. The socket's pin
flops are where they were (61 I/O logic cells, as p1 and se2).

**What it has not done.** It has not run on the card. The trace shows
what the core issued and what the pads read at the fall; it is not an
instrument on the pins themselves, and a fault between the pin flops
and the motherboard would show only by what the machine answers.

### tr2 on the card: what the lock is (2026-11-21, 18:10 to 18:50)

tr2 flashed 18:08, its stamp read from the card; Arkanoid hung on it as
on se2 and p1r, the setting off, mode 00. Five captures, each after a
Control-Apple-Reset, in `boards/a2mega/captures/arkanoid_1121/` (not
committed: the program's code is in them).

**The lock is one loop, and a real CPU would not leave it either.** At
`02:80C8`, data bank 01, direct page 1B00: ten pairs of `LDA $93A0,X` /
`STA $93A0,X` (rows `$93A0` to `$9940`, 160 apart: super hi-res lines
185 to 194 of bank 01, each word read and written in place so that the
shadowing just switched on puts it on the screen), then `DEX`, `DEX`,
`CPX $B0`, `BCS $80C8`. It is entered with X = `$B0` + `$BA` - 2 and
runs while X >= `$B0`. `$B0` holds 0000: the carry is then always set, X
passes zero and the loop sweeps `01:93A0+X` with the 24-bit carry into
bank 02 for ever (the samples "in banks 01 and 02" of section 3m). The
strip is the paddle's: 18 bytes wide (`$BA` = 12), its left edge taken
from `00:1BB2` by `LDA $B2` / `STA $B0` at `02:6EC9`.

**What the captures show of the way in.**
- The frame that locks begins normally: the game waits for the vertical
  blank by polling `$E1C019`, sets the border, runs its objects, draws
  the ball (new column 38, old column 08, line B5) and refreshes two
  strips through its routines at `02:6D52` and `02:6D6C`, which write
  the shadow register 1E or 57 and the speed register 82 or 92 around
  each. Every I/O cycle in it is one of those, with the values the
  program wrote: no soft switch answers wrongly in that frame.
- `00:1BB2` is 0000 from the first instruction of that frame.
- About half a second earlier (the first access to `00:1BB2` after the
  game starts; the ring stopped on it) the game's own start-of-round
  code at `02:D88B` writes 0030 there and draws the paddle at column
  30. The ball's new column 38 in the frame that locks is that paddle's.
  So between that frame and the one that locks something writes zero
  to the paddle's column, or the code that keeps it is not run as on
  the machine's own CPU. Not yet seen.
- Interrupts are taken and the machine answers them rightly: 11,721
  vector pulls in one boot and game, every one `00:FFEE` or `00:FFFE`
  answered `C074`; the reset's `00:FFFC` answered `FA62`; the vector
  pull flag low on each. One interrupt read in full: taken at the
  vertical blank inside the polling loop, through `E1:0010` into the
  ROM at `FF:B7CC` and back by RTI to the instruction it left. (The
  suspicion of section 3m about VP is withdrawn.) In the frame that
  locks /IRQ goes low at the vertical blank and is not taken: the game
  has patched `SEI`, `RTS` into the end of its shadow routine
  (`LDA #$6078` / `STA $026D66`), so that is the I flag, not the core.

**The zero is the mouse's, and the ROM says there is no mouse
(capture 6, 18:57).** The ring stopped on the next access to `00:1BB2`
after the write of 0030 (`gs_trace.py arm --when-speed 92 --again 1`).
It is the routine at `02:6EC9` again, called fifty times in a row
(`LDX #$0032` at `02:652E`), this time with `$2E` = 0: it pushes three
zero words and calls the toolbox, `LDX #$1703` / `JSL $E10000` -
Miscellaneous Tools, ReadMouse. The dispatcher (`FE:00AF`) finds the
function at `FE:9964`; that calls `FE:9B6A`, which reads `$E100E0`,
finds bit 7 set (80) and returns carry set with X = 0309; the call
leaves through the error exit (`FE:FF90`, `FF:BF0B`) with A = 0309,
the three result words still zero. 0309 is the Miscellaneous Tools'
"device not connected". The game does not test the error: it pulls the
status (0000), stores zero in `$B6`, pulls the two positions, and
`STA $D0` / `LSR A` / `STA $B2` puts 0000 in the paddle's column -
fifty times. The next frames refresh the strip from column 0 and the
loop of the first capture never ends.
   So every cycle the card ran is what a 65C816 does with what the
machine gave it, and the lock follows from one answer of the ROM: no
mouse. Whether that answer is right - whether a mouse is plugged into
this machine, and whether the ROM finds one when the machine's own CPU
boots it - is not known here; it is the next thing to learn, and it
decides whether this is the card's at all. If no mouse is connected the
game would lock the same way on the machine's own CPU. If one is, the
ROM's flag at `$E100E0` is the thing to follow: it is set at boot, by
the ROM's search for the mouse through the keyboard micro.

**With the mouse port switched on in the Control Panel (Ed), the same
(19:40 to 19:50).** Ed: a mouse is connected; slot 4 had been set to
Your Card; set back to the mouse port and the machine power-cycled, it
hangs the same. Capture 7 is capture 6 again, cycle for cycle:
`$E100E0` = 80, ReadMouse = 0309. Capture 8 (the ring stopped on the
first cycle at `00:C4FB`) is the ROM's search for mouse firmware
(`FF:A25B`): for each slot page C1 to C7 it compares four bytes with a
table at `FF:FB67`; at offset FB it wants D6 and reads 4F, 00, 95,
**A0**, 00 in slots 1 to 5 - slot 4's byte is not the mouse firmware's.
And the card's copy of the slot register (`$C02D`, telemetry word 9)
reads **F0**: slots 4 to 7 are all still "Your Card" as the machine's
register was last written. So the ROM searched a slot 4 that is still
switched to the card side, found no mouse firmware there, and said so;
the a2p25 answering or not in slot 4 does not enter into it (Ed set it
to empty there for one more run: the same hang).
   What is not known: why the register still says Your Card after the
Control Panel was changed. Either the change is not what the Control
Panel now shows, or it was not kept (the battery RAM is written through
the clock chip's serial port at `$C033`/`$C034`, by the ROM, on leaving
the Control Panel) - and if it is not kept with this card in the
socket, that is a fault of the card's to find. The write of `$C02D` at
boot has not been captured yet.

**Closed (Ed, 2026-11-21 evening).** The mouse port setting had not
been saved the first time; set and saved, the machine restarted,
Arkanoid no longer locks. Slot 4 had been switched to Your Card for a
program that needs a Mockingboard (Nox Archaist), and Arkanoid was
tried after it. So: slot 4 on the card side, no mouse firmware for the
ROM to find, ReadMouse answering "device not connected", a game that
does not test for it, a paddle at column 0 and a loop that cannot end.
It would lock the same way on the machine's own CPU with that setting.
The card ran every cycle of it rightly, and the battery RAM is not in
question: the setting had not been saved.
   What stays open from section 3m is not of this: the two verify
mismatches of the bring-up on se2 (`01:FBC3`, `02:000B`), and the speed
rules counting `$C0n9` in banks 00/01 while I/O shadowing is inhibited,
which this game does in every frame - to be fixed before it is run in
fast mode.

**What the trace turned out not to have.** VPA and VDA at the socket
are both 1 for every cycle that is not internal (the broker issues
them so; only the substituted I/O cycle differs): the trace cannot
tell an opcode fetch from data, its "opcode" filter keeps every
non-internal cycle, and its opcode trigger is the any-cycle one.
`tools/gs_trace.py` lists by the order of the addresses instead, with
the register widths followed from REP, SEP and pulled P bytes; the
8,192 cycles of each capture list with no instruction out of step. The
VP flag, R/W, the address, the data and /IRQ are as the bench has them.
And `gs`'s `last_addr` is three bytes read at different times: its bank
and address can be of different cycles ("01:8000-81FF" in section 3m
was that, and "lines 153 to 156" there is wrong).

### The speed rules where I/O shadowing is inhibited, and a path that had two clks all along (2026-11-21 evening; simulated; three placements with no violation, tv0 to tv2; tv1 flashed 2026-11-22, not yet loaded)

The gap of section 3m: `gs_accel_rules` moved a slot's motor latch on
any socket cycle at `$C0n8`/`$C0n9` in banks 00 and 01, also while the
shadow register's bit 6 has taken I/O out of those banks and the
address is RAM. Changed: banks 00 and 01 count only while bit 6 is
clear (`shadow6_i`, the replica's register); E0 and E1 as before.
   What the gap was worth, found while testing it: in fast mode that
RAM is the card's own and the access is not a socket cycle, so the
rules never saw it - Arkanoid in fast mode would not have been paced by
it. It bites while the card runs at the machine's pace (the speed
register at normal, or another rule): every cycle is then on the
socket, the old rule set the latch from RAM, and with that slot's
detect bit set the card stayed paced after the program asked for fast.
   Bench: T27 has a stretch for it (I/O shadowing inhibited, normal
speed, a write and a read of `$C0D9`, then fast with slot 5's detect
bit), and the bench fails a run in which that cycle is not seen on the
socket or the latch has moved. **231 runs of 231 pass**; with the old
rule planted the +rules runs fail on it ("slot 5's motor latch set by
RAM at $C0D9"). The stretch moved the test program's steps: the two
runs that need a recopy to begin under a RDY stall (`l_recopy_hs`,
`l_recopy_hs2`) are at steps 20020 and 20115 now, found by a sweep.
   Timing, in the trace project (section 3n's, with this change):
**ts0 no violation (+0.039), ts1 no violation (+0.016), ts2 63 setup
violations (worst -0.548, the near memory's index into the broker's
`nh_dq`)**. Two of three is not a closed build by the rule of section
3k, and none is flashed. The change itself is one term in a registered
compare; the path that failed is the one that has been tightest or
failing in other rounds (sd1, tr1), and is where a closure that does
not hang on the placement has to be made. With `Place_Option` 1 the
count is now sixteen placements of eighteen without a violation.

**The path that failed ts2 was held to one clk and has two.** `nh_dq`,
the near memory's hit from the full decode, is used from a step's third
clk, and the constraints say so for what reaches it from the step
registers, the memory-map switches and the near memory's read port:
two clks each. The launch's index, `nl_idx`, is a step register too -
loaded when the core steps - and on its way to `nh_dq` through the
compares with the write, fill and launch-clk indices it was left at one.
That path failed sd1 and ts2 and was the tightest of tr1 and ts0.
`gen_sdc.py` now gives it the two clks, from `nl_idx` alone: the other
indices on that path and `nl_ok` move in the step's first clk and keep
one. No logic changed.
   The premise, tested and not taken from the comment: with `nh_dq`
inverted in the clk after a step's first, in a copy of the broker, 202
runs of 202 pass (nothing reads it there); inverted in the third clk
instead, 129 fail.
   Before that, a change of the logic was tried and dropped: the three
compares made a clk ahead and registered (the bench comparing them
with the registers in every clk, 231 of 231, a planted stale compare
failing 159 runs). The compare made in the clk of a step is then on
the end of the core's next address, which comes from the near memory
through the core with its two clks already spent: tu0 to tu2 failed by
8 to 10 ns on exactly that. Nothing of it is in the source.
   **Timing with the constraint: three placements of three with no
violation** - tv0 +0.027 (the launch's index into `fh_c`), tv1 +0.036,
tv2 +0.006 (a line's data into the core's P). The source is that of ts0
to ts2 with the one constraint; its regression is theirs, 231 of 231.

**tv1 flashed (2026-11-22, 08:57 to 09:01).** Written to the card's
flash over USB with the machine off (the card's own report before it:
the machine's clock stopped), first attempt, read-back verified; the
card checked by its USB serial number and the file by its sha256
before. Not yet loaded: the card has not been power-cycled, the stamp
is not read from it, and nothing has run on it. The saved accelerator
setting is still off. **Later the same morning:** the card power-cycled
(Ed), the stamp read from it is `20261121223112`, tv1's; then, on Ed's
word and with the machine off (the card's report: clock stopped, reset
held, socket off), `gs accel on`: the setting reads ON, and the next
power-up of the machine runs the bring-up by itself. Nothing has run
on tv1 yet. With the accelerator on the trace cannot be loaded (its
slots share register 31 with the request key): it is for mode 00. What this build has that no build on the card
had: the rules' shadow bit and the constraint; se2's slot 6 rule is in
it and is not yet confirmed on the machine either.

### tv1's first power-up: fast by itself, then GS/OS's boot stops in the firmware's key wait (2026-11-22, 09:19; open)

The bring-up ran by itself to fast: ROM copy sum 7EE8, the verify step
and the one with the copy of E0/E1 with no mismatch, mode `9A`, the
rules on, the DDR3 ready with 126 banks. Then GS/OS's boot stopped on
its "Welcome to the IIGS" screen with a second beep (Ed).
   What the card shows of it, the machine left as it was and no mode
changed: the socket still cycles, the status is all good, and in
fourteen readings of the trace's first page (the ring runs in fast mode
too with its power-up settings; only that page can be read there, the
slots share register 31 with the key) the only cycles that are not idle
are, in this order and over and over, a read of `$C000` (1F, no key), a
write of `$C036` (82), a read of it (82), a write (82). That is ROM
01's key wait at `FF:CEFC` to `FF:CF58` with `FF:CF6B`: the speed
register saved and set fast, `INC $4E`, the Event Manager asked
(`$0606`), the keyboard read, the speed register put back. Shadow 1E,
speed 82, slot register E0 (slot 4 is the mouse port), state register
09. So the machine is not locked: **it sits at a firmware prompt
waiting for a key, with the super hi-res screen still shown** - the
Monitor after a break is the likely one (it beeps), not yet seen.
   **Not known:** what broke, and whether the card did it. This is the
first boot of GS/OS on tv1, and tv1 differs from se2 by the trace's
taps, the rules' shadow bit and the constraint of this section; none
of se2's own boots of GS/OS in fast mode is on record as complete
either (its two bring-ups stopped on verify mismatches). Captures:
`boards/a2mega/captures/gsos_lock_1122/`.
   **`C029:01` and Return typed blind (Ed, 09:35): the screen did not
change.** The keys were taken: `$C000` reads 0D with its strobe
cleared where it read 1F, and the same loop goes on; one reading has
the ROM's interrupt handler in it (`$C03C`, `$C046`, `$C041`, `$C047`,
`$C027`, writes to E1:00C3 to 00DD), so interrupts are served. So a
prompt takes keys, and either it is not the Monitor's or the line was
not the command; which, not known.
   **Paced, to see the code (09:29, `gs accel slow`, mode `8A`; the
machine left as it was).** Every step is then a socket cycle, and 303
readings of the trace's first page (32 cycles each, at random places of
the loop) give the whole of it: `FF:B336 JSR $CEFC / BPL $B336`, which
is the 40 column `KEYIN` (`FF:B327`: `LDY $24`, `STA ($28),Y`, the
cursor shown, then this loop), with the call `$0606` through the
dispatcher at `FE:00AF` (the user's tool table at 7F:FF7C read as zero
for set 6, as it should be, then the system's in ROM at FE:012F) and
now and then the interrupt handler. The stack is read up to `$01CA`
(return to `B339`); what called `KEYIN` is above it and is not read
while no key ends the wait. So: **a line or a key is being asked for
on the 40 column text screen**, by the Monitor, by BASIC or by a
program; the first command typed had no bank, and the Monitor's `:`
stores into the bank it last used, so it does not rule the Monitor
out. (The verify count went from 0 to 2 at 00:004F with the change of
mode: the machine's own RAM is behind the card's after fast mode, as
expected, not a finding.) Readings:
`captures/gsos_lock_1122/paced_all_cycles.txt`.
   **The text screen (Ed, `E1/C029:01`; the two lines without a bank
went to bank FF, the break's):** the ROM's banner and under it

    FF/BF89: 00 E1        BRK E1
     A=BFBF X=0107 Y=0000 S=01DF D=01ED P=C4
     B=00 K=FF M=0C Q=9E L=1 m=0 x=0 e=0

So it is the Monitor after a break, in the ROM, in the Scheduler's
BootInit (tool call `$0107`, which X still holds; the routine is
`FF:BF71` to `BFA0`). **`FF:BF89` is not an instruction there**: it is
the third byte of `STA $E10065` at `BF87`. The stream that is in the
ROM is `BF7E STA $E01DEF / BF82 BCS $BF40 / BF84 LDA #$C05C / BF87 STA
$E10065 / BF8B LDA #$BFEA`, and on it A is 0000, 00FF, C05C in turn,
never BFBF. So the core left the stream between the routine's entry
and `BF89`.
   **A reading that fits every register, not shown:** one byte wrong,
the opcode at `BF82` taken as BF where the ROM has B0 - `LDA
$5CA9BC,X` (four bytes, to `BF86`) in place of `BCS`, then `BF86 CPY
#$658F` (the ROM's own bytes, read from the middle of the `LDA #`),
then the `00` at `BF89`. It leaves X and Y as the dispatcher gave them
(Y the work area's high word, 0000), N set and Z and C clear as P has
them, and A what 5C:AAC3 holds. Whether that is BFBF can be read from
the Monitor. Other readings are not excluded (a return into `BF86`
with A the work area pointer).
   **That reading is wrong as it stands (Ed, `5C/AAC0.AACF`):** all
sixteen bytes there are FF, so that load would have left FFFF in A,
not BFBF. Three other ways onto `BF89` exist in these bytes, each
through `BF86 CPY #$658F`: a return into `BF86` itself (A the work
area's low word), into `BF83` (`LDY $5CA9,X` first: Y from 00:5DB0),
or into `BF80` (`ORA $B0E0,X` before that: A or'ed with 00:B1E7). The
dispatcher's return for this call is to `BF71`, its low byte on the
stack 70; `BF80` is that byte read as 7F. Which, if any, the Monitor
can show: 00:B1E7 and 00:5DB0, the work area table's entry 7 at
7F:FF98, and the stack above `$01DF`.
   **The Monitor's dumps (Ed):** 00:B1E0 to B1EF all 00, 00:5DB0 to
5DB7 all 00, 7F:FF90 to FF9F all 00 (the work area of set 7 is zero),
and the stack

    00/01D8: FF 04 DF 01 3D BA FF 6B
    00/01E0: C4 8B BF FF 2D 01 FE 5A
    00/01E8: 02 FE 07 01 00 00 2F 01
    00/01F0: FE 00 7C FF 7F 00 2D 01

`C4 8B BF FF` at 01E0 is the break's own push: P, then FF:BF8B. So the
stack stood at `$01E3` at the break (the Monitor's S is after the
push), which is where the dispatcher leaves it at a routine's entry:
above it `2D 01 FE`, the dispatcher's return for the routine, then `5A
02 FE`, the caller. The caller is ROM: `FE:0257 JSL $E10000` in the
loop at `FE:0251` that calls every tool set's BootInit from `$0103` up
(the `07 01` at 01EA is its counter), after `FE:0243` cleared the work
area table through the pointer `7F:FF7C` that lies at 01F2. That loop
is the Tool Locator's own BootInit. **So a start of the whole tool
system was running, in fast mode, when the core left the stream** -
the ROM's start-up, or a call of it by GS/OS's loader; which, the
stack above 01F8 says, not read yet. If it is the ROM's, the machine
had restarted by itself before this, the second beep may be the
start-up's and not the break's, and the break is the second fault.
   None of the three other entries gives A = BFBF either: with the
work area zero and 00:B1E7 zero, `BF86`, `BF83` and `BF80` all leave A
0000. **How A came to BFBF and the core to `BF89` is not explained.**
   **Who called it (Ed, `00/01F8.01FF`: FE 46 00 FE 69 68 00 30):**
`46 00 FE` is the return of `FE:0043 JSL $E10000` with X `$0101`, in
the ROM's entry `FE:0000` that sets the dispatch vectors and the table
pointers in E1 and then starts the tool system; and `69 68 00` under
it is the return of the call to `FE:0000` itself, made from RAM at
00:6866. So **the loader called it, not the ROM's start-up: the
machine had not restarted, and the break is the first fault.** Tool
sets 3 to 6 had their BootInit before it without one.
   **The routine run by hand (Ed, `FF/BF71X` in the Monitor, 10:00,
the card paced):** it returns to the prompt, no break. Then the card
set fast again (10:02, `gs accel fast`, mode `9A`) for the same line
in fast mode. (The verify count is 35 now, its last address 5C:AACF:
the Monitor's dumps of memory the machine's own RAM does not have as
the card has it. Not a finding.)
   **In fast mode by hand (Ed, 10:05): `FF/BF71X` five times and
`FE/0000X` once - the whole chain as the loader called it - all return
to the prompt, no break.** So neither the routine nor the chain breaks
by itself in fast mode on this placement: the fault needs something of
the moment the loader made the call. What differs then, not yet told
apart: the speed rules going between paced and fast under the code
while the disk is read (the Monitor has no motor on), what the near
memory held, the DDR3's traffic, and plain margin (a rare wrong step
anywhere, which would not stop twice at the same place).
   **A second power-up, the same (10:08; the card on USB before the
machine, as the first time).** Logged from the card at twenty readings
a second (`captures/gsos_lock_1122/boot2_log.txt`): /RES waited for at
10:08:30, the ROM copied at :32, the two verify steps, **fast at
10:08:34**, and then nothing changes: the speed register stays 82, no
motor latch is ever set, the rules never pace. The machine stops as
before (Ed), and the socket shows the same key wait, the same shadow,
speed, slot and state registers. So **it stops twice of two, a few
seconds after fast mode begins, and the speed rules take no part that
the log can see** (a paced stretch under 50 ms would escape it).
   **The second break is the first to the last digit (Ed's photo):**
`FF/BF89`, A=BFBF X=0107 Y=0000 S=01DF D=01ED P=C4, B=00 K=FF M=0C
Q=9E. So it is not a rare wrong step somewhere: **the same step goes
wrong in the same way every time this code runs in this state.** That
is logic, or a path that fails for one pattern of data; it is not
noise.
   **How it is to be caught.** The native BRK vector of ROM 01 is
`$C071`, in the I/O page, and nothing else is fetched there (IRQ
enters at `$C074`); an I/O page fetch is a socket cycle in every mode.
So the trace's trigger on any cycle at 00:C071 fires at the break and
at nothing before it, in fast mode too. Set with the machine off (the
slots need the key, and after fast mode the requests must not be
dropped under a running machine), keeping only cycles that are not
idle - in fast mode those are the I/O and the writes to E0/E1, so the
ring holds what the three stores of the routine put on the bus, which
is A at each - and read with the machine off again. A helper does the
whole of it on one telnet connection (`captures/gscap.py`, not in the
tree).
   **A third power-up with the trigger set did not get as far (10:30;
not of the accelerator).** Machine off 10:29:15, the trigger set a
second later (setup 39 at 00:C071, taken), on at 10:30:02. The card
held reset its 300 ms, let go and waited for the slot's /RESET to be
high for 20 ms before taking the socket, as every time. /RESET came up
at 10:30:13 - when the a2p25 beside it had its stick mounted after two
power cycles of its hub port and let go of the line, as its console
says - and was low again within 30 ms, and stayed low: two minutes
later the card still waits, socket off, not holding the line itself
(register 2E 01, hold 0), the socket's own /RES pin high. No CPU ran;
the screen is the video of memory nobody has written (Ed's photo). Who
pulled the line down again is not known. What was different from the
two power-ups before: the machine was off 47 s where it had been 16,
and registers 29 to 31 had been written with it off (they reach the
accelerator's requests and the trace's slots only; no path from them
to the reset logic is in the source). The card's event log was full
since the morning and has nothing of it; cleared now.
   **A fourth power-up boots, and that is the control, not a pass
(10:34).** Off 20 s, the trigger set again with the machine off. The
event log, cleared before it, has the start whole: our hold off 445 ms
after the clock, the 48 us blip of /RESET 35 ms later, /RESET up for
good 10.2 s after that, the socket taken 11.8 ms on. The machine boots
into Arkanoid (Ed) - **with the accelerator not in it**: writing the
trace's slots by hand leaves the bring-up at MANUAL, a machine going
off clears that and a machine coming on does not, so the card stayed
on the machine's own bytes, mode 00. (The helper was to send `gs accel
go` and looked for MANUAL in `gs`, which does not print the
accelerator's line in that state; `gs accel` does.) So: the same disk,
the same card, the same power-up, no accelerator: no fault. And the
third power-up's reset fault did not come back, with the registers
written the same way: they are not its cause.
   The trigger stays set in the FPGA across a power cycle. So the next
one is made with nothing written while the machine is off: the
bring-up then runs by itself, as in the two that broke.
   **A fifth power-up boots too, again without the accelerator
(10:40), and shows what the trigger does at power-off.** With nothing
written the trigger was still set when the machine went off at
10:39:51 - and fired there: the ring ends with a vector pull at
00:FFE6/FFE7 (71 C0), the fetch at 00:C071 to C078 and then reads of
E1:0010 on that are not what is there (EC EC E7...), /IRQ low
throughout: the machine's memory going away under a core that is
still clocked, a 00 taken for an opcode. So the trigger works as
meant on a native BRK, and **a machine going off in mode 00 fires
it**: it has to be set again after the power-off, which is a hand
write, which leaves MANUAL. The helper then read the ring out while Ed
turned the machine on, its writes kept the bring-up at MANUAL, and the
machine booted on its own bytes a second time. So the trigger is set
with the machine off after all, and `gs accel go` sent when the socket
is taken (the helper now asks `gs accel` for MANUAL): the ROM copy
then starts at once, not 2 s later, and fast mode comes about 2 s
sooner than in the power-ups that broke.
   **The break caught (sixth power-up, 10:43; `captures/gsos_lock_1122/
boot6_fast_dump.txt`).** The trigger set after the power-off, `gs
accel go` sent as the socket was taken. The card's event log: core
running, and the trigger 2316.9 ms after it. The ring has every cycle
of the 8,000 before the break - the card was not in fast mode - and
it reads as the ROM's code does, the dispatcher at `FE:00E9` to `011B`
for call `$0107`, the return to `FF:BF71`, with one place that does
not:

    8123 FF:BF77 8F R      STA $E100FF
    8124 FF:BF78 FF R
    8125 FF:BF79 00 R
    8126 FF:BF7A E1 R
    8127 E1:00FF 00 W
    8128 E1:0100 00 W
    8129 FF:BF7B FF R      <- the ROM has A9 here
    8130 FF:BF7B A9 R      <- the same address again, now A9
    8131 FF:BF7C FF R
    8132 FF:BF7D 00 R
    8133 FF:BF7E 8F R
    8134 8F:0206 8F R      a read at $8F00FF,X: the core is in SBC long,X (opcode FF)
    8135 8F:0207 8F R
    8136 FF:BF7F EF R      SBC $B0E01D
    8137 FF:BF80 1D R
    8138 FF:BF81 E0 R
    8139 FF:BF82 B0 R
    8140 B0:E01D B0 R
    8141 B0:E01E B0 R
    8142 FF:BF83 BC R      LDY $5CA9,X
    8143 FF:BF84 A9 R
    8144 FF:BF85 5C R
    8145 00:5DB0 00 R
    8146 00:5DB1 00 R
    8147 FF:BF86 C0 R      CPY #$658F
    8148 FF:BF87 8F R
    8149 FF:BF88 65 R
    8150 FF:BF89 00 R      BRK
    8151 FF:BF8A E1 R
    8152 00:01E3 FF W      K, PC BF8B, P C4 pushed
    ...
    8156 00:FFE6 71 R VP
    8157 00:FFE7 C0 R VP
    8158 00:C071 E2 R      the trigger

**One socket cycle, the opcode fetch after the routine's first store
to E1, ends with FF on the data pads where the ROM has A9; the same
address is put on the bus a second time and reads A9; and the core
has taken the FF.** From there it is `SBC $8F00FF,X` (the three bytes
of the `LDA #$00FF` and the `STA`'s opcode for its address), `SBC
$B0E01D`, `LDY $5CA9,X`, `CPY #$658F`, `BRK`: two subtractions of
bytes from banks nothing answers in leave A = BFBF, and every other
register of the break's display follows. It is the one place in the
ring where an address is read twice (three others are a read and a
write of one address, read-modify-write), among 150 writes to E0/E1
of which the pair at 727/728 is this very store, from another caller,
followed by one fetch as it should be.
   **So the card repeats a socket cycle it holds not to have counted,
and has already clocked the core with what was on the pads.** Why the
cycle did not count (FF is a bus nobody drives), and why here each
time, is the open part.
   **And it was not fast mode.** The console of this power-up: ROM
copied, card memory at the machine's pace, then `VERIFY MISMATCH AT
00:0000 (36) - ON SOCKET BYTES` - the count one above the 35 it stood
at - and no step after it: the bring-up had failed and given the
machine its own bytes back (mode 80) before the break, which the
verify step's 1000 ms put at 1.2 s after the start at the latest, the
break being at 2.3 s. So the break needs neither fast mode nor card
memory in effect; it needs a card that the bring-up has been through
(the two power-ups in mode 00, never asked for anything, booted). And
of the first two it follows that "a few seconds after fast mode
begins" was mine and not seen: fast came 4.2 s after the start there,
and if the loader makes this call at the same moment of every boot
they broke at 2.3 s too, in the verify step, with no mismatch
counted. Not shown either way.
   **What the doubled cycle is and is not (the source, and the card's
counters after it; 10:58).**
   - *Not a RDY stall.* The PHY repeats a cycle only when RDY was low
     at its fall, and counts each (`stall_count`): the count is 0, as
     it was all day. So the PHY put `FF:BF7B` on the bus once.
   - *Not the verify mismatch.* The bring-up's failure of this
     power-up is mismatch 36 at 00:0000 (the telemetry's last address);
     no read of 00:0000 is in the ring, so it was more than the ring's
     few ms before the break, and the card was on socket bytes at the
     break (which is why the core has the pad's byte at all).
   - *Two fall events in one bus cycle.* The ring takes an entry at
     every fall event with the address of the last issue. One issue,
     two entries: the first with FF, which is the bank byte the card
     itself drives through the low phase and past the rise, the second
     with the ROM's byte. The broker ends a cycle at a fall event, on
     the pad flops clocked by that same edge, and stepped the core
     with FF; the PHY, which takes a fall only when it waits for one,
     was still in the cycle and ignored it; at the real fall the
     broker had nothing in flight. That gives the core FF, then the
     bytes at BF7C to BF7E, as seen. **So PH2 as the FPGA has it fell
     twice in that cycle - an edge in the low phase or on the rise -
     or something in the card made a second event.** Which, not known.
   - *Why not everywhere.* 150 stores to E0/E1 in the ring, the same
     store from another caller among them, and one such cycle. The
     two power-ups without the bring-up ran the same code on socket
     bytes with none.
   **se2 was in this very state on 2026-11-16 and did not break:** two
power-ups whose bring-up stopped on a verify mismatch and left the
card on socket bytes, and the loader went through to Arkanoid both
times (section 3m). So this is either of tv1 - its placement, the
trace's taps on the pad flops, the constraint - or of today. The
builds kept in `impl/pnr` can say which: se2 for the base, tv0 and tv2
for the same netlist placed otherwise, ts0 for it without the
constraint.
   **se2 flashed back for the comparison (2026-11-22, 11:05 to
11:09).** `impl/pnr/a2mega_accel_138B_se2.fs`, sha256 `60533092...`
as on record, over USB with the machine off (the card's report: clock
stopped), first attempt, read-back verified, the card checked by its
serial number. Not yet loaded. tv1 is no longer in the card's flash.
   **se2 does not get through either (11:13; its stamp read from the
card first, the bring-up running by itself, logged at twenty readings
a second).** /RES waited for at 11:13:27, the ROM copied at
11:13:29.81 (sum 7EE8), card memory at the machine's pace at :29.86 -
and in that same reading **130 verify mismatches, the last at
`FF:ABFB`**, the bring-up failed and the machine given its own bytes
back at :29.91. The screen: `Fatal system error -> 0911` (Ed's
photo), the ROM's own failure display; 0911 is the Desktop Bus tool
set's "cannot synchronize". The PHY's count of stalled cycles is 0
here too.
   So **the fault is not tv1's**: not its placement, not the trace's
taps, not the constraint of this section. What the three power-ups
that failed with a bring-up have in common, tv1's two and this one, is
*when*: the bring-up waits 2000 ms after /RES, then holds the core for
the ROM copy and switches memory, and about two seconds after the
start is where this disk's loader starts the tool system again (the
Scheduler's BootInit in tv1's breaks; the Desktop Bus one is two tool
sets after it). 130 mismatches at ROM addresses inside 50 ms are not
the ROM image (its sum is right, and a wrong byte there would have
been seen in every earlier power-up): they are the pads not holding
the ROM's byte at the fall the broker took - the same thing as the FF
in tv1's ring, many times over.
   What was different in every use of the accelerator that worked
(the benchmarks of sections 3f to 3k, the Disk II boots of 3l and 3m):
the bring-up was run with GS/OS already up, or the machine was not in
this loader at two seconds. **Next, with nothing flashed: the wait
before the bring-up set to 20 s (`gs accel delay 20000`, kept until
the ESP32 restarts), so that it runs after the loader.**
   **With the wait at 20 s the bring-up is clean and the boot is not
(se2, 11:34).** The bring-up: the ROM copied 20.0 s after /RES, card
memory and the copy of E0/E1 each verified for a second with no
mismatch added to the 130, fast at 22.1 s, and from then the speed
rules pacing and letting go as the program writes the speed register.
But the machine had stopped before any of it: the screen is GS/OS's
"Welcome to the IIGS" with its bar empty (Ed's photo), no beep, and the
log has the speed register going between 02 and 82 about eight times a
second from 5 s after the start on, the same before the bring-up as
after. A sample of the last address (torn, as that reading is) is
mostly the ROM's interrupt code, `FF:B7xx`, `FF:BAxx`, `FF:BBxx`. The
a2p25's console is as on a good boot: stick mounted, the Arkanoid
image on unit 1, reset released.
   **So "the bring-up two seconds after the start" is not the whole of
it:** this power-up went wrong on socket bytes with the card asked for
nothing, as S6 runs. Of today's eight power-ups with a card that ran:
three stop in tv1's break, one (se2) in the ROM's 0911, one (se2) here,
one never left reset, two (tv1, never asked for anything) boot. What
they share is not a build and not a mode. What the two captures say -
a fall event that the bus had not earned, 130 samples of ROM that were
not the ROM's - is the card taking the pads at the wrong moment, and
the Desktop Bus errors and the reset that fell back are the same day's.
Not explained. Things of today that were not so on the days it worked:
the card on USB from the Mac through every power-up (Ed's question at
10:10), plugged and unplugged several times; the trace's taps (not in
se2). **Next: the same boot with the card's USB out.**
   **The card's USB out: se2 boots (11:47; one power-up).** The card
comes up with the machine (its own hold and the a2p25's as always, the
socket taken 9.6 s after the clock), the bring-up runs by itself with
its 2000 ms: ROM copied (7EE8), **card memory at the machine's pace
for its second with no mismatch** - where the power-up on USB an hour
before had 130 in a twentieth of that - then, with the copy of E0/E1,
`VERIFY MISMATCH AT 01:FBC3 (7) - ON SOCKET BYTES`, and the machine
goes on to Arkanoid on its own bytes (Ed). That is 2026-11-16's first
power-up to the address (section 3m): the same build, the same disk,
the same stop.
   So there are two things, and today mixed them:
   1. **On USB from the Mac the card takes the pads wrong** - tv1's
      extra fall event, se2's 130 ROM bytes that were not the ROM's,
      and whatever stalled the boot that never got to the bring-up.
      One power-up without the cable is clean of it; that is one. What
      of the cable does it - the card's rail fed from VBUS in place of
      the slot, the Mac's ground through the hubs - is not looked at.
   2. **The bring-up stops on 01:FBC3 with the copy of E0/E1** on this
      disk, as it did on se2 a week ago: seven reads there that the
      card's memory and the machine's do not agree on. That one is the
      card's, it repeats, and it keeps the accelerator from coming on
      by itself on this boot; the machine is unharmed by it. Open
      since 2026-11-16.
   **Two more power-ups without the cable, the same (11:50, 11:51;
Ed):** both boot to Arkanoid, and the last one's console is the
first's - ROM copied, the verify second clean, `VERIFY MISMATCH AT
01:FBC3 (6)` with the copy of E0/E1, socket bytes. Three of three
without USB against none of five with it and a bring-up. The counts at
01:FBC3 over a week: 6, 7, 6 today, 6 on 2026-11-16.
   **Next: the mismatch itself.** The telemetry keeps a count and the
last address; what is wanted is each of those reads - its address, the
card's byte and the machine's - which is a few registers in the build
with the trace.
   **Corrected (Ed, 12:10): what the cable changes is state, not
electricity.** With the card on USB a power cycle of the machine
leaves the card as it was - the FPGA configured, its block RAM and
the DDR3 with what the last session left in them, the replica, the
broker and the PHY wherever they stood, the firmware running. With
the cable out the same power cycle clears all of it. So item 1 above
reads wrongly where it says the card "takes the pads wrong on USB" and
looks to the rail and the ground: nothing measured says that, and it
was a guess. What the eight power-ups say is that **a card that stays
up across the machine's power cycle, or is up before the machine,
does not start that machine cleanly, and a card that starts with it
does** - which is gateware or firmware. What survives, as the source
has it: banks 00/01 in block RAM and the expansion memory with the
copy of E0/E1 (the copy called whole at the next /RES if the DDR3 is
ready, though the machine's own RAM is now a power-up's); the ROM
image and its valid bit; the verify counts; the trace's setup; in the
firmware the bring-up's waits and its MANUAL state. Which of it does
the harm is not found. The first power-up of the day belongs here
too: the card had been power-cycled by its cable minutes before, and
was up and waiting when the machine came on.
   **The card up on USB for 27 minutes before the machine: se2 fails
as at 11:13 (12:27).** The cable had been put back with the machine
off about 12:00 (the card's counts read zero: it started afresh
there), the machine turned on at 12:27:10. /RES waited for 2 s, the
ROM copied (7EE8), and in the first reading with card memory **125
verify mismatches, the last at `FF:ABFB`** - 130 and the same address
at 11:13 - then socket bytes. The screen is the Monitor printing
addresses and colons down the page (Ed's photo); at 11:13 it was the
ROM's fatal error display. `FF:ABFB` is in the ROM's own listing code,
the fetch after `STA $40`.
   So this repeats to the address: **a card that was started afresh
and then stood on USB with the machine off, 2 minutes or 27, and the
machine's own ROM is not read right through it** - before the card's
memory is asked for anything, since the machine is already in the
Monitor's code when the bring-up begins at 2 s. Against it, the same
build and the same disk, the card starting with the machine: three of
three clean of it. What is not yet separated: whether it is something
the gateware or the firmware gets into while it waits, or the waiting
card itself. Next: with the cable in and the machine off, the FPGA
loaded again from its flash over telnet just before the power-on.
   **The FPGA loaded again just before the power-on: it fails all the
same (12:31).** Cable in, machine off, `g` on the card's console at
12:29:53 (se2's stamp read back, every count zero), the machine on at
12:31:02. ROM copied, and in the first reading with card memory 77
verify mismatches, 132 by the next, the last at 00:0200 - the
Monitor's input line - then socket bytes; the Welcome screen and a beep
(Ed). (After the reload the hold register stood at its default until
the clock came, the firmware not knowing of the reload; the event log
has the start as otherwise usual: the a2p25's 10 s, the socket taken
23 ms after /RESET.)
   So it is **not state the gateware gathers while it waits**: that
was thirty seconds old. Left: the firmware, up for half an hour and
not restarted; and what a configured card does to a machine that is
off. On the second the source says this: `a2_bus_oe = 1'b0`, the
slot's level shifters enabled from the moment the FPGA is loaded, with
no gate on the machine being alive - what the note of 2026-09-14 on
these shifters calls the leak into a dead Apple and names an enable
interlock as the remedy for. Not shown to be the cause. The test that
tells the two apart from the outside: the cable put in and the machine
turned on at the same moment, so that the card has not stood
configured against a dead machine.
   **The cable in and the machine on in the same moment: it fails
(12:34).** The card's event log of this start is the log of a start
without the cable, line for line: the clock alive 0.15 ms after the
gateware's first event (the machine was on before the FPGA was
loaded), MCU ready at 302 ms, our hold off at 477 ms, the slot's /RESET
up at 10.47 s, the socket taken 21 ms on. Then the bring-up: ROM
copied, `VERIFY MISMATCH AT 00:02DC (48)`, 101 by the time it had let
go, the last at 00:02E0, socket bytes; the machine fails (Ed).
   So neither a card that has stood waiting nor one configured against
a dead machine is needed: **the card started with the machine, as
without the cable, and with the cable in it fails.** The shifters'
enable is not the cause of this either, then. What the cable is to a
card in this state: its 5 V from VBUS in place of the slot; the Mac as
a USB partner (the console has `USBC: DR_SWAP REJECTED`: the port's
power-delivery code talks to it, and the ESP32's own USB serial is
enumerated); and the Mac's ground. Which, not known; three guesses of
mine at this have been wrong today. Told apart from the outside by
what is on the other end of the cable: a charger gives the 5 V with no
partner.
   **On a power bank: three power-ups, none good (12:50 to 12:53;
Ed; each with the bank taken off and put back, so the card afresh).**
Two never leave reset - the screen of the third power-up of the
morning. The third runs: the bring-up by itself, ROM copied, card
memory, and 0.2 s on `VERIFY MISMATCH AT FF:BFFA (1) - ON SOCKET
BYTES`; then the Monitor: `FF/B8B3: 02 29  COP 29`, A=F3FF X=0000
Y=0083 S=01EF D=0000 P=B4 B=E1 K=FF m=1 x=1 e=0.
   Two things in that are this morning's capture again. `FF:BFFA` is
the fetch after `STA $E100FF` (`FF:BFF6`, the busy flag's routine) -
the store before tv1's doubled fetch, from another caller: there the
pads had FF at a fall that was not the cycle's end, here the card's
byte and the pad's differ at the same fetch. And `FF:B8B3` is not an
instruction: it is the second byte of `BPL` at `B8B2`, the fetch after
`LDX $C018` - the core one byte off its stream again, after a cycle
that the machine stretches. So **the fault is the same on se2 and on
tv1, on the Mac and on a bank: the fetch behind a stretched cycle is
taken wrong**, and a card fed by its slot alone has not shown it in
three power-ups.
   What the bank rules out: the Mac. The two things found in the
firmware that a USB host changes (log writes waiting on a reader, the
JTAG bridge's pins) need a host, and a bank is none; they are not the
cause. What all the failures of today share is a card with its USB
port fed, and I have no account of that which the board itself can
check - so no account is given. What the board can check: whether the
FPGA's PH2 pin has an edge too many in such a cycle. That is a counter
and a few samples of the pin in the build with the trace; and the
broker taking for a cycle's end only the fall the PHY takes is a
change the capture asks for whatever the count turns out to be.
   **The log of verify mismatches (built 2026-11-22; simulated; two
placements of three with no violation: not a closed build; not
flashed).** In the build with the trace, `gs_accel` keeps the first
four mismatches since card memory was last taken, three telemetry
words each (18 to 29, the number logged in 30): `{address, the card's
byte}`, `{where the card read it - RAM's physical address or the ROM
image's - , the socket's byte}`, `{shadow, state register, speed
register, source}`, the source being the broker's `{near memory, card
memory selected, ROM selected, the decode's local, local ROM, side,
slow, bypass}`. The broker registers these at the mismatch (four
outputs more); nothing reads back into it. The bench compares the log
at the end of a run with its own broker's first four mismatches (a
toggling run must make at least one): 231 runs pass. A first build
(tw0) had 561 setup violations: the log was emptied in the clk card
memory's grant moved, which hung its 384 enables on the request's key;
the grant goes through two registers now. Timing of the three
placements of that source: tx0 +0.034 and tx1 +0.012, none; **tx2 34
violations, -0.288** (a step register into the cheap view's clock
enable, a path of every round). So this is two clean placements, to be
used as x0 and q1 were if at all, by Ed's decision.
   **tx0 flashed as a diagnostic (2026-11-22, 15:45 to 15:49; Ed's
decision, the build not being a closed one).** Over USB with the
machine off (the card's report: clock stopped), first attempt,
read-back verified, the card checked by its serial number and the file
by its sha256 (`8ab342a0...`). Not yet loaded. For the stop on
01:FBC3, with the cable out for the power-ups.
   **The stop on 01:FBC3 read from the log (tx0, 15:50; the cable out,
its stamp read from the card).** The bring-up as on se2: ROM copied,
the verify second clean, `VERIFY MISMATCH AT 01:FBC3 (8)` with the copy
of E0/E1. The log's four:

    01:FBC8  card 00  socket FF  read at 01:FBC8  shadow 1E state 00 speed 82  source 52
    01:FBC9  card 00  socket FF  read at 01:FBC9                              source D2
    01:FBC6  card 00  socket FF  read at 01:FBC6                              source D2
    01:FBC7  card 00  socket FF  read at 01:FBC7                              source D2

and the count's last address FBC3: eight bytes, FBC9 down to FBC2, in
words from the top. The card read its own RAM at the address asked for
(no fold, not the ROM, not the copy of E0/E1: the decode says local
RAM, the first from the far memory and the rest from the line it
filled), the state register 00 - language card RAM read, bank 1 of
bank 01. **The card has 00 there and the machine FF.** So either
nothing has written those eight bytes since power-up and the two start
from different contents (block RAM from zero, the machine's as its
chips come up), or a write the machine took did not reach the card's
RAM, or one the card took did not reach the machine's. The bytes above
FBC9 agreed, the words being read downward. A trace of the first cycle
at 01:FBC8 says which: a write before the read, or the read alone.
   **The first cycle at 01:FBC8 is a read (tx0, 15:54; the trigger
set as the card came up with the machine, before the socket was taken;
`captures/gsos_lock_1122/fbc8_first_dump.txt`).** (This power-up's
bring-up, started by hand at the take, stopped at once on reads of
page zero and a screen hole that hold what the machine's RAM had kept
over ten seconds without power and the card's block RAM had not -
00:0000, 0001, 04FB, 0024: the same kind of stop, and it left the
machine on its own bytes, every cycle on the socket.) 4.2 s after the
start, code of GS/OS in bank 01's language card:

    01:DADC  AD C8 FB   LDA $FBC8    R 01:FBC8=00  R 01:FBC9=07
    01:DADF  48         PHA
    01:DAE0  AD C6 FB   LDA $FBC6    R 01:FBC6=19  R 01:FBC7=0A
    01:DAE4  AD C4 FB   LDA $FBC4    R 01:FBC4=14  R 01:FBC5=58
    01:DAE8  AD C2 FB   LDA $FBC2    R 01:FBC2=00  R 01:FBC3=15

four words of its own variables pushed for a call - the eight bytes
and the order of the mismatch log. **No cycle at 01:FBC8 came before
it on the socket, from before the core's first step: and the bytes are
not a power-up's.** So they were put there under another address -
bank 00's language card with ALTZP set is the same RAM - and the
machine's hold 0700, 0A19, 5814, 1500 in this power-up where the one
before read FF FF FF FF at the same code a second sooner in its boot.
   So it is not memory nobody wrote: **the machine takes a write to
those bytes that the card's RAM does not show** - the card had 00
there. Which write, and what the replica made of it, is the next
capture: the trigger on the same bytes in bank 00.
   **The trigger on the same bytes in bank 00, and the last paragraph
taken back (tx0, 16:01; `fbc8_bank00_dump.txt`).** The first cycle at
00:FBC8 is 4.0 s after the start and is the loader's block move:

    00:7D2B  54 00 7E   MVN $7E,$00    R 7E:5F30=1F  W 00:FBC2=1F
                                       R 7E:5F31=06  W 00:FBC3=06
                                       ...
                                       R 7E:5F36=00  W 00:FBC8=00
                                       R 7E:5F37=00  W 00:FBC9=00

a file's image going from bank 7E into bank 00's language card - 1F 06
00 08 00 00 00 00 at FBC2 to FBC9, which is not what 01:FBC2 to FBC9
reads 0.2 s later (00 15 14 58 19 0A 00 07). So that move is to bank
00's own RAM and has nothing to do with the bytes in question; and of
those the two captures leave this: no cycle at 01:FBC8 and none at
00:FBC8 before GS/OS reads them. **What the last paragraph concluded
from "the bytes are not a power-up's" does not follow.** They are
what the machine's RAM kept: this machine had been off ten seconds,
and its RAM holds much of a session through that - the same power-ups
stopped on page zero bytes the ROM reads before it writes (00:0024 =
1B, the cursor's column of the session before). The power-up at 15:50,
after three hours off, read FF FF FF FF at the same code. So GS/OS
reads eight bytes of its own variables before it has written them,
the machine answers with whatever its chips hold, the card with the
zeros its block RAM starts from: **the known gap after all, not a
write the card missed.** One power-up can check it: after ten seconds
off, the bring-up left to itself, the log's socket bytes at 01:FBC6 to
FBC9 should be a session's and not FF.
   What it means for the bring-up is unchanged and now plain: it will
stop on this disk at every power-up, because the card's RAM is not a
copy of the machine's but a record of what was written since the card
began. The remedy that keeps to the machine is to make it a copy: read
banks 00/01 (and E0/E1 for the copy of the Mega II's RAM) through the
socket in the hold that reads the ROM.
   **The check looked at again, and two instruments (Ed, 2026-11-22;
simulated; two placements of three with no violation: not a closed
build; not flashed).** Ed's question of the stop on unwritten RAM was
not how to make the card pass the check but whether the check is
right: a thing of bring-up days that would be onerous to work around.
So the bring-up is stopped by the ROM image alone. A compare of the
ROM cannot differ unless the image or the sample is wrong; a compare
of RAM differs wherever nothing has written since power-up. The
broker's `verify_miss_o`, `verify_addr_o` and `verify_count_o` - what
the firmware watches - are of reads the decode says are the ROM
image's (`VFY_RAM = 0`), `verify_scount_o` stays zero, and a mismatch
of card RAM is counted apart (`verify_rcount_o`, word 30's high half,
its last address in word 31) and goes into the log with the rest. No
firmware change. The bench holds every run to no ROM mismatch at all,
and the runs whose card memory is still a copy to none of RAM either;
a check in the broker stops any run where a compared read in banks
FE/FF is not classed as the ROM's.
   And of the failures with the card's USB fed, Ed's two readings: its
supply, which he sets aside as vague and not testable (the bank is 5 V
3 A); and **the PHY's sample being marginal for the ROM, whose setup
and hold are not RAM's** - which what is on record fits: every wrong
sample with an address is a ROM read (`FF:BF7B`, `FF:BFFA`, `FF:ABFB`
twice), every RAM mismatch unwritten memory. For that, in the trace
build (words 0 to 5 while the ring is told to stand still):
   - *the read-data sweep*, the S6 instrument of `gs_socket_ctl` made
     two-sided and split by what is read. The pads are sampled in every
     clk; for each read cycle the sample of one clk - connector
     register 3, signed, -12 to +8, tap -1 the last clk edge before the
     fall and tap 0 the first after - is compared with the byte the
     core took (`d_f`), and mismatches and cycles are counted for the
     ROM (banks FC to FF), fast RAM (00 to 7F below `$C000`) and the
     Mega II's side (E0/E1 and I/O). In the bench, whose machine gives
     both the same timing: half the cycles differ at -12, none from -8
     to +1, nine in ten at +2, all from +3 (`captures/build_ty/
     sweep_sim.txt`).
   - *falls the PHY did not wait for*: their count, and of the first
     the PH2 pin as sampled 24 clks before and 8 after, the PHY's state
     and the address. (The broker taking a cycle's end only from a fall
     the PHY takes is not made: that answers a cause not shown.)
   231 runs pass. Timing of three placements: **ty0 267 violations,
-1.277** (the PHY's enable into the sweep's counters - the instrument's
own path); ty1 +0.001 and ty2 +0.001, none.
   **ty1 on the card, the cable out (2026-11-22, 21:15): the bring-up
goes through to fast by itself on this disk, the first time.** The
stamp read from the card is ty1's. The console: ROM copied (7EE8), card
memory at the machine's pace, the same with the copy of E0/E1, `FAST`.
The count the firmware watches - the ROM image's - is 0; card RAM's is
15959 by then (last at 00:01E5; most of it is of paced stretches after
fast mode has run, where the machine's own RAM is behind by design),
the log's four as before. Arkanoid is up (Ed) and runs with the speed
rules moving the card between fast and paced as it writes the speed
register.
   **The sweep there, a first pass (`captures/gsos_lock_1122/
sweep_usb_out_1.txt`; 0.6 s a tap, the game in a loop on `$E1C019` in
fast mode):**

    tap    ROM            Mega II side
    -12    68.7 % differ   0
    -11 .. +5    0         0
    +6     100 %          99.9 %
    +7, +8 100 %          100 %

65535 cycles a tap in each; no fall the PHY did not wait for. In fast
mode the ROM's cycles are the idle read of `FF:0000`, one address and
one byte, and no read of fast RAM is on the socket at all - so this
says the pads hold a byte from 11 clks before the fall to 5 after (the
card's own next bank byte is what +6 sees) and that the window is wide
about the sample with the card on the slot's supply; it does not yet
compare the ROM's code fetches with RAM's. That needs every cycle on
the socket: the card paced.
   **A beep, about three minutes into that session (Ed, 21:18): the
machine is at the Monitor's key wait, the card still fast.** Read with
status queries only: mode `9A` in 150 samples of 150, the speed
register 82, 2.8 M socket cycles a second, and the last address is the
idle read with `$C000` and `$C036` among it - the ROM's key wait, as on
the morning's breaks. No reset in the event log. So Arkanoid, running
accelerated with the speed rules moving the card between fast and
paced several times a second, broke; where, the text screen will say.
   What had been sent to the card in that session: the sweep (register
3, the tap, twenty-two values; CTRL's bit 3 on and off for each
reading, twenty-five times in all, the last about a minute before Ed
wrote) and status reads. None of it reaches the accelerator: the tap
goes to the sweep's counters, the bit to the trace and the telemetry's
choice of words. That is reading the source, not a test; no mode was
changed.
   The text screen (Ed, `E1/C029:01`):

    02/5356: 00 A9        BRK A9
     A=0082 X=53D5 Y=0000 S=2E6E D=1C00 P=80 B=55 K=02 M=0C Q=9E L=1 m=0 x=0 e=0

The game's own code in bank 02 - expansion RAM, the card's DDR3 - and
A holds 0082, the value the speed register has had all session: the
break is beside a write of the speed register, which is where the
rules turn the card between paced and fast. Whether `02:5356` is an
instruction or the inside of one is in the bytes around it, which the
Monitor can show.
   The bytes about it (Ed, `02/5340.536F`):

    02/5340: 10 A0 00 01 B7 B4 85 11 A9 00 00 87 B4 97 B4 A6
    02/5350: 10 20 90 53 A0 02 00 A9 10 00 AA 97 90 A0 04 00
    02/5360: B7 90 C9 50 00 F0 03 8A 97 90 20 30 53 A9 FD FF

which is `534F LDX $10 / 5351 JSR $5390 / 5354 LDY #$0002 / 5357 LDA
#$0010 / 535A TAX / 535B STA [$90],Y`. **`02:5356` is the third byte
of `LDY #$0002`** - the core off its stream once more, here in fast
mode, on the card's own memory, with the cable out. And Y is 0000, not
0002: that `LDY` was not run as two bytes and then broken into, it was
not run. The core came to `5356` from elsewhere - the return of the
`JSR $5390` just before it is two bytes short of that (it returns to
`5354`). What the subroutine at `5390` does, and what is left on the
stack, the Monitor can show.
   The subroutine and the stack (Ed, `02/5390.53DF`, `00/2E60.2E8F`):

    02/5390: A0 06 00 B7 90 A0 09 00 D7 90 D0 06 8A A0 06 00
    02/53A0: 97 90 8A A0 09 00 97 90 60 9C 2C 14 9C 2E 14 20
    02/53B0: 88 45 90 01 60 A7 B8 85 10 A0 00 01 B7 B8 29 FF
    02/53C0: 00 85 11 A9 00 00 87 B8 97 B8 20 30 53 A6 10 20
    02/53D0: 90 53 A0 02 00 A9 20 00 AA 97 90 A0 04 00 B7 90

    00/2E60: 06 03 93 8B 02 6B 8B 00 00 FE FF 02 7F 8B C4 83
    00/2E70: 04 2A 83 00 1B 1F 64 5C C3 02 FC C2 02 62 63 02
    00/2E80: 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00

`5390` is `LDY #6 / LDA [$90],Y / LDY #9 / CMP [$90],Y / BNE / TXA /
STA [$90],Y ... / RTS` - nothing but loads, stores and a return, and
it leaves Y = 9, which the break has not: Y = 0000, X = 53D5 (the
address after the `LDY #$0002` of the same lines' twin at `53D2`), so
the registers are not those of a core that has just come back from it.
   **And the break's own frame is not on the stack.** The Monitor's S
is the pointer after the push (the morning's breaks: S 01DF, the frame
at 01E0), so P, PC and K - 80, 58 53, 02, which the Monitor printed -
belong at 00:2E6F to 2E72. The bytes there are 83 04 2A 83. The
break's handler pulled the right ones from that RAM moments after the
core pushed them, and the Monitor's dump, minutes later and with
nothing written there since, reads others. Banks 00/01 are the card's
own in fast mode, behind the near memory's lines. **So the same four
bytes of card memory have read two ways**: what was pushed did not
stay, or what is read now is not what is stored. A return address read
back as it was not written is enough for a core in the middle of
`LDY #$0002`. Not shown which; and one break.
   The same dump again a few minutes on reads the same bytes: the
read is steady. And before the last paragraph is leaned on, what it
left out: S = 2E6E is in `$2000-$3FFF`, where a write in bank 00 goes
to bank 01 under the display's switches (80STORE with PAGE2 and HIRES)
or RAMWRT - and this game draws by pushing, its stack pointer laid
into the picture. If the frame was pushed under such a map and the
Monitor now reads with another, the four bytes are in bank 01 (or its
shadow in E1) and nothing was lost. The state register at the break
(M=0C) has PAGE2 and RAMWRT clear, which speaks against it, but it
does not hold 80STORE or HIRES. To be looked at before anything is
built on "card memory read two ways": the same addresses in banks 01,
E1 and 02.
   **The frame is in bank 01: "card memory read two ways" is taken
back (Ed's dumps, 21:40).**

    01/2E60: 0E 00 00 00 00 33 31 33 33 55 55 E1 E1 55 C4 80
    01/2E70: 58 53 02 55 55 55 55 22 22 22 22 65 55 55 53 55

`80 58 53 02` at 01:2E6F - P, the PC and K of the break as the Monitor
printed them - and under it the handler's own pushes, `C4`, `55` (B),
`E1 E1`; around it the picture's bytes. Nothing was lost. The card put
the stack's pushes into bank 01, as it does for `$2000-$3FFF` of bank
00 when the replica has the auxiliary bank selected for writes there,
and the handler pulled them from where they had gone. (The card's copy
of E1 at the same place has picture only: super hi-res shadowing is
inhibited, shadow 1E, as a game that draws off screen has it.)
   What stands in its place: **the machine's state register at that
moment was 0C** - the handler reads `$C068` from the socket a few
instructions after the push, and prints it as M - which has RAMRD,
RAMWRT and PAGE2 all clear: by the machine's own switches those pushes
belonged in bank 00. So the card's replica of the switches and the
machine's switches did not agree: the replica still had the auxiliary
bank for that region, the machine had gone back to the main one. The
game draws through the stack with the auxiliary bank selected and then
puts the map and the stack pointer back; a replica that keeps the
auxiliary bank past that reads the game's own page-zero and stack from
the wrong bank from then on, which is a core that ends up in the middle
of an instruction with its stack pointer still in the picture. That
fits every register of the break; it is one break, and which write the
replica and the machine took differently is not seen.
   **These breaks are new (Ed): Arkanoid and other programs ran
accelerated many times before, for long.** What the card has now that
those runs had not, newest first: this evening's (the verify outputs,
the sweep, the log - none in the path of a switch); the constraint of
this section (2026-11-21); the trace's taps; and the speed rules'
motor latches leaving banks 00/01 alone while I/O shadowing is
inhibited there (2026-11-21) - which changes this very game: it
inhibits that shadowing and writes at `$C0n8/9`, so until last night
its "motors" were on and now they are not, and the card now goes
between paced and fast with each write of the speed register where it
did not before. The break is beside such a write.
   **A place where the card's map and the machine can differ in exactly
this game's state: page `$C0` of the expansion banks (21:50; source and
the captures of 2026-11-21; a hypothesis for the break, a fact about
the map).** The game's own stack is at `00:2E6x` (its JSRs push there
in every capture of 11-21; D is `1B00`/`1C00`), so the frame in bank 01
is the game's ordinary stack sent to the auxiliary bank, not a drawing
trick. What sends `$2000-$3FFF` of bank 00 there: RAMRD/RAMWRT, or
80STORE with HIRES and PAGE2 - and the replica read after the break has
80STORE and HIRES both set (word 10 `6F`), so PAGE2 alone would do it.
   The map (`gs_mmu_decode`, from the MiSTer core's; the replica's
tracker; and the bench's model of the machine, all three alike) put
I/O at `$C0xx` of banks 02 to 7F whenever the speed register's bit 4
(shadowing in all banks) is set - **whatever the shadow register's bit
6 says**. The replica's own test wrote `$05C035` with the shadow
register at `5F` and expected the register to change. In the game's
running state - shadow `57`, speed `92`, state `0C`, read at the lock
on 11-16 and 11-21 - I/O is inhibited in banks 00/01 and bit 4 is set;
and the game's code runs through `$Cxxx` of bank 02 (`02:C74D`,
`02:CC3D-CC58` in `captures/arkanoid_1121/first_1bb2.txt`). With the
old map any access at `02:C0xx` in that state is (a) a socket cycle
answered by the machine, where in fast mode the program's bytes are in
the card's memory and not the machine's, and (b) a soft switch to the
replica: a read of `$C055` sets PAGE2, of `$C057` HIRES, a write at
`$C001/3/5/9` sets 80STORE, RAMRD, RAMWRT, ALTZP, and `$C035`, `$C036`,
`$C068` and the language card's page likewise. On the machine's own
bytes (mode 00 or 80) none of it matters, which is how the game ran
for minutes through this card on 11-21.
   Not shown: that the game touches `02:C000-C0FF` in that state (no
capture has such a cycle; each is 8,192 cycles); that the machine has
RAM there then (inferred: the game runs on it, and the inhibit is one
term of the decode in any reading of the Hardware Reference); what the
machine does with bit 4 set and bit 6 clear (left as it was, I/O in
every bank; a border write at `$02C034` from the Monitor would say).
   **Changed (round tz):** `all_bank_io` in `gs_mmu_decode` and the
tracker's `cyc_io` take `!shadow[6]`; the bench's machine
(`iigs_mmu_model.h`, three places) the same; the replica's directed
test now has both cases (inhibited: `$C0xx` of banks 02/05 moves no
switch and no register; not inhibited: it does), and the broker's test
program a stretch for it (T28: reads of `$02C055`, `$02C057`, writes
at `$02C001/3/5` with shadow `48` and speed `90`; the state register
as it was). The bench cannot say which map is the machine's - its
machine is the same model - only that the card and the model agree
and nothing else moved. The map's bench passes (the decode's sweep,
1,875 M vectors; the replica's 127 directed checks and 6 M random
ones, both ROMs). The broker's: 230 runs of 231 pass, and the one that
did not is a run whose own condition is tied to a step number
(`l_recopy_hs2`, a hold that must begin under a stalled idle cycle):
T28 moved the program's steps by 55, a sweep finds the narrow window at
20169 to 20171 now, and at 20170 the run passes with every check. The
full set has not been run again with that number.
   On "new": this decode is of 2026-11-11, not of this week. By this
record tonight is the first time this game ran in fast mode on this
card: on se2 every boot of this disk stopped the ladder at the verify
(`01:FBC3`) and ran on the machine's bytes with the setting on, and
11-21's runs were with the setting off. If accelerated runs of it were
made on another build, they are not in this record.
   **What it is not known to be:** of tv1 alone. No boot of GS/OS from
power-up in fast mode is on record for any build: the benchmarks ran
with GS/OS brought up first and the card switched after, and the
power-ups that went fast by themselves booted a Disk II. So this may
be the first time this stretch runs in fast mode at all.

## 3o. A warm reset that ends in "Fatal system error -> 0911": the ROM's wait for the keyboard micro (2026-12-14; cause shown in simulation and in MAME; rule added; 2026-12-18 on the card without the rule: slow 0 of 20, fast 22 of 22; 2026-12-24 on the card with the rule: 22 resets in fast mode, none stopped; with the rules taken off at run time the stop is back)

Reported on board #2 (ROM 01, 138K, the accelerator fast): Control-Reset
and Control-Apple-Reset often end on the ROM's text screen `Fatal system
error -> 0911`. **Measured on the card 2026-12-18 with a build that does
not have the rule: no stop in 20 resets at the machine's pace, a stop on
every one of 22 resets in fast mode. On 2026-12-24 with the rule flashed:
22 resets in fast mode, none stopped, and the stop came back when the
rules were taken off over telnet (both below).** What follows is from the ROM, the broker
bench and MAME.

### The ROM's side

Every reset, cold or warm, sends the keyboard micro a SYNC twice
(`FF/B6B4`, `FF/B6B7`, to `FF/84FC`): the command `07`, then its
parameters, each byte after a wait for the command register to be empty
(`$C027` bit 0). The wait is a count and not a time:

    FF/83E4: LDX #$1D4C / DEX / BEQ fail / LDA $C027 / ROR / BCS

7500 polls. If the count runs out the ROM takes the micro for dead and
stops with error `0911` (`FF/8659`). The wait for an answer (`FF/8446`)
has the same count; two more loops read `$C027` twice a turn (`FF/8501`,
6000 turns; `FF/8515`, 7500).

### The micro's side

On a SYNC the micro (341s0345) takes two parameters and then initialises
the Desktop Bus before it takes the next byte. In MAME 0.277, which runs
the micro's own firmware, that byte waits **15.3 to 15.4 ms** on a warm
reset (160 SYNCs in 80 resets; 10.87 ms in one run with Open-Apple held).

### The two together

| the loop at `FF/83E4` | a poll | 7500 polls |
|---|---|---|
| the machine's pace (native, paced) | 5.88 us | 44.1 ms |
| fast mode | 1.96 us | **14.7 ms** |

(From the broker bench, the ROM's instructions. `$C027` is a socket cycle
in every mode; the other four instructions are what fast mode shortens.)
The micro needs 15.35 ms and fast mode gives it 14.7.

The same two budgets in MAME, the loop's count changed to make them:
with 14.7 ms the reset goes through `FF/8659` and stops on the screen of
the report; with 44.1 ms it boots.

The margin is 4 % and MAME's bus timing is not a measurement of this
machine's keyboard and mouse, so this says that fast mode leaves the wait
no margin, not how often it fails. A cold start has the same SYNCs and
escapes because the firmware turns fast mode on about two seconds after
the reset; after that every warm reset runs them fast. The ROM's `WAIT`
(`$FCA8`) clears the speed register's bit 7 and was paced already.

### The rule

A fourth row for the table of section 3m: **`$C026` or `$C027` accessed
in the last 2048 clks** (19.5 us at 105 MHz; `ADB_CLKS` of
`gs_accel_rules`) paces. Each poll starts the time again, so a wait runs
at the machine's pace from its second poll to its end, with the machine
held at 1 MHz too (13 us a poll); one read of `$C027`, which every
interrupt makes, costs 20 us. It is under the same enable as the other
rules (register 29 bit 5), which the firmware sets with fast mode: no
change of firmware. `gs accel rules off` takes it away, so the same
bitstream can be tested both ways.

In the bench the ROM's loop takes 44.1 ms with the rule and 14.7 without.
The test program's T27 has a wait on `$C027`; every run with `+rules`
checks that the rule paced it and that its polls are the machine's time
apart.

### Builds: closed (2026-12-15)

`a2mega_138B.gprj` from `1d13b0e6`, Gowin V1.9.12.04-1 (the version whose
licence check works on macOS 27). **Five runs, four different placements,
no setup or hold violation in any**, and `hr_pin_check` passes in all. Runs
1 and 2 gave the same placement (3 lines of the bitstream differ), so two
more were made to have three that are independent.

| run | build stamp | `clk_gs` (105.0 MHz wanted) | bitstream sha256 |
|---|---|---|---|
| 1 | `20261215162030` | 107.74 MHz | `309ffdd8628da35e...` |
| 2 (as 1) | `20261215162031` | 107.74 MHz | `a63d72f15cc1634f...` |
| 3 | `20261215162032` | +0.152 ns | `dc66f38f2590348a...` |
| 4 | `20261215164058` | +0.015 ns | `a7cf6cb7ddc926d9...` |
| 5 | `20261215164059` | +0.166 ns | `c03005a78aafc2db...` |

(The slacks are with the constraints' own 0.5 ns of margin.) None has been
flashed. Kept in `/Volumes/Storage/a2fpga_rolls/adb_pace_1d13b0e6_04-1` and
`..._04-1b`.

**On main with the four-unit HDD card (2026-12-18).** Main was merged into
the branch (`d8872214`) and three more placements made, same project and
tool: three different placements, no setup or hold violation in any,
`hr_pin_check` passes in all. (Superseded by the 12-24 ones below.)

| run | build stamp | `clk_gs` slack | bitstream sha256 |
|---|---|---|---|
| 1 | `20261218202015` | +0.016 ns | `07e42bff2b249832...` |
| 2 | `20261218202016` | +0.529 ns | `0cb6169a6db7d8df...` |
| 3 | `20261218202017` | +0.050 ns | `8a9207343c9b929c...` |

Kept in `/Volumes/Storage/a2fpga_rolls/adb_pace_d8872214_04-1`. None has
been flashed. (Run 2's place and route took 3 min 23 s of CPU where the
others took about 20; its reports are complete.)

**On main of 2026-12-24.** Main was merged again (`0dd53716`: the per-scanline
soft switches, the frame buffer's scan-out latch, the HDD boot ROM, the
slot bus timing and the firmware's USB work) and three placements made,
same project and tool: three different placements, no setup or hold
violation in any, `hr_pin_check` passes in all, and the broker bench's
program suite passes on this source. **These replace the 12-18 ones as the
builds to flash.**

| run | build stamp | `clk_gs` slack | bitstream sha256 |
|---|---|---|---|
| 1 | `20261224144647` | +0.100 ns | `4a43454d1a52eb7f...` |
| 2 | `20261224144648` | +0.037 ns | `811ed751c0c23898...` |
| 3 | `20261224144649` | +0.346 ns | `55f5541ecd7a69d5...` |

Kept in `/Volumes/Storage/a2fpga_rolls/adb_pace_0dd53716_04-1`. None has
been flashed.

Before that, with V1.9.11.03 Education (the older licensed versions do not
run on macOS 27), three placements of the rule had 36, 14 and 26 setup
violations and three of main (`5be76deb`) had 68, 12 and 11: that version
does not close this core with or without the rule. Those are not to be
flashed.

The broker bench: the full program suite passes.

### On the card, without the rule (2026-12-18)

Board #2, ROM 01, the build that was on it (main with the four-unit HDD
card; the old speed rules, no pacing around `$C026/$C027`), the Control
Panel's speed at Fast, nothing flashed. `reset_ab.py` counted the resets
from the card's event log and read the text screen after each one.

| accelerator | Control-Resets | stopped on 0911 |
|---|---|---|
| `gs accel slow` (card memory at the machine's pace) | 20 | **0** |
| `gs accel fast` | 22 | **22** |

Slow was run first and fast second, 13 s after the last slow reset, by
`gs accel fast` over telnet with no power cycle between. This is what the
cause predicts: the stop goes with fast mode, and on this machine it is
every reset, not an occasional one.

Limits of this run: one machine, one order (slow then fast, no return to
slow afterwards); after the first fast reset every later one started from
the 0911 screen and not from a running system; and it shows that fast
mode is needed for the stop, not yet that the wait on `$C027` is the part
of fast mode that does it. The step below is the test of that.

Not explained: `gs accel` showed `verify 2 (last FF:BF27)` after the slow
round, where it showed `verify 0` before it.

### On the card, with the rule (2026-12-24)

Board #2, run 3 of the 12-24 builds (stamp `20261224144649`, sha256
`55f5541e...`) flashed over USB with the machine off, write and read-back
verify complete, the stamp read back from the card over telnet. Machine
on, the Control Panel's speed at Fast, `ACCEL: FAST`, the speed register
82 after every reset of the second run.

| run | speed rules | Control-Resets | result |
|---|---|---|---|
| 1 | on | 22, about 1.6 s apart | the watcher read the screen after 2 of them only (the first and the last): both back at the prompt |
| 1 | `gs accel rules off` | 22 | the stop is back: the watcher counted 21 (one reset was followed by the next within a second) |
| 2 | on again | 22, about 5 s apart | **none stopped**: every one came back to the BASIC prompt |

The owner, watching the screen, saw no 0911 with the rules on.

Same card, same bitstream, same session, no power cycle between the
rounds: the stop goes and comes with the speed rules. `gs accel rules
off` takes off all of them, not only the pacing around `$C026/$C027`;
the build of 12-18 had the others on and stopped on every reset, so the
new one is the one that matters here.

**A fault of the watcher, and what it does to the counts.** `reset_ab.py`
looked for the 0911 text anywhere on the text screen. A warm reset that
succeeds does not clear the screen: it prints a prompt and scrolls one
row, so the old message stays for five more resets. In run 2 the watcher
therefore counted resets 1 to 5 as stops; they were not (the screen it
saved at reset 1 has the message one row up and `]` on the last row, and
the count ends exactly when the text scrolls off). A fresh stop has the
message on row 6 and no prompt. The counts of stops in the rules-off
round, and in the fast round of 12-18, were made with the same test: the
first of each is a fresh screen in the saved dump, and the last of the
rules-off round is too (the next run began one scroll below a fresh
screen), but the resets between are not each proven by the log.
`reset_ab4.py` in the session notes tests the row and the prompt; a
rules-off round with it has not been run.

### Still open

- One machine (ROM 01), one card.
- The `rom` suite of the broker bench was not run.
- The ESP32 firmware on the card was not updated with this flash; main's
  firmware changes of 12-19 to 12-24 are not part of this test.

## 3p. Which ROM the machine has, read from the machine (2026-12-26; simulated; three placements with no violation; not flashed, no ROM 3 machine run)

Until now `ROM3` was a parameter nothing set: every build was a ROM 01
machine's. In a ROM 3 machine that card would boot and compute, with two
faults and one loss: writes to text page 2 (`$0800-$0BFF` of banks 00/01,
shadowed by a ROM 3 under SHADOW bit 5) stayed in the card's memory and
never reached the Mega II, so the page did not display; any access to
`$C028` set the replica's ROMBANK, a switch a ROM 3 does not have, and
turned the ROM windows of banks 00/01 into socket cycles until the next
one; and banks FC/FD ran from the machine at the machine's pace.

**The signature.** The two images compared (`342-0077-B`; `341-0728` with
`341-0748`, whose two 64 KB halves are stored FF first): 114,142 of the
131,072 bytes of banks FE/FF differ, and `FF/D000-F7FF` not at all. The
byte to read is the one Apple's own identification routine returns in Y:
`FF/FE1F` is `LDA $FB55, LDX $FB57, LDY $FB59` in both ROMs, and
**`FF/FB59` is `01` in a ROM 01 and `03` in a ROM 3**. `FF/FBB3 = 06` and
`FF/FBC0 = E0`, the Apple II family's identification bytes, are the same
in both. No ROM 00 image was at hand; it is a 128 KB ROM and is expected
to read `00`.

**The rule** (`gs_accel_romcopy`). Every ROM copy starts, while the core
is held, with one read of `FF0000` that is not used and then three idle
reads, `FF/FBB3`, `FF/FBC0`, `FF/FB59`. (The unused read is for the PHY:
an idle cycle that RDY stalled as the hold began is repeated with the
address's low sixteen bits as the hold has them, and they must be the
park address's. The old copy's first read was of `FE0000` and had that
by accident; the bench's `recopy_hs` runs found it.) After the image the
reads go on, unused, at `FE0000` while the near memory is emptied, as
before. `rom3_o`
is 1 for a version of `03` between `06` and `E0`, and 0 for anything
else: the card is then what it was before it could tell, a ROM 01
machine's. It moves only in a hold, with the whole of the copy and of the
near memory's emptying still to come. The byte read is in telemetry word
8 and `rom3_o` is bit 0 of the mode byte; the firmware's `ACCEL: ROM
IMAGE VALID` line and `gs accel` print both.

**What follows it.** `gs_mmu_replica` takes `rom3_i` (its `ROM3`
parameter is still there, for the benches): the text page 2 shadow, the
`$C028` toggle and the near memory's write exclusion of `$0800-$0BFF`
follow the register in every build. Banks FC/FD are another matter: they
are the card's only where the image's memory has room for them
(`gs_mmu_decode rom_lo`, a constant of the build: `gs_accel ROM3`, now
"sixteen blocks a word for the image", or the image in the memory at the
`m_*` port). There the copy is 256 KB from `FC0000` for a ROM 3, about
92 ms, and the 128 KB from `FE0000` otherwise, as before. Elsewhere a
ROM 3's FC/FD are socket cycles: right, at the machine's pace.

**The builds of record keep the image in block RAM** (`a2mega_138B.gprj`
is `A2MEGA_GS_ACCEL_FAR_BRAM`: 64 blocks, 128 KB; the `ROM_BRAM` variant
the same), so in them a ROM 3 machine gets the two faults fixed and not
the speed of FC/FD. That needs either the image's 128 blocks (`ROM3` =
1) or the image in the far memory, and a closure of its own. (Done the
next day for `a2mega_138B.gprj`, with banks FC/FD alone in the far
memory: section 3q.)

**Simulated.** `hdl/twgs/sim/romcopy` (new): a ROM 01, a ROM 3, a ROM 01
after a ROM 3, a version of `00`, `03` with either identification byte
wrong, a floating bus, a version of `04`; with and without room for
FC/FD; every image byte against the machine's at the address it was read
from, the count and first address of the reads, `rom3_o` never moving
outside a hold. `sim/mmu`: the replica's ROM 01 build told at run time
that the machine is a ROM 3 gives the reference model's ROM 3 decode and
switches in 6,000,003 checks, as the `ROM3 = 1` build does. The broker
suite expects the four reads at the head of every copy and a test ROM
never read as a ROM 3's: 296 runs of 296; its `rom` suite with the ROM
01 image, 3,000,000 steps a run, 20 of 20 (the image read as a ROM 01's
in the two that copy it). The trace bench passes. The keyboard bench
fails in fast mode here and on the commit before this change alike
(`pass-through read 0 = 00, the socket's byte is 41`): not looked into.

**Built.** `a2mega_138B.gprj`, three placements (`tools/roll_farm.sh`,
seeds `20261226221406` to `08`), sources = commit `dbe1f5e1` with this
change uncommitted, GowinIDE V1.9.12.04-1: no setup or hold violation in
any; the worst reported slack across the three is +0.076 on `clk_gs`
(a multicycle path's) and +0.113 on `clk_sym`; 250 of 340 block RAMs.
Bitstream sha256 `b60586c3...`, `000526f1afb9fe59...`, `02159c7b...`.
None kept as a build of record, none flashed. The firmware's two prints
were not compiled (no ESP32 platform in this machine's `arduino-cli`).

**Not done.** No ROM 3 machine has run any accelerator build. The broker
suite has no ROM 3 machine model (its test ROM is 128 KB), so the step
sequence with `rom3_i` = 1 is covered by the replica's bench alone. A
ROM 00 was not read. (The suite has a ROM 3 machine since 3q.)

## 3q. A ROM 3's banks FC/FD in the far memory, FE/FF in block RAM (`ROM_SPLIT`; 2026-12-27; simulated with a ROM 3 machine; three placements with no violation; not flashed, no ROM 3 machine run)

Section 3p left a ROM 3's banks FC/FD as socket cycles in the builds
that keep the image in block RAM, because 64 blocks hold 128 KB. The
memory at the `m_*` port has the room: `top.sv` gives the accelerator a
16 MB window whatever the build, and without `FAR_DDR` the accelerator
uses the first 8 MB of it (the Mega II copy, then banks 02-7F).

**`ROM_SPLIT`** (`gs_accel`, `gs_accel_broker`; not with `FAR_DDR` or
`ROM3`) puts the image's lower half there, at `FC0000`, the address the
`FAR_DDR` build has it at, and leaves the upper half in its 64 blocks:

- the ROM copy writes each byte where it lives: one with bit 17 of the
  image's address clear goes to the queue, one with it set to block RAM
  (which no longer takes the others). The copy waits for room in the
  queue, as the `FAR_DDR` copy does;
- a far read of the image is an expansion read, and waits for the port,
  if bit 17 of its address is clear (`far_x`). Every read of a ROM 01's
  image, and of the ROM windows of banks 00/01, has it set;
- `rom_lo` is 1, so in ROM 3 mode banks FC/FD are the card's.

`a2mega_138B.gprj` (`A2MEGA_GS_ACCEL_FAR_BRAM`) is built with it. The
`ROM_BRAM` variant is not: there a ROM 3's FC/FD are still socket
cycles. A ROM 01 machine sees no difference: the bench stops a run in
which a ROM 01's image is read from the expansion memory. What a far
read of FC/FD costs on the card was not measured; in the bench's memory
it is about 27 clks, against the block memories' two, and the line it
brings stays in the near memory.

**A fault of 3p's, found with the ROM 3 machine.** The card learns which
ROM it is at the first ROM copy. Before that it takes the machine for a
ROM 01, so a write to text page 2 of banks 00/01 is not stored in the
card's copy of Mega II RAM (`SLOW_COPY`), and after the copy a read of
`E0/E1 0800-0BFF` served from that copy would have been stale. `gs_accel`
now notes such a write (`tp2_unk`) and, if the machine turns out to be a
ROM 3, takes the copy as not whole, exactly as after a write lost from
the queue: no read comes from it until the machine's next reset, which
finds the card knowing its ROM. (As with a lost write, what was written
before that reset is not in the copy.) The real ROM 3 image writes no
text page 2 in the 3,000 steps the bench runs before its copy; how long
the card's own bring-up leaves it before the first copy was not looked
at.

**The bench has a ROM 3 machine now.** `broker_test.s` assembles with
`-D ROM3` and `broker_rom3.cfg` into a 256 KB image: the same program,
the three identification bytes, data in banks FC and FD, a routine in FC
that sums a table in FD, and T31, which reads both banks, calls the
routine and writes text page 2. The reference model answers for an image
with and without room for FC/FD (`rom_hi_only`; `mmu_decode_tb` sweeps
`rom_lo` both ways). A ROM 3 run is a `+mode=copy` run, since only a copy
tells the card its ROM. The suite's `program` runs:

- `ps_*`, `js_*`: a ROM 01 on the `ROM_SPLIT` builds, 11 runs;
- `s3_*`: the ROM 3 on the `ROM_SPLIT` build, 12 runs: copy, a warm
  reset, a second copy at four steps and under a stalled idle cycle,
  reads of Mega II RAM asked from the copy (none may come from it before
  a reset; they do after one), RDY stalls every second cycle, and a slow
  expansion memory (23,580 of the copy's bytes read again for a full
  queue, the image identical);
- `f3_*`: the ROM 3 with the whole image in the expansion memory, 4 runs;
- `k3_*`: the ROM 3 on a build whose image has no room, 3 runs: its
  FC/FD steps are socket cycles.

In every one `gs_accel` beside the hand-wired design has the same pins
in every clk, and the image, and the expansion memory's half of it, are
the machine's ROM byte for byte.

**Results.** The broker suite, `all` with `ROM` and `ROM3` set: 361 runs of
361. Its `program` part is 326 (the 296 of 3p, the 30 above). Its `rom`
part boots the ROM 01 image 31 times (two of them new, on the
`ROM_SPLIT` builds: same point and write stream as the others) and, new,
the ROM 3 image (`ROM3=`, 256 KB, never committed) four times, 3,000,000
steps each: with FC/FD the socket's, split, split with Mega II reads
from the copy, and with the whole image in the expansion memory. All
four reach the same point with an identical stream of 96,731 writes;
the card reads each as a ROM 3's and the image is the machine's.
`sim/mmu` passes (the decode's 1,875,164,248 cases now with `rom_lo`
both ways; the replica's three runs of 6,000,003). `sim/romcopy` and
`sim/trace` pass.

**Built.** `a2mega_138B.gprj`, three placements (`tools/roll_farm.sh`,
seeds `20261227154442` to `44`), sources = commit `cb099d9a` with this
change uncommitted, GowinIDE V1.9.12.04-1: no setup or hold violation in
any. Worst reported slack across the three: +0.042 on `clk_gs` (3p's
three: +0.076), +0.319 on `clk_sym`, +0.670 on `clk1x`, +0.728 on
`clk_pix`. 250 of 340 block RAMs, as before; 35,107 logic cells (3p:
35,130). Bitstream sha256 `48c26e2b...`, `3f106d29...`, `bdf6a85b...`.
None kept as a build of record, none flashed. No placements of the
unchanged source were run beside them.

**Not done.** No ROM 3 machine has run any accelerator build, and none
of these bitstreams was flashed. The firmware was not touched. A real
ROM 3's first 3,000,000 steps read nothing in banks FC/FD, so on the
real image the split's read path is exercised by the test program alone.
A ROM 00 was not read. The keyboard bench's fast-mode failure (3p) was
not looked into.

## 3r. What a ROM 3's banks FC/FD hold, and what GS/OS leaves of them (2026-12-27; read from the ROM image, the System 6.0.1 disk and a MAME boot; nothing measured on a card)

Why the speed of FC/FD matters (3q), from the image itself
(`APPLE2GS.ROM2`, 256 KB) and one system disk (`SYSTEM6.2MG`, which
names itself System 6.0.1). Neither file is in the repository.

**The ROM's tool table** is at `FE/0139`: a count of 49 and a pointer for
each tool set to its table of calls, unused sets pointing at an empty
table at `FE/0265`. Twenty-one sets are in ROM, 951 calls. By the bank
their code is in:

| Bank | Tool sets (calls) | Calls |
|---|---|---|
| FC | Memory Manager (47), Sound (24), ADB (22), RAM Disk (15), LineEdit (36), Dialog (58), Scrap (19), Font (28), List (22); Scheduler 8 of 10, SANE 7 of 11, Misc Tools 4 | 290 |
| FD | Window (98), Menu (70), Control (55); Tool Locator 8 of 25, Misc Tools 2 | 233 |
| FE | QuickDraw II (212 of 217, the other five in bank E0), Desk (34), Event (28), Integer Math (42), Text Tools (36); most of Tool Locator and Misc Tools | 423 |

Each of FC and FD has under 10 KB of `00`/`FF` filler. The lower half
holds more of the toolbox's calls than the upper, and all of the
desktop's Window, Menu and Control Managers.

**What System 6.0.1 does to them, from the disk.** The ROM 3 patch file
is `System/System.Setup/TS3`, 41,700 bytes (`TS2`, a ROM 01's, is
36,665). It has a list of the seventeen sets it touches, eight bytes
each. For four of them, LineEdit, Scrap, Font and List, the entry is the
ROM's empty table: the set is taken out, and the disk's whole one
(`System/Tools/Tool020`, `022`, `027`, `028`, versions 3.2 to 3.4
against the ROM's 3.0) is loaded in its place. The other thirteen are
patched by code. `TS3` has long jumps to 108 distinct addresses in bank
FD (about 90 in the Menu Manager, 22 in the Control Manager, 12 in the
Window Manager) and 13 in FC, most of them not a call's entry: patches
that do something in RAM and go on in the ROM's routine.

**The same, from a running system.** MAME 0.289, `apple2gs` (a ROM 3),
the disk on a CFFA in slot 7, no video or sound; the system tool table
(`E1/03C0`) read from the machine's memory by a script, 8 and 200
emulated seconds after power-up. At 8 seconds every one of the 290 calls
of FC, and 231 of FD's 233, is the ROM's own entry. At 200, with super
hi-res on and QuickDraw Auxiliary, the Resource Manager and TextEdit
loaded:

| Bank | Calls in ROM | Still the ROM's entry | Now in RAM |
|---|---|---|---|
| FC | 290 | 162 | 128 |
| FD | 233 | 172 | 61 |
| FC and FD | 523 | 334 (64 %) | 189 (36 %) |
| FE | 423 | 366 | 57 |

Of the 189, 105 are the four sets replaced whole, all of them FC's. The
other 84 are single calls: in FD the Menu Manager's 27 of 70, the Window
Manager's 18 of 98, the Control Manager's 10 of 55 and 6 of the Tool
Locator's; in FC the Dialog Manager's 8 of 58, the Memory Manager's 7 of
47, Sound's 6 of 24 and 2 of SANE's. Scheduler, ADB and RAM Disk are
untouched. No call was moved to another address in ROM.

**What that says, and does not.** Under GS/OS the Window, Menu and
Control Managers still run mostly from FD, and FC still has the Memory
Manager, the Dialog Manager, Sound and ADB: the split of 3q is not
serving code the system has already replaced. Three limits:

- a call now in RAM is not ROM code gone: the jumps above say many of
  FD's 61 return to the ROM's routine, so 36 % is the most GS/OS takes;
- these are counts of calls, not of time: how often each is made and how
  long it runs was not measured, here or on a card;
- one system version, and the desktop was not seen (the run had no
  video): "the Finder is up" is taken from the video mode and the sets
  loaded.

The ROM 3 boot in the bench (3q) reads nothing in FC/FD in its first
3,000,000 steps: nothing that early calls these sets.

## 3s. The clock to 115 MHz: 57.5 MHz steps (2026-12-30; simulated; three placements with no violation; run 3 on board #2: BenchmarkV2 55.44 MHz, no dashes)

The accelerator's clock in the full core (`a2mega_138B.gprj`) goes from
105 to 115 MHz. A local step is two clks, so 17.4 ns where it was 19.0:
57.5 MHz steps against 52.5. No step path in the core, the broker or the
memories was made faster for it (the source changes below take the ROM
copy's paths off the front, and nothing else). The whole gain is the difference between
two sets of delay figures in the tool, so the section says first what that
difference is and what it assumes of the card.

**The tool's delay data.** Timing closure is the tool's sum of cell and
wire delays against the period. For this part (`GW5AST-LV138PG484AC1/I0`)
GowinIDE V1.9.12.02 and later use different figures from the older tools,
and the release note says so (RN100-1.9.12.02E, 2026-03-09: "Updated
commercial-grade delay data for Arora V devices"; "STA selects different
delay models according to the configured VCC of the device"). Measured on
a small design for the same part:

| tool, setting | corner the report names | flip-flop clk to Q |
|---|---|---|
| V1.9.11.03 Education, default | Slow 0.855V 0C C1/I0 | 0.382 ns |
| V1.9.12.04-1, default | Slow 0.873V 0C C1/I0 | 0.344 ns |
| V1.9.12.04-1, `set_operating_conditions -grade i -model slow -speed 0 -setup` | Slow 0.873V -40C I0 | 0.382 ns |
| V1.9.12.04-1, core voltage set to 1.0 | Slow 0.97V 0C C1/I0 | 0.313 ns |

The whole path scales the same way: the default of the newer tools is
0.900 of the older tools' figures, which are what the newer tools call
industrial grade at -40 C. (In two reports of this core, one by
V1.9.12.01 and one by V1.9.12.04-1, 20 of 21 distinct LUT delays and 6 of
7 clk-to-output delays are in that ratio.) It is not the project or the
machine it is built on: the part number and the core voltage setting (0.9)
have not changed since 2026-08-31, no SDC sets operating conditions, and
the Education tool on the same Mac still gives the old figures.

So every build since the move to V1.9.12.04-1 (2026-12-15, section 3o) is
signed off at commercial grade, the 105 MHz ones included. In the older
tools' terms this core holds about 105 MHz: section 3b gave up 110 MHz
with V1.9.12.01, and V1.9.11.03 Education does not close it at 105
(section 3o).

**What that sign-off assumes.** A junction between 0 and 85 C and a core
between 0.873 and 0.927 V: the reports' two corners are setup at "Slow
0.873V 0C" and hold at "Fast 0.927V 85C" (the older tools': 0.855 and
0.945 V). The 138K SOM's core regulator (Sipeed's schematic for
the 30354 SOM, sheet 2: U3, a 0.6 V reference into 27 k over 47 k, 1 %)
is set to 0.945 V, and reaches the core pins through a ferrite bead. That
is 72 mV over the setup corner, which is the one the 115 MHz clock leans
on, and 18 mV over the hold corner before whatever the bead drops. The
voltage at the die under this core's load has not been metered.
nand2mario's projects for this SOM, and Sipeed's examples from September
2024 on (five of sixteen in the local clone), use the same part number
and core voltage setting; Sipeed's launch examples of March and April
2024 select `C2/I1`, the faster grade (nine), or the ES part (two). None
sets operating conditions. Which mark the fitted
chips carry has not been read; `C1/I0` is the slowest grade the part
comes in.

**How far the same source goes.** `3e42fe9d` with nothing but the PLL
ratio and the period changed, three placements at each rate (slack is
`clk_gs`'s worst, after the constraints' 0.5 ns):

| `clk_gs` | steps | placements with no violation | `clk_gs` slack, ns |
|---|---|---|---|
| 110 MHz | 55 MHz | 3 of 3 | +0.013, +0.040, +0.292 |
| 112.5 MHz | 56.25 MHz | 3 of 3 | +0.141, +0.083, +0.006 |
| 115 MHz | 57.5 MHz | 3 of 3 | +0.018, +0.001, +0.056 |
| 120 MHz | 60 MHz | 0 of 3 | -0.045, -0.229, -2.184 |
| 125 MHz | 62.5 MHz | 0 of 3 | -0.070, -0.304, -0.430 |

The placements asked for 125 MHz reached 123.9, 120.4 and 118.6 MHz, so a
120 MHz bitstream can be had by rolling until one lands, which is not
closure. These fifteen are experiments (`/Volumes/Storage/a2fpga_rolls/
gs{110,1125,115,120,125}_3e42fe9d_04-1`, each with a `DO_NOT_FLASH.txt`):
they have neither the rate report nor the scaled window below.

**The change** (`b5de897b`).

- `top.sv`: the PLL's multiplier is `GS_CLK_MDIV` (50 MHz x MDIV / 10),
  23 unless `A2MEGA_GS_ACCEL_110`, `_105` or `_100` is defined (22, 21,
  20), and `gs_accel` is told the rate (`CLK_KHZ`).
- `gs_accel`: the one time in the accelerator that is counted in clks and
  must stay a time, the speed rules' keyboard-micro window (section 3o:
  19.5 us), is sized from the rate. `ADB_CLKS` is 2243 at 115 MHz (19.504
  us), 2145 at 110, 2048 at 105 as before.
- Telemetry word 12 carries the rate in its upper half, in units of 10
  kHz: `2CEC057E` on a good start at 115 MHz, where it was `0000057E`.
- Firmware (`telnetd.c`, the `gs` line): PHI2's period and high time are
  counts of the card's clk, and are now divided by the rate the gateware
  reports. The line ends `card clock 115.00 MHz`; for a bitstream that
  reports none it assumes 105 MHz for accelerator gateware (right for
  the builds of 2026-11-13 to 12-29, not for the few 110 MHz ones before
  them) and 110 MHz for the S6 socket gateware, and says `(assumed: not
  reported by this gateware)`. It compiles for the 1.0a5 board and
  has not been loaded. Firmware from before this change works with the
  new bitstream; its PHI2 figures read 4.5 % long (its constant is
  110 MHz's, section 3's rate, and was 4.5 % short for every 105 MHz
  build).
- `a2mega_138b.sdc`: `clk_gs` at 8.696 ns, and the same figure in the
  step's clock-enable limit. The fall-back rates are built against this
  period, which over-constrains them. A build for the older tools needs
  the define `A2MEGA_GS_ACCEL_105` and the period, waveform and limit at
  105 MHz together; the file says so.

**What follows the clock.** Everything in the socket PHY is a count of
clks, so each time is 8.7 % shorter:

| | clks | at 105 MHz | at 115 MHz | against |
|---|---|---|---|---|
| PH2's fall at the pin to the clk edge that registers the next address, fast mode (issue point 0, [the dashes' fix of 2026-12-05](a2mega_psram_accel_placement.md#round-6-2026-12-05-the-dashes-fix-merged-and-the-instrument-gated-out)) | 4 to 5 | 38.1 to 47.6 ns | 34.8 to 43.5 ns | earlier is the direction that cured the dashes; 3.3 to 4.1 ns earlier than any card had run. **On the card 2026-12-30 the desktop is clean** |
| high samples in a row before a low one is a fall (`FALL_HIGH`) | 8 | 66.7 to 76.2 ns of high | 60.9 to 69.6 ns | PHI2 is high for 200 ns and more |
| BE low before the card lets go (`BE_MIN_CLKS`) | 12 | 114.3 ns | 104.3 ns | the FPI's pulse, about 66 ns as measured |
| PHI2 taken as stopped after (`ALIVE_BITS`) | 131,072 | 1.25 ms | 1.14 ms | a PHI2 period of about 1 us |
| a stray high pulse on PH2 that is certain to be ignored | less than 1 | 9.52 ns | 8.70 ns | **the pulse of 2026-11-24 was never measured** |

The speed rules pace on the machine's PHI2 and do not move. A loop that
runs on the card with no socket cycle in it is 8.7 % shorter; the rules
that exist for such loops (section 3m, section 3o) count PHI2 cycles or
real time.

**Three placements of that source: two of three.** One missed by 0.097 ns
(two endpoints); the others had `clk_gs` at +0.010 and +0.018. With the
experiment's three (the base source with only the ratio and the period
changed), five of six placements at 115 MHz close, which is not the rule. Both failing endpoints were in one group that
is no part of a step: **the PH2 sample registers into the ROM copy's clock
enables** (`ph2_s_2` to `u_copy/rom3_o`, five levels, and to `u_copy/n`, seven;
two thirds to three quarters of the delay routing; 56 paths of the group
listed). The group was at
-0.097, +0.472 and +0.053 in the three, with the copy's state into the
near memory's data blocks (+0.130 at its worst) and into the PHY's issue
wait (+0.272) behind it. A source change, not another placement:

**The ROM copy off the one-clk front** (`e622d0d4`, and `c4b6f64f` for
what was taken back).

- `gs_accel_romcopy`: the broker's strobe, its byte and `ready_i` are
  registered in the module, and the state machine reads those. Every
  clock enable in the copy now hangs off registers, its own and the
  broker's (`held`, the queue's `wbusy`), with the fall event no longer
  in front of any. The
  copy acts one clk later: its address moves two clks after the fall
  event, which is the clk the PHY takes the next cycle's address at the
  board's issue point (a recopy from fast mode), and no later. There is
  no spare clk there, so a second register here would be a fault; a first
  copy, a native or a paced one has one spare clk where it had two.
  `usable_o` is one register, equal to `valid_o | (busy & was_valid)`
  (asserted in simulation).
- `gs_accel_broker`, `gs_accel`: the near memory's data blocks and the
  step's write record take the write address without the flush's index
  (`nm_dwa_o`). A flush writes tags alone, and no step ends and no data
  block is written during one (asserted in simulation).
- The ROM copy bench issues its reads two clks after a strobe, the PHY's
  real minimum, where it had one.

**A fourth change was made and taken back.** `e622d0d4` also made the
PHY's fall event a register. To be in the clk it was in, that register
has to be made a clk ahead, and so from `ph2_s[0]`: the one flop that
samples the PH2 pin, which until then nothing but the next flop of the
synchroniser read. Two flops that take an unsettled signal at one edge can
take it differently, and the fall event is then seen in two clks running
or not at all for that PHI2 fall. The equality that was asserted in
simulation holds for ideal flops and says nothing about this; no
placement does either. Three placements of `e622d0d4` closed and are not
to be flashed (`/Volumes/Storage/a2fpga_rolls/gs115cand_e622d0d4_04-1`,
`DO_NOT_FLASH.txt`). It was found by the independent check of that commit
reading the source, not by a bench. `c4b6f64f` puts `gs_socket_phy.sv`
back as it is in `b5de897b`, which is the PHY of every build that has run
on a card since 2026-11-24 (when the PH2 pin stopped clocking a flop),
with a comment saying why the event stays a gate. In the
synthesized netlist of `c4b6f64f` the first flop has the one load again.
The other three changes are what took the copy off the front, and they
stay.

**Built: three of three** (`a2mega_138B.gprj` from `c4b6f64f`, the
documentation uncommitted; the two commits after it change benches only; `tools/roll_farm.sh`, GowinIDE V1.9.12.04-1,
its default delay data). No setup or hold violation on any clock in any
of the three; `hr_pin_check` passes in all; the same 22 "Undeclared
symbol" and EX1998 lines (2 and 20) as the base commit, none in the
accelerator. Slack is the
worst listed path's, after the 0.5 ns the constraints take from the seven
clocks that carry it:

| run | build stamp | `clk_gs` | `clk_sym` | `clk_pix` | `clk_mem` | bitstream sha256 |
|---|---|---|---|---|---|---|
| 1 | `20261230191609` | +0.006 ns | +0.226 | +0.795 | +1.640 | `a21964f69ee8c14e...` |
| 2 | `20261230191610` | +0.054 ns | +0.025 | +0.068 | +0.907 | `68758be911c114f4...` |
| 3 | `20261230191611` | +0.018 ns | +0.783 | +1.297 | +1.600 | `a1cf94306a0042a9...` |

Kept in `/Volumes/Storage/a2fpga_rolls/gs115cand_c4b6f64f_04-1`
(`PROVENANCE.txt`). What sets `clk_gs` in all three is the step itself, two clks from a
near-memory data block into the core's registers: through the ALU in runs
2 and 3, the opcode into the microcode register in run 1. The copy is not at the front in any: the PH2 samples into the copy
+1.561 at the worst (one path listed, into the copy's new strobe
register), the copy's state into the broker +1.105, and the copy's own
counter +0.316 in run 3. 35,474 to 35,908 logic cells, 29,841 or 29,842
registers (`b5de897b`: 29,834), 250 of 340 block RAMs.

Three things about what "closed" means here:

- `clk_gs` closes at the zero line. Its margin is the 0.5 ns of the
  constraint and nothing beyond it, and it is a margin under the tool's
  commercial figures: a junction of 0 to 85 C and 0.873 V or more at the
  core (and no more than 0.927 V for the hold result).
- The hold result is the tool's count of violated endpoints and its
  total-negative-slack table, both zero. The constraints ask for a hold
  listing only at the HyperRAM pads, so the reports give no design-wide
  least hold slack, and the "hold" columns of the farm's `summary.txt`
  are not one (`tools/roll_timing.py`; so before this change).
- Run 2's DisplayPort clocks are thin (+0.025, +0.068). They are tail
  values of path families that every roll of this core has, not something
  the change made; run 3 is the one to put on a card, run 1 the second.

**Simulated** (`sim/broker/run_gs_broker_sim.sh` with `BCLK` and `ISSUE`;
the accelerator's files as in `c4b6f64f`, the benches as in `f68c8d20`):

| clock | issue point | builds | runs | failed |
|---|---|---|---|---|
| 115 MHz | 0 (the card's) | all | 362 | 0 |
| 115 MHz | 1 (every build before 2026-12-05) | board | 211 | 0 |
| 110 MHz | 0 | board | 211 | 0 |
| 105 MHz | 0 | board | 211 | 0 |
| 105 MHz | 1 | board | 211 | 0 |
| 100 MHz | 0 | board | 211 | 0 |

1,417 runs. In all six the ROM 01 boot gives step hash `6012b76169ecc820`
and 128,393 writes, and the ROM 3 boot `1b89f5bb141fcf3a` and 96,731: the
same steps at every clock. The keyboard, arm, socket, ROM copy, trace and
slot capture benches pass (the ROM copy bench as in `594c1bf9`, which
changes that one file). Against the 1,411 runs of `c4b6f64f`'s own
benches: 1,038 logs are the same but for the simulator's own lines, 373
differ in the one line the bench now prints more of (a copy's summary),
and six are the new run.

What the card puts on the socket, worst over the board builds' runs at
issue point 0 (the card's), against what the bench requires:

| | limit | 105 MHz | 110 MHz | 115 MHz |
|---|---|---|---|---|
| address valid after PHI2 falls, latest (tADS) | 75 ns | 67.1 | 64.6 | 62.2 |
| bank byte valid, latest (tBAS) | 75 ns | 68.1 | 65.6 | 63.2 |
| write data valid after PHI2 rises, latest (tMDS) | 70 ns | 57.6 | 55.5 | 53.5 |
| address held after PHI2 falls, least (tAH) | 20 ns | 48.1 | 46.4 | 44.8 |
| bank byte held after PHI2 rises, least (tBH) | 20 ns | 43.1 | 40.3 | 40.3 |
| write data held, least (tDHW) | 20 ns | 48.1 | 46.4 | 44.8 |

Every figure is identical, run for run, to `e622d0d4`'s: the PHY going
back changed nothing a bench can see. The least bank-byte hold is from a
handful of special runs and lies 4.4 to 6.1 ns under the 4 clks + 10 ns
of the rest (6.1 at 110 MHz, one run); the same kind of outlier is there
at every clock of the suite, in different runs, and its cause was not
found. At issue point 1 the least bank-byte hold is 40.0 ns at 115 MHz
and 42.5 at 105; the other rows are no worse there.

**What the benches did not do before, and do now** (`c4b6f64f`,
`f68c8d20`, `594c1bf9`). Each was shown to matter with must-fail
controls: copies of `gs_accel_romcopy.sv` with one fault put in, which
the bench has to fail.

- **A ROM copy cut short.** No bench took the copy's abort paths: a copy
  of the module with the `usable` clear dropped on one of them passed the
  33 broker runs it was put to and the ROM copy bench, and no run of the
  suite cut a copy. The ROM copy bench now cuts a copy in every state it can be
  left from (before the hold is answered, before the first read, at each
  of the three identification reads, among the image's reads, in the
  flush), by `ready_i` and by the broker's `held`, and runs a whole copy
  after each. Of 28 fault copies on the abort paths all fail; 18 passed
  when the bench cut three states by `ready_i` alone.
- **Bytes read again.** When the expansion memory's write queue is full
  at a strobe the copy reads that byte again, the image's last byte like
  any other. The broker bench took a repeat of the last byte for a fault
  (`f3_xslow` at 100 MHz, the only run that had it; the same failure on
  `b5de897b` and with main's bench). `c4b6f64f` let it through, and with
  it any number of reads of the last byte. Now a copy run ends with two
  checks: the copy's own sum is the machine's ROM's, and the bytes read
  again are as many as the strobes that found the queue full.
- **The last byte against a full queue at every clock.** `f3_xslow` has
  it at 100 MHz and at no other rate. `f3_xvslow` is a memory that takes
  more than two PHI2 cycles a byte, so nearly every byte finds the queue
  full at least once (410,000 to 511,000 repeats at 115 to 100 MHz, the
  last byte once or twice), and the run fails if the last byte was not
  read again. Not every byte, as this section first said: a reviewer's
  instrumented copy counted 90 to 716 of the 262,144 taken at their first
  strobe, and which ones depends on the phase the copy starts in. So
  the last byte's place among the repeated ones holds at the suite's four
  clocks as the suite stands, and a change to the cycle count before the
  copy could move it and fail this run on a correct copier.
- **A full queue in the ROM copy bench.** It tied the queue's flag low.
  It now makes two copies with the queue full at chosen strobes (the
  image's first byte, every address ending in 7, twice running at those
  ending in 37 and at the last byte) and counts: 4 + the image + the
  strobes that found it full, to the read.

Of 12 fault copies in the image's reads and the emptying (a byte taken
twice, a byte dropped, a read for nothing, the emptying's reads at wrong
addresses), each fails at least one run of the broker suite. The three
that act only when the last byte meets a full queue had nothing to act
on in any run `c4b6f64f` had at 115 MHz; they fail `f3_xvslow`, and the
ROM copy bench as well. (`f68c8d20`'s message counts four such. The fourth acts only in
a second copy and fails `f3_recopy`, on a check older than this branch.)

**Against `b5de897b`: one clk.** The copy acts one clk later. Where the
end of a copy falls next to a PHI2 fall that clk shows at the socket, in
one of two forms: the first cycle after the copy goes out at the fall + 3
clks where it went out at fall + 2, or the copy ends one PHI2 cycle later
behind one more idle read (a recopy ends with one more read of `FE0000`
where there was an idle read of `FF0000`). Whether it falls there depends
on the image, the configuration and the issue point: in the bench it does
with the ROM 01 test ROM at issue point 0, and not with the ROM 3 test
ROM or at issue point 1. On a card the phase of a copy's end against PHI2
is to be taken as arbitrary. Neither form is new: in the runs that cut
a copy and make it again, each timeline of `c4b6f64f` is, clk stamp for
clk stamp, `b5de897b`'s with the cut at another delay. The steps taken and the write stream
are the same (ten runs by their steps and writes, nine of the suite's runs
pin by pin in every clk, four ROM boots by their logs: idle-cycle totals
differ by 18 to 116 in 192,000 to 236,000).

Two boundaries moved by that clk, neither widened. A copy request in the
one clk the card becomes ready is ignored where it was taken, and one in
the clk it stops being ready is taken and cut where it was ignored (for
a first copy the firmware asks again). And whether a byte finds the queue full is decided
with the queue's state in the clk after the strobe, where it was the
strobe's clk; in the slow-memory runs at 115 MHz no decision changed.

**Checked independently**, twice, by reviewers given the commits, the
author's summary of each change and the logs, and told to take every
claim to the source themselves; each first-round finding was then put to
a second reviewer whose brief was to refute it and to name what the
first had missed.

- Of `e622d0d4`: no bench cutting a copy short (first round, upheld);
  the one-flop synchroniser above and the 100 MHz bench fault (both found
  by the second round, and put to no third). All three are what
  `c4b6f64f` answers.
- Of `c4b6f64f`: nothing that changes a synthesized file.
  - *Placements.* The three results re-derived from the raw reports. The
    constraints differ from the base commit's by the `clk_gs` period and
    one `set_max_delay`, with no exception added or widened; the pin
    tables are the same in every roll.
  - *Clock crossings.* 76 signals enter `clk_gs` from outside it. In the
    synthesized netlist of each of the three rolls all 67 first-stage
    flops have exactly one reader, the next stage. (The scan lists 68
    entries. The other is the PHY's `wd_again`, whose clock enable takes
    the PLL's lock and start-up terms from outside `clk_gs` and which has
    eight readers; the PHY differs from the base commit's by a comment
    only.) (Roll 2's netlist kept
    from the roll; rolls 1 and 3 synthesized again with their build
    stamps, and roll 2 done the same way reproduces the roll's netlist
    in every plain line but comments, the date and the source paths; the
    encrypted IP blocks, 45,536 lines of 573,329, are encrypted afresh on
    every run and cannot be compared). The copy's new registers read only
    `clk_gs` registers.
  - *Behaviour.* 1,410 of the 1,411 runs give the same log as
    `e622d0d4`; the other is the 100 MHz run above. Against `b5de897b`,
    the one clk above and nothing else.
  - *Benches.* The three gaps the list above closes: the loosened
    last-byte check, the abort paths a cut did not reach, no run at 115
    MHz with the last byte against a full queue.

**Not covered by any of the above.**

- The accelerator's 38 socket pins carry no I/O delay constraint, as
  before: the bench's socket times assume ideal pads, and the placement's
  pad delays are in no report.
- The hop from the first flop of a synchroniser to the second has no
  constraint of its own. From the delay tables' floors the first flop has
  2.3 ns or more to settle in an 8.7 ns clk; no report lists the path.
- The PH2 filter is one-sided: a high pulse shorter than a clk in the low
  phase is ignored, a single low sample in the high phase is a fall. So
  before this change; the window of eight high samples is 61 to 70 ns
  where it was 67 to 76.
- A copy cut among the image's reads still raises the copy's write enable
  for two clks after `busy_o` and `hold_o` have fallen (the write-enable
  pipeline runs on). Older than this branch. The image is invalid by then
  and the next copy writes all of it; with the ROM in the expansion
  memory it is a write into that memory's queue after the hold was
  dropped. The ROM copy bench does not look at the write port after a
  cut, and no broker run cuts a copy.
- The broker bench's step hash counts wait slots (a `WAI`'s), and a
  one-clk shift at the pins changes neither the hash nor the step count:
  equal hashes do not show equal pins. So before this change.
- Things a reviewer noted that this change did not make and did not
  touch: the PHY and the broker each keep their own sample chain of RDY
  (one chain in the netlist; they must not be let drift apart); the PHY's
  port comment calls `armed_i` asynchronous-safe and it is not (`top.sv`
  passes a `clk_gs` register); the arm bits cross through combinational
  logic; the DDR3 port's gray pointers cross unregistered.
- No simulation here has a placement's delays in it, and none models an
  unsettled flop.
- The fall-back rates (`A2MEGA_GS_ACCEL_110`, `_105`, `_100`) have been
  simulated and never synthesized.
- Left open by a review of the two bench commits (`f68c8d20`,
  `594c1bf9`): two readers, the second set to refute the first. Neither
  found anything that must be fixed, and no new check failed the
  unmodified design in any suite run either made (the second: all 65
  copy runs of the program suite at 115 MHz and 54 of them at 100 MHz,
  the two slow-memory runs at all eight clock and issue points, the nine
  ROM-suite copy runs at full length at 115 MHz). What they leave, read
  from their reports and not run again here:
  - `f3_xvslow`'s check on the last byte (`+lastrep`) holds by phase and
    not by construction (above). One more RDY stall next to the last
    byte, put in by a switch in a copy of the bench, fails the
    unmodified design on that check alone at 105 MHz; 23 other
    placements of the stall pass, and no suite run has it. A later
    change that shifts the cycle count before the copy can so fail this
    run on a correct copier.
  - That case belongs to the copier with the whole ROM in the expansion
    memory (bench build 2g). The build this core selects splits the ROM
    (`A2MEGA_GS_ACCEL_FAR_BRAM`, bench build 2j): its last byte goes to
    block RAM with the queue long idle and cannot find it full. The
    copier is one module in both.
  - No cut-short case puts the abort in the clk of a strobe, which is
    where a /RES puts it unless it ends a RDY-stalled cycle. The two
    fault copies made for this end as the unmodified copier does with
    the real PHY and broker: cover not had, and no fault shown.
  - The ROM copy bench does not read the emptying's index. One fault
    copy there is real (the index not cleared when the emptying begins;
    after a /RES inside the emptying the next copy leaves near-memory
    entries behind on the bench build without `NEAR_LINE`) and passes
    every suite run, since no broker run cuts a copy. An index that
    skips is caught by the broker bench's count of entries left, on
    that one build only.
- Found in passing and left as they are: `tb_cpu_bench.sv` does not end
  under Verilator 5.054; `tb_gs_socket.sv` has three declarations set once
  at time zero under Verilator 5.054, which leave one check unable to fail
  and weaken another; `run_slotcap_sim.sh sticky` fails with two errors;
  `gen_fast_mcode.py` no longer reproduces `mcode.sv`;
  `tools/roll_timing.py`'s hold columns (above); `tools/roll_farm.sh`
  keeps no synthesized netlist, and calls a tree dirty for its
  documentation; `tools/flash.sh` as it was on this branch before the
  merge with main took the first ESP32 on USB and had no way to name one
  (below; main has `USB_SERIAL=` for it since `a433fa42`, the same
  evening, and the merge brings it).

**On the card.** Run 3 was written to board #2 (the 138K card, ESP32
`90:DA:72:49:CE:08`) on 2026-12-30 at 21:00 over USB, the Apple off, at
the first attempt and with the read-back verify. Two cards were on the
Mac's USB (an a2p25 being flashed by other work), so the loader was
pinned to this one's serial number through a wrapper; the branch's
`tools/flash.sh` of that evening would by itself have taken whichever
came first (main's takes `USB_SERIAL=`, `a433fa42`). It replaced build stamp
`20261227234040` (the 105 MHz build of 2026-12-27, still in
`fb_merge_0f607f8f_04-1`, and the image to go back to). The card then
reads build stamp `20261230191611`, and telemetry word 12 `2CEC057E`:
the gateware reports 115.00 MHz, memory ready, no queue overflow. Its
firmware is older than this change and prints PHI2 4.5 % long (447.0 ns
a cycle for 427.6); nothing but the print uses the figure.

In the ROM 01 IIgs from about 21:15, a cold start with USB out: the
machine starts, copies its ROM and arms. BenchmarkV2, one run (times in the
program's ticks, whole; section 3h: about 49 to the second):

| | ticks | "actual MHz" |
|---|---|---|
| sieve | 18 | 57.92 |
| string sort | 50 | 58.46 |
| floating point | 25 | 51.42 |
| Gamm (FPE mix) | 84 | 48.96 |
| Fibonacci | 88 | 57.88 |
| integer math | 68 | 58.02 |
| **average** | 333 in all | **55.44** |

The 105 MHz build of record on this card gave 50.42 to 50.53 and 365.0 ticks:
365.0 / 333 = 1.096, and 115 / 105 = 1.095. The desktop is clean, no
dashes, at an issue point 3.3 to 4.1 ns earlier than the one that cured
them. Read from the card at 21:19, 21:22 and 21:46: 527 and then 934 million
socket cycles, no stall, the BE filter never tripped, fast mode (mode
`9A`) at issue point 0; one complete ROM copy since power-up (how many tries it
took is in the firmware's log, which was not read), its sum `7EE8` as on
every ROM 01 start; both verify counts 0. The verify counts compare in
paced and native modes only (the bring-up's two seconds before fast
mode), and in this build count reads of the ROM image only: card RAM's
mismatches are counted apart, in telemetry word 30, which was not read.
They say nothing of the steps taken in fast
mode, which the benchmark running to its end with the right ratios is
the only evidence for so far.

Two more, over telnet at 22:10 with the machine idle at its desktop
(`card_paced_2026-12-30.log`, `card_recopy_2026-12-30.log` beside the
rolls):

- **Card memory at the machine's pace after fast mode.** `gs accel slow`
  for 21.5 s (mode `8A`, about 52 million socket cycles, the last
  addresses in banks 00 and 02), then `gs accel fast`: both verify counts
  0 before, during and after. Every ROM-image byte the card gave in that
  time was the byte on the socket. That is all the two counts can show
  in this build (`VFY_RAM` 0): card RAM's mismatches go to word 30, which
  was not read, and the E0/E1 count cannot move. (The count is live in
  this mode: at 105 MHz on 2026-12-18 a slow round of 20 Control-Resets
  ended at 2, unexplained, section 3o.)
- **A recopy from fast mode, twenty times.** This is the case with no
  spare clk (above), and no card had run it at any rate: the firmware
  never asks for a second copy once fast mode has run, so it was asked
  by hand (`gs set 29 0x33`, then `0x3B`: the copy bit down and up, about
  0.8 to 1.05 s apart, the wait varied by 50 to 270 ms from one to the
  next). Twenty of twenty: the copy count up by one each time
  (1 to 21), the sum `7EE8` each time, mode `9A` after each, no stall,
  no BE trip, the cycle count moving. `gs accel go` then gave the
  bring-up back to the firmware, which adopts fast mode and writes
  nothing.

**Not yet run on the card:** warm resets (Control-Reset and
Control-Open-Apple-Reset, under section 3o's conditions, with `gs accel
rules off` as the control that must bring 0911 back); a cold start with
USB in before power-on, in the power orders of 2026-11-24 (section 5);
a soak of
an hour or more, warm and from cold; a floppy boot under the speed
rules; a ROM 3 machine; the firmware of this change; the core's voltage
at the die (0.873 to 0.927 V is what the sign-off assumes). On a fault:
read register `7E` and the counters before anything is flashed again.

**Merged with main: what is built, and the build of record.** The three
placements above are of `c4b6f64f` on its own base (`3e42fe9d`). Main
had moved past that base in files of this project by the time the
candidate was built, and moved in them twice more while the merges were
being placed, so three merges were built. The last, `98dbd741`, is the
source this change puts on main.

- **Main at `bdfa63f2`** (23 commits; nine files of this project: the
  a2p25's features behind parameters, in the bus, the memory, the
  DisplayPort AUX channel and transmitter, the DOC's fetch cache and the
  frame buffer). The merge (`9057a8de`, never pushed) synthesized with
  the candidate's run 2 stamp (`20261230191610`) has that run's counts
  in every one of the 284 instances of the synthesis report (31,963
  LUTs, 29,841 registers, 3,333 ALUs, 236 block RAMs); the netlists
  differ in names only (the new generate blocks' prefixes, renumbered
  nets). Placed with the candidate's run 3 stamp it gives that run's
  bitstream: all 36,570 data lines of the `.fs` equal, the one differing
  line the "Created Time" comment. So the image on
  board #2 is also a build of that merge, and those nine files add
  nothing to this core. (The synthesized counts move with the build stamp
  alone: `c4b6f64f` gives 32,391, 31,963 and 31,943 LUTs with its three
  stamps. A first comparison, across two stamps, read as 283 LUTs added
  by main and was wrong.)
- **Main at `0147af7d`** (the fork's pull requests 106 and 107, merged at
  23:30 and 23:37; three files of this project). `top.sv`: the
  SuperSprite mix and its border give way to the Apple plane under the
  ESP32 menu, which is new logic in this core. `apple_memory.sv`
  (`SHADOW_WR_ADDR_REG`) and `hyperram_ctrl.sv` (`SHORT_ENABLES`) are
  a2p25 timing features this core leaves at 0: the first is pruned
  whole; the second leaves two flops in this core's controller
  (`st_idle`, `st_xfer`, declared `syn_preserve`), each read by its own
  next-state LUT and nothing else. With the same stamp as above (the
  candidate's run 2, like for like): 31,905 LUTs and 29,848 registers in
  all. Those totals are not a measure of what the two pull requests
  added: nearly all of the 58 fewer LUTs are inside the accelerator,
  whose sources are the same in both merges (the mapper moves logic
  across module boundaries from one netlist to the next), and two of the
  seven more registers are the two flops. No file under `hdl/twgs`
  differs from this branch and the accelerator's benches compile none of
  the three, so the 1,417 runs above are of the accelerator as merged.
  Of the other benches run on the merged tree, eight pass
  (`sim/apple_memory`, `sim/hyperram_ctrl`, `sim/apple_bus`, the
  slot-capture bench, `sim/aux_interface`, `sim/doc5503`'s
  `run_fetch_cache_ram.sh`, `sim/framebuffer_1080p`'s `run.sh` and
  `run_wr_fifo.sh`), `run_fb_starve_sim.sh` runs to its end (it prints
  figures and gives no verdict; no pixel word dropped) and one fails:
  `run_osd_text_bank_sim.sh`, 8 errors in 274 checks. It fails with the
  same count on main at `0147af7d`, `b9df9df6` and `bdfa63f2` and on this
  branch before the merge (`fc7085d7`), in clean checkouts, so it is
  older than this change and than the merge; it was not looked into
  here. Three that need `iverilog` were not run, the tool not being on
  the build machine (`sim/doc5503`'s `run.sh` and `run_fetch_cache.sh`,
  `boards/a2mega/tests`' `psram_test_top`). `sim/hyperram_ctrl` steps the
  controller as it was before pull request 107 beside the new one with
  the parameter at 0 and at 1, and its list has no row for this core's
  own parameters (`PROTOCOL` 2 with `HS_RETIME` 1); run here with them,
  three seeds of three million clks each: no difference on any output.
- **Main at `10633f93`** (pull requests 108 and 109, 00:05 and 00:43 on
  2026-12-31, after the placements below; 108 has no file of this
  project, 109 has two). `hdl/disk/hdd.sv` and `esp32_ospi_connector.sv`:
  the a2p25's one HDD sector buffer shared by the card and the ESP32,
  behind `DIRECT_BUF` and `HDD_DIRECT`, which this core leaves at 0. At
  0 the card's buffer, the connector's window memory and their
  registers move into named generate blocks and nothing else changes;
  the SDC names nothing in either module. `sim/disk/run.sh`'s three
  benches of the card as this core builds it pass on the merge (its ROM
  test needs `py65`, which the build machine lacks, and was not run);
  `run_direct.sh`, which is of the a2p25's mode, passes. No bench
  compiles the connector's window.

Three placements of the merge with `0147af7d` (`1bb27050`; the same farm
and tool, 23:41 to 23:54): no setup or hold violation on any clock in
any; `hr_pin_check` passes in all; the same 2 and 20 warning lines.
Synthesized again with each run's stamp, each netlist gives the same
list as `c4b6f64f`'s three: 67 first-stage flops with one reader, and
the PHY's `wd_again` (above).

| run | build stamp | `clk_gs` | `clk_sym` | `clk_pix` | `clk_mem` | bitstream sha256 |
|---|---|---|---|---|---|---|
| 1 | `20261230234134` | +0.059 ns | +0.091 | +1.071 | +1.891 | `76d0ce48c68ca30e...` |
| 2 | `20261230234135` | +0.217 ns | +0.945 | +0.851 | +1.224 | `7a5cf9ec8c67caa2...` |
| 3 | `20261230234136` | +0.025 ns | +0.807 | +0.335 | +1.078 | `03fc719a6befad3c...` |

Kept in `/Volumes/Storage/a2fpga_rolls/gs115merge_1bb27050_04-1`
(`PROVENANCE.txt`).

Three placements of the merge with `10633f93` (`98dbd741`), with the
same three stamps (00:45 to 01:01 on 2026-12-31): each bitstream equals
the run above with its stamp in every data line (35,290, 36,061 and
35,034 lines), the one differing line the "Created Time" comment. The
timing reports give the figures of the table, the pin check the same
margins, and the build logs differ from the runs' above in line numbers
inside the two changed files and in times, nothing else: the same
memories extracted, the same 2 and 20 warning lines. So the table is
also `98dbd741`'s, and the three bitstreams are builds of both merges.
Kept in `/Volumes/Storage/a2fpga_rolls/gs115merge_98dbd741_04-1`.

Run 2 is the build of record committed with this change
(`boards/a2mega/impl/pnr/a2mega_138B.fs`, the file of the first of the
two farms). **It has not run on a
card.** What ran on board #2 is run 3 of `c4b6f64f`: this accelerator at
115 MHz without pull requests 106 and 107, that is, without the
SuperSprite's menu change and without the HyperRAM controller's two
added flops (the commit message of the build of record names only the
first). The build of record before it (`bcc28711`: the SuperSprite
change at 105 MHz) had not run on a card either, by its own commit
message. Owed on a card with this image, beside the list above: the
DisplayPort link coming up, and the SuperSprite under the menu.

## 3t. 120 MHz, 60 MHz steps: a screened build, not the default (2026-12-31 and 2027-01-01; simulated; 120 MHz closes in about nine placements of ten; the default stays 115 MHz, three placements with no violation; not flashed)

This section tried to take the accelerator's clock in the full core
(`a2mega_138B.gprj`) from 115 to 120 MHz: a step of 16.7 ns where it is
17.4, 60 MHz steps against 57.5. It does not close in every placement,
by any means found, so the outcome is:

1. **the default stays 115 MHz**, and keeps three things built on the
   way: a load in the core that the two-clk constraints did not describe
   goes under the step enable (`6fc81b4a`); decimal ADC and SBC deliver
   their result one step late, which takes the decimal digit sums out of
   the deepest step path (`bd8f86d3`); and a check on the synthesized
   netlist and the constraints file (`tools/gs_accel_netlist_check.py`);
2. **120 MHz is a screened build**, `tools/build120.sh` (`3b709806`,
   `977ee54a`): it makes the project's 120 MHz variant
   (`A2MEGA_GS_ACCEL_120`, the period, and 1.05 ns of setup margin asked
   of `clk_gs`), places it in batches of three, and keeps a placement
   only if it has no hold violation, 0.5 ns of setup margin on every
   clock and a passing netlist check. That is a re-roll, allowed here by
   the owner's decision of 2027-01-01 for this one build and recorded in
   the artifact: every placement tried is listed with its margins.

The delay data, and what they assume of the card, are section 3s's and
unchanged: commercial grade, a junction of 0 to 85 C, a core of 0.873
to 0.927 V.

**Where section 3s left 120 MHz.** `3e42fe9d` at 120 MHz was 0 of 3
(-0.045, -0.229, -2.184 ns), before that section's own change took the
ROM copy's group off the one-clk front. Main after it (`223407ee`), with
nothing but the ratio and the period changed, placed six times with no
violation at the 0.5 ns ask, all six within 0.1 ns of the line. Those
six sign nothing off, for the reason in the next paragraph.

**A load the constraints did not describe** (`6fc81b4a`). The
constraints give a path between two registers of the core two clks.
That is true of a register that loads at a step's edge and at no other
time. One term in `F65C816.sv` had no enable: the XCE force (X and Y
high bytes to 0, SP's high byte, `oldXF`), as the stock core has it. It
loaded in the clk after the edge of the step that made its condition
true, from inputs the constraints had given two clks. That is 25
registers, in every build of this core so far, the 115 MHz image on
board #2 included; a netlist of that build shows exactly those 25 as
the core registers that can load with the step enable off. Nothing seen
on a card is attributed to it.

The term is now under the step enable, written alone and outermost
around both branches of the block. Written as one more term of the
first branch's condition (the first form tried), synthesis took it as
the clock enable of `SP[15:8]` and `oldXF` only; `X[15:8]` and
`Y[15:8]` held through their D inputs, and in one synthesis run of a
larger tree two of them held through logic that reconverged on a net
given two clks. Written outermost, the enable is the clock enable of
every one of the core's registers, and the netlist check below fails a
build in which it is not.

**The deferred decimal** (`bd8f86d3`; `fast/README.md`). With the clock
alone at 120 MHz the worst accelerator path in most placements was near
memory, through the ALU, to the zero flag, and almost all of it through
the decimal digit sums: 15 LUT levels and no long wire. The step now
always adds in binary. A decimal ADC or SBC keeps its operands (41
flops), and a second adder, outside the step's paths, delivers the
decimal A and N, V, Z, C at the next step's edge. That step is always
the opcode fetch of the next instruction, which reads neither. The flag
path is 11 levels in the netlists read.

Inside the core, then, A and four flags hold the binary result for one
step. No pin shows it. What could see it is anything that takes A or P
in that one step: an interrupt, a reset or ABORT entered there, a
refused step enable, a block move fetched there. `sim/dd` puts the core
against the stock core on the same pins, and both against a model of
decimal arithmetic written in the bench, with each of those in the step
after a decimal instruction, and fails a run that did not exercise one
of them. A ninth copy of the step enable feeds the new registers.

**Asked for 0.5 or 0.65 ns: about nine in ten.** Real margin below is
reported slack plus the ask; the line is +0.5 ns on every clock.

| design, ask on `clk_gs` | distinct placements | at or above the line | lowest `clk_gs` |
|---|---|---|---|
| clock alone, 0.65 | 21 | 14 | |
| with the deferred decimal, 0.65 (three trees) | 43 | 39 | +0.21 |

The four that miss are 0.07 to 0.3 ns under the line and none is
negative. Read cell by cell against good placements of the same trees
(134 placements), they have nothing measurable in common: not the
floorplan, the wire total, the congestion report, or where the 24
microcode ROM blocks land. Their short endpoints carry about 0.7 ns more
routing than the same endpoints in a good placement, in several path
groups at once (near memory 29 % of the short endpoints, the broker's
first-clk decision 19 %, the step-enable copies into the core 16 %, the
tag compare 11 %, the microcode ROM 4 %). Making any one group
comfortable, with nothing else moved, would lift at most 3 of 23 poor
placements.

**What the placer does with the ask.** The same 17 netlists (the
deferred decimal with the DisplayPort changes below; a netlist does not
depend on the constraints), placed three times:

| asked of `clk_gs` | at or above the line on every clock | lowest `clk_gs` | median | place-and-route CPU, median |
|---|---|---|---|---|
| 0.65 | 15 of 17 | +0.21 | +0.71 | 344 s |
| 0.85 | 16 of 17 | +0.43 | +0.86 | 366 s |
| 1.05 | 17 of 17 | +0.56 | +0.95 | 543 s |

At 1.05 no report has a hold violation, and the lowest margin of any
other clock is +0.60. What it costs:

- **The tool's verdict no longer reads as pass or fail.** 10 of those 18
  runs ended "with violations" against the 1.05 (up to 44 endpoints) and
  pass the line. A `clk_gs` slack of -0.55 ns or better is a pass; the
  SDC says so where the figure is set. Read it with arithmetic, not from
  the exit code.
- **Run time**, as the table has it; the longest run went from 12 to 19
  minutes.
- **It can move a netlist down.** Once the placer cannot meet the ask,
  one netlist fell from +0.81 to +0.62 and another, at the 0.85 step,
  from +0.73 to +0.52. Both pass.
- **It is most of the headroom.** Eight of the 17 reach the full 1.05.
  There is little left to ask for.

The 17 are the same netlists each time, and out of sample it did not
hold. On 18 build stamps not used before, 17 pass and one is a poor
placement outright (`clk_gs` at -0.04 ns of real margin, 118 endpoints
short of the ask). Three placements of the committed 120 MHz source
(`4f8c32f3`) gave one pass: one left `clk_gs` at +0.44 ns and one left
the DisplayPort symbol clock at +0.43. Of 41 placements asked for 1.05
ns, 2 leave `clk_gs` under the line, and 1 of the 6 without the
DisplayPort changes below leaves the symbol clock under it. The ask
raises the typical margin and not the worst case; 120 MHz is about nine
in ten at every ask tried.

**Built, measured and left out.** Each of these is proven equal to what
it replaces and is not in the tree, because its placements were no
better:

| change | what it did | placements at the line, ask 0.65 |
|---|---|---|
| one LUT in place of two after the microcode ROM | the ROM path off the front; 27 % more LUTs in the core, opcode nets of about 785 loads | 15 of 18 (asks 0.5 to 0.75) |
| the microcode ROM in 12 dual-port blocks in place of 24 | frees 12 block RAMs | 16 of 17 (24 blocks: 15 of 17) |
| the next address selected flat | near memory to the address pins 8 levels in place of 12 | 15 of 18 |
| five more two-clk statements that are true of the design | cover little of what is short | not placed |

Five timing changes to the DisplayPort transmit path were also built.
They lift the symbol clock's worst margin over 17 placements from +0.20
to +0.54 ns and the pixel clock's from -0.09 to +1.43, and add one
symbol clock of latency on every lane. They are not in this change: they want a link check on a card of
their own. Without them a 120 MHz placement misses on the symbol clock
now and then, which the screen catches.

**The netlist check.** `tools/gs_accel_netlist_check.py` reads the
synthesized netlist and the constraints file of a build (the command is
in `fast/README.md`) and fails unless every register that a two-clk path
of the core ends on is held when the step enable is off, by its clock
enable; the core has exactly 447 registers and nine step-enable copies;
the microcode ROM's blocks are read in every clk; the timing exceptions
are the 98 that were read (`--exceptions`); and the constraints file's
text, apart from the numbers of the `clk_gs` period and uncertainty
lines, is the text that was read (`--sdc-text`). The last is there
because the check's reader of the constraints and the tool's are not the
same reader: three rounds of trying to slip a statement past the check
found ways each time (a statement after a report command on one line, a
`/*` at the head of a pattern, a continued line). With the text pinned,
nothing enters the file without failing the check until a person has
read the file again. The `clk_gs` period and uncertainty are printed and
not judged.

**What follows the clock.** Everything in the socket PHY is a count of
clks, so each time is 4.2 % shorter than at 115 MHz:

| | clks | at 115 MHz | at 120 MHz | against |
|---|---|---|---|---|
| PH2's fall at the pin to the clk edge that registers the next address, fast mode (issue point 0) | 4 to 5 | 34.8 to 43.5 ns | 33.3 to 41.7 ns | earlier is the direction that cured the dashes; 1.4 to 1.8 ns earlier than the card has run |
| high samples in a row before a low one is a fall (`FALL_HIGH`) | 8 | 60.9 to 69.6 ns of high | 58.3 to 66.7 ns | PHI2 is high for 200 ns and more |
| BE low before the card lets go (`BE_MIN_CLKS`) | 12 | 104.3 ns | 100.0 ns | the FPI's pulse, about 66 ns as measured |
| PHI2 taken as stopped after (`ALIVE_BITS`) | 131,072 | 1.14 ms | 1.09 ms | a PHI2 period of about 1 us |
| a stray high pulse on PH2 that is certain to be ignored | less than 1 | 8.70 ns | 8.33 ns | the pulse of 2026-11-24 was never measured |

The keyboard-micro window (section 3o, 19.5 us) is `ADB_CLKS` 2340.
Telemetry word 12 reads `2EE0057E` on a good start. The speed rules pace
on the machine's PHI2 and do not move. Firmware needs no change: it
divides by the rate the gateware reports (section 3s) and accepts 90 to
130 MHz; the firmware on board #2 predates that and will print PHI2
figures 9.1 % long.

**The rates in the source.** `top.sv`'s `GS_CLK_MDIV` is 23 by default
and 24 with `A2MEGA_GS_ACCEL_120` (22, 21, 20 with `_110`, `_105`,
`_100`); `a2mega_138b.sdc` has `clk_gs` at 8.696 ns and asked for 0.5 ns,
as in section 3s, and one more report line (the design's 200 least hold
slacks). `build120.sh` writes the 120 MHz twin of the project, the
defines file and the constraints beside them while it runs (period
8.333, the same figure in the first-clk copies' limit, the 1.05 ns) and
removes them; the names are in `.gitignore`. The benches default to 115
MHz and take `BCLK=120`.

**Placed, 115 MHz default** (`977ee54a`, GowinIDE V1.9.12.04-1,
`tools/roll_farm.sh`, three placements): no setup and no hold violation
on any clock in any of them; the netlist check passes on each.

| run | `clk_gs` slack | `clk_sym` | `clk_pix` |
|---|---|---|---|
| 1 | +0.080 | +0.708 | +1.138 |
| 2 | +0.013 | +0.495 | +1.116 |
| 3 | +0.152 | +0.012 | +0.005 |

(slack after each clock's 0.5 ns). No build of record is committed from
them: `impl/pnr/a2mega_138B.fs` is still section 3s's, which has neither
the XCE change nor the deferred decimal.

**Placed, 120 MHz by `tools/build120.sh`** (`977ee54a`, its first run):
one batch; two placements pass (least margin +0.726 and +1.017 ns, both
on the symbol clock) and one fails (symbol clock +0.361). The artifact
is the third, `a2mega_138B_120.fs`, sha256 `21db8901...15d5fec`, stamp
20270101085300. Not flashed.

**Simulated.** On the accelerator source of `bd8f86d3`, unchanged since:
the board-configuration suite with both ROM boots at 120 MHz and issue
point 0 (364 runs), the board configurations at 120 with issue point 1,
at 115 with both issue points, and at 110, 105 and 100 (213 runs each):
1,642 runs, none failing, ROM boot step hashes unchanged. The
deferred-decimal bench on the committed tree: six runs, 0 errors, every
required case exercised. The keyboard and trace benches were run at 120
MHz on that source and not again at their restored 115 MHz clocks.

**Not done.**

- No card has run this. Owed on one: build stamp and word 12, the BE
  filter and hold-mismatch counters, dashes (the issue point is 1.4 to
  1.8 ns earlier again), a paced verify and 20 recopies, 20 or more warm
  resets, BenchmarkV2, a cold start with USB in, a soak. Section 3s's
  own list (warm resets, USB-in cold start, soak) was still open at 115
  MHz when this was built.
- Decimal arithmetic on a card: the bench compares against the stock
  core and a model; no program that uses decimal mode has been run on
  this core on hardware.
- The `_110`, `_105` and `_100` defines have not been synthesized.
- The card's power-up issue point 1 is simulated at 120 and 115 MHz
  only.
- The 115 MHz default with the XCE change and the deferred decimal has
  not run on a card either; board #2 runs section 3s's source.

## 4. What is verified, and what is not

Verified in simulation (the broker suite, `hdl/twgs/sim/broker`):

- `gs_accel` runs beside the bench's hand-wired design on the same socket
  inputs, and **every output pin is compared in every clk** (`ACCEL_SHADOW`),
  in native, paced, fast and toggling modes, with interrupts, RDY stalls, a
  BE pause, warm resets, at 100, 105, 108 and 110 MHz. ROM 01 boot at 110 MHz:
  50,850,536 clks, no difference; over the suite's 79 runs with the module
  beside the design (2026-11-13), 814,174,211 clks.
- The ROM copy (`+mode=copy`): the image starts empty, the design runs
  native from the socket, copies 131,072 bytes through the socket, empties
  the near memory and goes on in fast mode. The image is compared with the
  machine's ROM byte for byte; the test program gives its results; the ROM
  01 boot reaches the same step hash (`6012b76169ecc820`) and the identical
  128,393-write stream as every other mode.
- Fault injection on the new logic (the hold, the copy, the flush, the
  module's memories and grants): 12 of 16 detected. The four that are not:
  the write enable's timing and which copy of the address a near-memory
  block reads (nothing a zero-delay simulation can see), the bank test on
  RAM writes (no expansion memory here), and the tag the flush writes when
  the held step's address is in ROM (it is then the same tag; the bench
  checks it directly when it is not). Four of the twelve needed two things
  the bench gained for them: a second copy made from fast mode, mid-cycle,
  and checks that a copy ends with the near memory empty and the held step
  not trusting its byte. That run also showed the flush is needed: 207
  entries read from the empty image were in the near memory at the first
  copy.
- The suite is 88 runs, all passing; the CPU lockstep bench is unchanged by
  this build.
- The empty near-memory entry (section 3c, found on hardware): all 126
  banks in two builds at 105 MHz, a byte at the top of bank 7F read before
  anything wrote it and again after a ROM copy; the suite is 152 runs.
- The early socket request (scoping doc §10.5): a test of code and 16-bit
  data in a Mega II bank, also called from the interrupt-enabled loop; a
  bench property that no idle cycle is issued in front of a socket-only
  step; two runs with a RDY stall every second and every fifth PHI2 cycle.

Timing (138B, 0.5 ns setup uncertainty; constraints generated by
`hdl/accel_probe_138b/gen_sdc.py`, floorplan and pins by `gen_floorplan.py
accel`):

| build | failing | worst slack | `clk_gs` (110 MHz) reaches | `clk_logic` (56.25 MHz) reaches |
|---|---|---|---|---|
| ao3 | 0 | +0.012 | 110.07 MHz | 71.8 MHz |
| aop1 (a telemetry constant changed) | 0 | +0.016 | 110.19 MHz | 73.9 MHz |
| aop2 (changed again) | 0 | +0.030 | 110.18 MHz | 79.1 MHz |
| **aoz, the source of 857d136c (on the card)** | **0** | **+0.002** | **110.02 MHz** | 72.8 MHz |

With the early socket request (§10.5 of the scoping doc); fx2 is on the card:

| build | failing | worst slack |
|---|---|---|
| fx1 (the request with two RDY terms it did not need) | 6 | −0.062 |
| **fx2, the committed source** | **0** | **+0.008** |
| fxp1 (a telemetry constant changed) | 0 | +0.047 |
| fxp2 (changed again) | 0 | +0.006 |

fx1's six failures were spread over paths that were already at the edge
(none in the new logic); taking the two terms out, which simulation showed
change nothing, took their load off the sequencer's registers.

No setup or hold violation in any of the four, and they are four
placements: every build of this project carries its own build stamp, so
no two netlists are the same. Step paths of aoz: core → core +0.22, core →
near address +0.04, near memory → core +0.07, clock enable into the core
+0.39. As in the probe, the slacks are small because the tool stops when
the constraint is met; the probe's 116 MHz build (114.3 MHz reached) is the
measure of margin, and it has not been repeated on this build. A first
build without the near memory's floorplan failed by 0.8 ns: the floorplan
is part of the design.

Size: 6,591 logic cells (5,737 LUT, 854 ALU), 3,177 FF, 179 of 340 block
RAMs (fx2: 6,571 logic cells, 3,178 FF, 179 block RAMs). At synthesis the accelerator is about 4,100 of the LUTs and the
connector about 1,500.

Not verified, not done:

- **The top level is not simulated.** `accel_only_top.sv` is wiring: PLLs,
  the connector with its tie-offs, two-flop crossings, the key compare,
  the slot pins. The slot side's passivity is by inspection of that file.
- The firmware (Sep 13 2026) arms and controls it, alone and beside an
  a2p25 (section 3); nothing else of the firmware has been looked at
  against this build (its DDR3-ready input is tied high; volumes, video, USB and DP
  status read as nothing).
- The build with the early socket request has run on hardware for one
  boot and one benchmark (section 3); nothing longer.
- No speed control or Zip / TransWarp registers (S7e), no ROM 3.
- The reset rule's gateware sequencer (`gs_socket_arm_seq`) is not in this
  build; arming is timed by the firmware, as in S6.
- The timing probes were not rebuilt after the broker gained the hold
  (they tie it off); their recorded results are those of commit `caa48d98`.
- Open from before: the write of a step completing in the clk /RES is
  seen is not exercised by the bench.

## 5. Building

Since 2026-12-06 the accelerator is built in the full core, and the two
accelerator-only projects below are no longer in the tree:

    GPRJ=a2mega_138B.gprj tools/build.sh a2mega all
    tools/roll_farm.sh a2mega -g a2mega_138B.gprj -n 3 -j 3 -c 3000 -o <a directory to keep>

with GowinIDE V1.9.12.02 or later (section 3s: the 115 MHz clock closes
with that generation's delay data and not with the older tools'). A lower
clock is one define in `hdl/a2mega_138b_defines.v` (`A2MEGA_GS_ACCEL_110`,
`_105` or `_100`); the SDC keeps the 115 MHz period for all of them. 120 MHz is
`tools/build120.sh -o <a directory to keep>` and nothing else (section 3t).

As it was, for the accelerator-only card:

    GPRJ=a2mega_accel_138B.gprj RESOURCE_BASELINE=none tools/build.sh a2mega all
    GPRJ=a2mega_accel_138B_trace.gprj RESOURCE_BASELINE=none tools/build.sh a2mega all   (section 3n)

The a2mega directory holds many projects: always name the project, and
check the build stamp (`CORE:` line) before trusting a hardware test.
Regenerate the constraints with `python3 hdl/accel_probe_138b/gen_sdc.py`
and `python3 hdl/accel_probe_138b/gen_floorplan.py accel`.

Provenance of ub0, ub1 and ub2 (**the project without the trace**,
`a2mega_accel_138B.gprj`, from the same source as ua: the map change
of section 3n, the bring-up stopped by the ROM image alone, the speed
rules' fix and the two-clk constraint of 2026-11-21; no ring, no
mismatch log, no sweep; **three placements of three with no
violation**; none flashed, none run on hardware - what has run is tz1,
the trace project's): sources = commit `f790f4d9`; the same tool and
device. ub0 (worst +0.014): build stamp `20261124002541`, bitstream
sha256 `9d03c2e12591392d...421029bed0dd272`, of the lines that are not
header `326e18ec8db868a6...73734b742040b5a9`. ub1 (+0.056):
`20261124004336`, `84de29033f8d1e52...5963077c8cb6826`,
`d98122a88f29baef...37507d5cff6a3735`. ub2 (+0.011): `20261124005439`,
`5c3f96f04b4bfa17...4226a1467ac5a1bc`, `deebc55a8ddf4f94...1b8b937c6103f15`.
Built in 11 to 18 minutes each. Kept in `impl/pnr` by name
(`a2mega_accel_138B.fs` itself is ub2 now; se2 is kept as
`a2mega_accel_138B_se2.fs`). So the change closes where it would ship,
and the trace project - the same source with the ring, the log and the
sweep beside the core - is what does not (ua: one of three).

Provenance of ua0, ua1 and ua2 (the trace project of tz with the
diagnostics' counters on registers of their own - the sweep's, the
count of falls nobody waited for, the broker's count of card-RAM
mismatches; **one placement of three with no violation: not a closed
build**; none flashed): sources = commit `f790f4d9`; the same tool and
device. Bench 231 runs of 231; the simulated sweep the same, number
for number, as before the change in fifteen runs (native, fast and
paced at taps -12, -3, 0, 2, 5). ua0 (no violation, worst +0.019,
built in 11 minutes where tz's took 20 to 60): build stamp
`20261123231937`, bitstream sha256
`70c5ddf3a79a54e2...ea374c028b8a783`, of the lines that are not header
`93c6c13c7a7e705c...721ba09cfbc78a83`. ua1 (77 setup violations, worst
-0.472): `20261123233100`, `3e2ec7262cd8babc...aef1ea4c2bcec1c`,
`baf7c73db051954f...f433b9358b6dfd05`. ua2 (9, worst -0.036):
`20261123235342`, `4ff49dbc55105cd8...2d99510003dd173`,
`763560829e1dd97c...2038702427e20b9c`. Kept in `impl/pnr` by name.
   What fails now is no longer the sweep's enable (ty0 -1.277, tz2
-0.823). It is the core's own loop - the near memory to itself, the
launch's index to `nh_dq` and `fh_c`, the PHY's `enabled` into the
broker's step - with, behind it, what else was added since tv, the
last round that closed: the sweep's class into its counts (-0.189),
the verify compare into the E0/E1 count and address (-0.337), the
mismatch log, the trace's count. Every failed placement since tv has
the core's loop in it (tx2 had nothing else): the loop closes at
+0.01 to +0.04 when it closes, and each addition beside it costs
rolls. The round's script is `captures/build_ua/build_round.sh`: it
removes the project's outputs before each build, so no stale file can
take a round's name.

Provenance of tz1 and tz2 (the trace project of ty with one change:
page `$C0` of an expansion bank is I/O under the all-banks bit only
while the shadow register allows I/O in banks 00/01, section 3n; **one
placement of three with no violation: not a closed build**; none
flashed): sources = commit `1af9e29f`; the same tool and device. tz0:
no bitstream - the placement did not end in the 3,600 s the build
script allows and was stopped. (The round's script then copied the
project's previous output under tz0's name: those three files are
ty2's, byte for byte, and are renamed `..._tz0_NOT_A_BUILD_copy_of_ty2`;
the script wants a delete of the project's output before each build.)
tz1 (no violation, worst +0.010): build stamp `20261122225221`,
bitstream sha256 `211cdfd941080d65...f22f25f312fdbf0`, of the lines
that are not header `625195cced23b510...c623e2c8a2643d559a`. tz2 (219
setup violations, worst -0.823, the sweep's own enable again -
`u_phy/enabled` to `g_diag.sw_mis`/`sw_n` - as in ty0; none in the
map): `20261122233709`, `6716962633f665a6...f000f0a46d0bf709`,
`f6eff98b031f08cd...e50eee5a50f7b479c3`. Kept in `impl/pnr` by name.
**tz1 flashed 2026-11-23 20:24** as a diagnostic (Ed: "Flash tz1"), over
USB with the machine off (the card said so: no clock, reset held), first
attempt, read-back verified, the card checked by its serial number and
the file by its sha256.
   **tz1 running, the cable out (2026-11-23, 21:18 on): Arkanoid in
fast mode for twelve minutes and more with no break, left in its
attract mode** (Ed: last night's break was in attract mode too). The
stamp read from the card is tz1's; the ladder went to fast by itself
(sum 7EE8, the ROM image's count 0, mode `9A`). Logged by status reads
only (`captures/arkanoid_1123/tz1_watch.log`, 12,893 polls in 720 s):
mode `9A` at every one; the speed register `82`, and `92` in five of
them (21:23:15, 21:25:14, 21:26:34, 21:26:58, 21:29:08), each gone by
the next poll 50 ms later; one read of the replica between: shadow
`1E`, state `0C`. So the state the map change is about - bit 4 of the
speed register set - is not the game's steady state, as section 3n
took it to be from readings made in the mouse lock: it comes in short
bursts, minutes apart at the polling's resolution. Whether the shadow
register's bit 6 is set in those bursts has not been read. One run
with no break against one run with a break at about three minutes
(ty1) is not a proof of the change. A longer watch is running, with
the socket's last address every 5 s so that a stop in the Monitor
would show (`tz1_watch2.log`).
   **That watch, an hour (21:32 to 22:32): no break.** 64,048 polls,
mode `9A` at every one; the speed register at `92` in 27 of them, each
a single poll; the ROM image's count 0 at the end; no reset. The
socket's last address, 719 samples: the vertical blank's register
(`$C019`) in 554, the keyboard's in most of the rest, and never more
than 8 samples in a row (40 s) without the first - the game's loop,
to the last sample. With the twelve minutes before it: 75 minutes of
attract mode in fast mode on tz1, against a break at about three
minutes on ty1, one run each. That is strong enough to keep the
change and not enough to call the break's cause shown: ty1 was run
once.
   **The sweep with every cycle on the socket: the card paced, the
cable out (tz1, 2026-11-24 17:05; `captures/usbin_1124/
sweep_usb_out_paced.txt`; Arkanoid's attract mode, mode `8A` by the
firmware's `gs accel slow`, back to fast after).** Share of read cycles
whose pad sample at the tap differs from the byte taken at the fall:

    tap         ROM       fast RAM    Mega II side
    -12        84.2 %     49.9 %       0.16 %
    -11         5.5 %     79.3 %       0
    -10         0          0.07 %      0
    -9 .. +5    0          0           0
    +6         15.3 %     39.1 %       1.3 %
    +7         97.9 %     91.0 %      99.1 %

Up to 65,535 cycles a tap in each class, never fewer than 14,000; no
fall the PHY did not wait for. So with the card on the slot's supply
the ROM's code fetches and the RAM's reads hold their byte over the
same window - from nine or ten clks before the fall to five after -
and the sample at the fall sits well inside it for both: here the two
do not differ in any way that could cost a byte. The other half is
the same sweep with the card's USB fed.
   (A slip of mine in this: the pacing command had been sent at 08:14,
in a call Ed stopped by accident and that I then reported as not run.
Its first step had run: the card was at the machine's pace from 08:14
to 17:05, the game slow all day, the ROM image's count still 0.)
   **The same sweep with a cable in the card's USB port, put in while
the machine ran (2026-11-24, 18:15; tz1, Arkanoid's attract mode, the
card paced from 18:15:01 to 18:15:33 and read back at 9A after;
`captures/usbin_1124/sweep_usb_hotplug_paced.txt`): the same window.**

    tap         ROM       fast RAM    Mega II side
    -12        89.5 %     49.3 %       0.16 %
    -11         2.7 %     47.6 %       0
    -10         0          0.16 %      0
    -9 .. +5    0          0           0
    +6         15.8 %     64.8 %       4.6 %
    +7         96.9 %     99.0 %      99.7 %

No fall the PHY did not wait for. The shares at the two edges move
with which bytes the game reads next to one another; the clean span is
the one of the table above.
   What this run is not: the failing boots' condition. In those the
Mac had enumerated the ESP32's USB serial and the port's code had
talked to it (`USBC: DR_SWAP REJECTED`). Here the Mac lists no device
of the card's (no `usbmodem`, nothing of Espressif's in `ioreg`), and
the card's console repeats `USBC: STALE-SESSION GUARD: NO RP ON EITHER
CC`: the port's own reading is that no source is on the cable (the
line the firmware gives an empty port whose VBUS pin reads as present
from the card's own 5 V). The same after Ed had taken the cable out
and put it back at both ends (18:19).
   Why (Ed's point, and the firmware's rule agrees): the port's role
is settled at the ESP32's start - a device for the first seconds, a
host from then on unless a computer enumerated it. This card started
with the machine and no cable, so it is a host, and a cable put in
later gives the Mac nothing to enumerate. The Mac's side says as much:
its USB-C port 6 has a connection on CC and no USB transport on it
(`ioreg`: `ConnectionActive = Yes`, `TransportsActive = ("CC")`). So a
cable put in while the machine runs cannot make the failing boots'
condition, and I should not have proposed it as the short way; which
way the 5 V goes on that cable in this state, not read. The sweep that
is owed needs a start with the cable in, the Mac enumerating the card.
   **The machine off with the cable in, then on: it never leaves
reset, and the event log has the line pulled down 9.950 ms after it
rose (2026-11-24, 18:25 to 18:28; tz1;
`captures/usbin_1124/boot_usb_in_1830_state.txt`).** When the machine
went off the card started afresh: at 18:25:36 the console is a boot's
(`USBC: PD STACK UP`, the firmware's banner, `DR_SWAP REJECTED`), the
event log begins at zero, the Mac has `usbmodem4101`. So until then
the Mac had not been feeding the card, and from then it does. The
machine came on 49.6 s after the gateware's start. The log: clock
alive at 49568.5 ms, our hold off 411.9 ms on, the 51 us blip of
/RESET 68.7 ms after that (a good start has it too, 2026-11-22
10:34), /RESET up 10.2275 s later (the a2p25's release), **and down
again 9.950 ms after that rise, for good**. The card takes the socket
when the line has read high for its wait (11.8 ms after the rise in
the good start of 2026-11-22); the line did not last that long, so it
waits still, socket off, not holding the line (2E 01, hold 0), no
cycle counted. No CPU ran: the screen is memory nobody wrote, no beep
(Ed's photo).
   This is the power-up of 2026-11-22 10:30 again ("low again within
30 ms... who pulled the line down is not known") and likely the two
on the power bank that never left reset; now with the time to 10 us.
That time is the one measured in September for the IIgs's keyboard
micro pulling /RESET after a release (9.952 to 9.990 ms after the
edge, for good; test log G71 to G74) - then seen only for a release
within some 20 ms of the machine's own at 283 ms, never later. Here
the release is 10.7 s after the clock. So: the same delay to the
figure, which points at the same puller; not shown to be it; and the
September rule for when it happens does not cover this one. It is a
second way a start with the cable in fails, apart from the ROM read
wrong: nothing was read here at all, so there was nothing to sweep.
   **A second start, the card kept up by the cable across the
machine's 5 s off: the same (18:30; `boot_usb_in_2_state.txt`).** Our
hold on 3 ms after the clock was lost, the clock alive 5.5 s later,
hold off 408.2 ms on, the 48 us blip 72.2 ms after, /RESET up
10.2314 s later and **down 9.977 ms after the rise, for good**; socket
off, no cycle. Two of two today, 9.950 and 9.977 ms: inside the span
of September's thirteen (9.95 to 9.98). What `adb_micro_rom01_notes.md`
and the scoping page (section 8b) have on it: the puller is the ROM 01
machine's keyboard micro by its Control-Reset path, with the IIe
keyboard on J13, the card in and no CPU executing at the mark; about
half the time with the card powered first and the socket empty (12 of
22), never seen on a card started by its slot with the 20 ms arm. What
they do not have: the pull after an edge this late - it was 0 of 27
for a release 306 ms or more after the clock. The edge here is not
ours: the a2p25 holds the line some 10 s and its release is the last
rise. The start of 2026-11-22 10:34, with the cable, took the socket
11.8 ms after that rise and ran: the same start, the pull not made.
So this failure is the September one met again through another card's
late release, on a card that was up first; why the mark is live at
10.7 s when it was dead at 0.3 to 1.6 s, not known.
   **A third start leaves reset and fails the other way; the sweep on
it has the same window, and 472 falls of PH2 the PHY was not waiting
for (18:35 to 18:39; `boot_usb_in_3_state.txt`,
`boot_usb_in_3_trace_words.txt`, `sweep_usb_in_mode80.txt`).** /RESET
up 10.17 s after our hold, no pull, the socket taken 23.8 ms on. The
bring-up by itself: ROM copied (7EE8), card memory at the machine's
pace, `VERIFY MISMATCH AT FF:ABFB (1) - ON SOCKET BYTES`, mode 80; the
Welcome screen and beeps (Ed). FF:ABFB is the address of 2026-11-22's
two failures. The log's first entry: the card's byte 84, the socket's
byte FF, shadow 1E, state 09, speed 82.
   The sweep, the Mac enumerating the card, mode 80 (every cycle the
socket's):

    tap         ROM       fast RAM    Mega II side
    -12        94.5 %     75.6 %       0.35 %
    -11         5.0 %     74.6 %       0
    -10         0          1.2 %       0
    -9 .. +5    0          0           0
    +6         25.9 %     43.7 %      36.3 %
    +7         95.7 %     76.8 %      87.4 %

65,535 cycles a tap for ROM and RAM, 45,000 for the Mega II side. The
clean span is the span with the cable out: **the data pads are not
sampled any nearer their edge with the USB fed. That reading of the
fault is refuted.**
   The other instrument is not at zero: **472 fall events with the
pins ours and the sequencer not in its wait for a fall**, where both
sweeps on the slot's supply had 0 (the count is cleared when the
socket is taken, so those zeros held the whole start, the bring-up and
nine hours after). The first: sequencer state 4 (`S_LOW`: the cycle
issued, waiting for the rise), address FF:BFFA, and the pin's samples
around it `11111111111111111000000000000001` - high, the fall, then
low for fourteen clks through the event and after it. So the pin was
never sampled high between the cycle's fall and this event, and yet
the flop that PH2's falling edge clocks toggled a second time, about
six clks (57 ns) after the first: **a pulse on the FPGA's PH2 input
narrower than a clk, in the low phase, a clk or so after the card puts
the next address and the bank byte on the bus** (the issue is three
clks after the fall event; two more for the toggle to cross). What
makes the pulse is not measured - the card's own outputs switching is
the reading the time suggests, no more.
   What it does, from the source: the broker ends the cycle in flight
at any fall event (`cyc_done = phy_fall_evt_i & cd_arm`, armed from
the issue), and its read byte is the pad's at PH2's falling edge - at
this edge the bank byte the card is driving. Both verify failures
named here are fetches in bank FF with the socket's byte FF
(FF:ABFB today and on 2026-11-22; FF:BFFA on the power bank, the
address of today's first event). That is the cycle "ended" by the
pulse, the bank byte taken for the opcode. It is also tv1's doubled
fetch with FF on the pads "at a fall that was not the cycle's end".
   The count did not move after: 472 at 18:36, 18:38:51 and 18:39:13,
over 540 million cycles of the halted machine in mode 80. So the
events fell between the take of the socket and the first reading,
through the ROM's start and the bring-up, and not in the idle loop
after. Not separated: whether that is what was on the bus then, the
card's memory being in the cycle, or the first minute itself.
   Where this leaves it. Measured: the data window is the same; the
PH2 input takes an edge that is not a cycle's, with the USB fed and
not without; the bytes of the failures are what such an edge gives.
Not measured: why the cable makes it. The gateware has the remedy
whichever it is - a fall event counts only when the sequencer waits
for one (and the PH2-clocked flops read only then), with hysteresis
on the pin - and the count is there to say if it holds.
   **The evening's starts on a power bank, each read from the card
(2026-11-24, 19:53 to 20:33; tz1; `captures/usbin_1124/boot_1953_*`,
`boot_bank_4_*`, `bank_in_5resets_*`, `bank_hold13s_*`,
`bank_quick_start1_*` to `3_*`).** Ed's test that began it: bank on a
dead machine's card, count to five, power on - good; machine off and on
with the bank left in - halt at Welcome. Then, each with its log:

    start                                        order by the log   result               falls not waited for
    19:53 bank out                               machine first      fast, 9A             0
    19:57 bank in, count to five                 card first         fast, 9A, halt       1, at FF:BF7B
    20:09 bank in, our hold 13 s (below)         card first         /RESET pulled low    socket not taken
    20:16 bank out till dark, in, on at once     machine first      fast, booting        0
    20:17 machine off 1.4 s, bank in throughout  card first         fast                 0
    20:32 bank out till dark, in, on at once     machine first      fast, 9A, halt       1, at FF:BF7B

("Machine first": the clock already running when the FPGA configured,
`clock alive` at 0.15 ms of the log. The two halts sit in a loop that
reads the keyboard; both passed the verify.) With the two starts on
the Mac's cable before them: **a fall that is no cycle's end on every
start that failed this way, with the card's USB fed and in either
order of power; none on any start or in any hour on the slot's supply.**
   What was tried and did not hold:
 - *State kept through the machine's power cycle* (Ed's reading of his
   test): a card fresh on the bank failed twice, and at 20:32 a card
   that configured after the machine's clock was up failed.
 - *The 48 us of /RESET high that every card-first start has* (our hold
   released 410 ms after the clock, the line high 62 to 83 ms on and
   low again 48 to 51 us later - the a2p25 taking its own hold, by the
   seven to ten seconds that follow): with `gs mode 2`, `gs hold 13000`
   the card held through the a2p25's hold and the machine saw one edge,
   our release at 13.1 s - and /RESET fell 9.990 ms after it for good.
   So the pull of the keyboard micro's delay needs no second edge; it
   has come only on card-first starts with the machine off 4.6 s or
   more (three of them), never on a machine-first one. Not explained.
 - *The order of power, for the falls*: 20:16 good, 20:32 not, both
   machine first on the bank.
 - *The supply alone*: six Control-Open Apple-Resets with the bank
   feeding the card (paced card memory, 8A; five of them 1.5 s apart,
   the last left to run) added no fall to the one of the start; nor did
   300 million cycles of the halted machine. Ed, the same with the bank
   put on after a start without it: the restart completes. (A bank put
   on a card that started without one may not feed it: the port is a
   host by then.)
   What is found: **where on the bus the fall comes.** ROM 01 at the
   three addresses the first event of a start has had:

    FF:BF74  LDA #$0000          FF:BFEF  LDA $E100FF
    FF:BF77  STA $E100FF         FF:BFF3  DEC A
    FF:BF7B  LDA #$00FF          FF:BFF6  STA $E100FF
                                 FF:BFFA  BEQ ...

The event is the cycle issued right after a sixteen-bit store of zero
to E1:00FF (the busy flag: set to zero, or counted down to it): the
data pads go from the write's 00 to the bank byte FF with no release
between, the address from 0100 to BF7B or BFFA - **some twenty of the
card's outputs rising in one clk, one falling** - and the flop on the
pin toggles within the clk after (the event is six clks after the
fall's own: three to the issue, one for the pads, two to cross). So
the pulse is tied to the card's own outputs moving, to a clk; whether
it is on the board or in the FPGA's input, and why the margin is gone
with the USB fed and only in a start from power-on - an arm of the
socket and the firmware's bring-up, which a reset of the machine is
not (Ed: a machine reset does not reset the card) - is not known. It
is not a flop gone metastable: such an event is one clk late, not a
second one five clks on, and not at one address of the ROM twice.
   Why one such fall halts a start that has passed the verify, on
card memory: every flop the pin clocked took its pad again at it -
RDY, /IRQ, /NMI, /ABORT with the bus in mid-change among them - and
the broker ended the cycle in flight. Which of these the two halts
were is not read.
   **The change (round uc, the trace project; round ud, the project
without it).** No flop of the accelerator is clocked by the PH2 pin
(`gs_socket_phy`, `PH2_SAMPLED = 1`; `gs_accel_broker`). The pin is
sampled in every clk: a fall is a low sample after eight and more high
ones in a row, a rise two high samples after a low one with the bank
byte held one clk less - the pins move in the clks they moved in, and
a pulse narrower than a clk is one sample at most and is neither. The
pads that were taken at the fall (D0-7, RDY, /IRQ, /NMI, /ABORT,
/RES) are sampled in every clk as well, and a cycle's end uses the
sample of the last clk edge at which the pin still read high: tap -1
of the sweep, 0 to 1 clk before the fall, in a window measured from
-9 to +5 on this machine for the ROM, fast RAM and the Mega II's side
alike. They are read in the clk of the fall event and the clk before
it, as the pin-clocked flops were (what ends a cycle is registered a
clk ahead, and the core's next state hangs off the lines and the
byte); the byte is registered at the event for what reads it later.
"The core runs" is a register made a clk ahead and another loaded at
the event, so the event's own gate is as deep as it was. The flop
that toggles at the pin's falls is kept for the count alone, which
now leaves out a toggle within a clk of a fall event (the two reach
the sequencer through different flops). The S6 design, whose core is
clocked by the pin, is as it was (`PH2_SAMPLED = 0`). An earlier form
of the change - the fall event passed on only while the sequencer
waits for one - failed the bench below: the pin-clocked flops had
still taken the pads at the pulse.
   Simulated: the bench has a pulse of 3 ns on the FPGA's PH2 input
alone (`+ph2pulse=<n>`: after every n-th issue of a cycle, a clk and
2 to 8 ns after its clk edge; `+ph2pulsefall=<ns>`: that long after a
fall instead), the S6 reference and the bench's own checks on the
socket's clock. The design as it was fails every such run (the bank
byte delivered for a read, "verify: card memory and socket disagree"
among the errors - the card's failure). With the change all twelve
pass with every check of the run standing, from 3,672 to 150,019
pulses each, and in the three on the trace build the count of falls
that are no fall is the bench's count of its pulses.
   The whole bench on the final source: **243 runs of 243 pass** (the
231 and the twelve with pulses, the ROM 01 suite among them: every
mode at the same point with the same write stream), and the socket's
pin timing is the old design's to the tenth of a nanosecond (105 MHz:
tADS 67.1, tBAS 68.1, tAH 57.6, tBH 48.1, tMDS 57.6, tDHW 57.6,
release 58.6 ns - the control run before and after). The S6 socket
bench, whose PHY is the pin-clocked one, passes as it did.
   **The arm and the bring-up again without a power cycle (21:11 to
21:13; `rearm_1_state.txt`, `rearm_log.txt`, `captures/rearm_loop.py`).**
`gs off; gs auto` has the firmware release the socket, hold the slot's
reset 127 ms, take the socket 36 ms after the rise and run the ladder
from the ROM copy on - what a start from power-on does and a machine
reset does not. Four of four reached fast mode with no fall counted.
**Not the test it is meant to be yet:** that session began machine
first without the bank's state known, and a bank put on after such a
start may not feed the card. Owed on a start where the bank is seen
to feed it.
   Timing. The fall event is the deepest thing the sequencer has and
was already among the tightest paths (tz1: +0.048 from the toggle's
synchroniser). The change's first form put it in front of what had
read a plain register - the byte "from the event on" as a select of
two, read by the verify's compare and the ROM copy's sum - and the
trace project's three placements had 182, 312 and 267 violations, the
worst -1.5 to -1.8 ns, from the PH2 samples to those (uc0 to uc2: of
that source, of no use). As it stands, what reads the pads in the
event's clk alone reads the sample's register itself, and the event
selects between two samples only where the clk before it must have
the same one (the core's other data source, the three interrupt lines
ahead of a native step, RDY ahead of a cycle's end). Bench as above,
again in full on this source: 243 of 243. **The project without the
trace: three placements of three with no violation (ud).** In it no
flop is on the PH2 pin at all - the tool's note that the pin's net is
routed as a clock is gone from its log.

Provenance of ud0, ud1 and ud2 (**the project without the trace**,
`a2mega_accel_138B.gprj`, with PH2 and the socket's pads sampled in
clk and no flop on the pin, this section; **three placements of three
with no violation**): sources =
the commit that adds this paragraph; tool V1.9.12.01, the same device.
ud0 (worst +0.088): build stamp `20261124215019`, bitstream sha256
`e8c1107a1f92cc43...27392338740aa0d7`, of the lines that are not header
`bd5e3fd4dec5c55e...ab42055f743a4595dd`. ud1 (+0.000):
`20261124220831`, `aa5481a796b6e21e...cfeef844d9a3c630`,
`23fdbd204e7c6007...2a9ea4708f0921dc`. ud2 (+0.032): `20261124223951`,
`f669715dc7936843...81a2db04a0cd2f42`, `61fc941099b3f1cb...09171f1e84992a15`.
Built in 18 to 31 minutes each. Kept in `impl/pnr` by name
(`a2mega_accel_138B.fs` itself is ud2 now). uc0 to uc2 there are the
trace project on the change's first form, each with violations: of no
use.
**ud0 flashed 2026-11-25 15:32** as the build on the card (Ed: "Flash
ud0"), after ue0's starts on the power bank (below), over USB with the
machine off (the card said so: clock stopped, reset held), first
attempt, read-back verified, the card checked by its serial number
and the file by its sha256. This build has no count of falls: what
it can show on a start with the cable in is the start, not the fall.
First start on it, 15:34, the bank in first (`usbin_1125/ud0_bank_start1_state.txt`):
build stamp read from the card `20261124215019`; the ROM image valid
(sum 7EE8), no mismatch, fast mode; /RESET up once, 7.28 s after our
hold, no pull after it; on the screen a normal start (Ed: "It's up,
normal").
   **Main merged in after that (2026-11-25).** Three of the files this
project is built from changed with it: `hdl/bus/apple_bus.sv` (the
GS detector's reset is the device's, not the system's),
`hdl/bus/gs_detector.sv`, and `esp32_ospi_connector.sv` (window
indices 46 to 55 for audio telemetry and the Mockingboard's level,
ports tied off in the accelerator-only top). Nothing under
`hdl/twgs` changed, so the benches stand as run. **ud0 to ud2 and ue0
to ue2 are builds of the source before the merge:** the three
placements owed are of the merged source, and until they are made the
count of three belongs to the commit before the merge. In the
firmware the accelerator's setting moved three bytes down the saved
block, behind main's three; a card that saved it at the old place
with the value "off" would read it as the Mockingboard's level.

Provenance of uf0, uf1 and uf2 (**the project without the trace, the
merged source**: `a2mega_accel_138B.gprj` at commit `368f10a7`, main
merged in; **three placements of three with no violation**; none
flashed, none run on hardware): the same tool and device. uf0 (worst
+0.026): build stamp `20261125162050`, bitstream sha256
`506eb08680a31263...c9cdc366bd9179f4`, of the lines that are not header
`982124d3bbe50bf3...9943d4382e3c5d68`. uf1 (+0.008): `20261125163111`,
`d0acc26887f04d1b...44522b6c4e68aa2e`, `468b92181466855a...30dfa664ddfce6eb`.
uf2 (+0.002): `20261125164335`, `7b2b990263b475fa...d26c91d6f76d00d5`,
`2d62b53baa942e4c...caaba380844471ab`. Built in 10 to 18 minutes each. Kept in
`impl/pnr` by name (`a2mega_accel_138B.fs` itself is uf2 now). The
card still has ud0, a build of the source before the merge.
   On "no flop on the PH2 pin": read in uf2's synthesized netlist,
the pin's net has one load, the D input of the first sample's flop,
and clocks nothing. The place-and-route report still lists the net
among its global clock signals, as it did for ud; the constraint
file declares a clock on the port, which is the likely reason and is
not shown.

Provenance of ue0, ue1 and ue2 (**the trace project**,
`a2mega_accel_138B_trace.gprj`, on the same source as ud - PH2 and the
socket's pads sampled in clk, this section; **two placements of three
with no violation: not a closed build**; none flashed, none run on
hardware): sources = the commit before the one that adds this
paragraph; the same tool and device. ue0 (no violation, worst
+0.054): build stamp `20261124230426`, bitstream sha256
`05c43de31b05b038...ff4e96224377536f`, of the lines that are not header
`aeed608ec890d7c1...1ed0ba8c90256c3b`. ue1 (28 setup violations, worst -0.174, ten of
them from the PH2 samples to the ROM copy's sum and its state, the
rest spread over the mismatch log, the ring's count and the broker):
`20261124235717`, `7a4d14c6a3473786...fb87a30f0043100d`,
`e22af14d6558d310...de6c9e6e8f11795e`. ue2 (no violation, worst +0.003):
`20261125004100`, `9bd5b0d66c61c7ce...baea87a2d54a07ad`,
`e1430aafc48d5371...cd03810252ecbe1e`. Built in 43 to 53 minutes each. Kept in
`impl/pnr` by name. This project closed one placement of three before
the change (tz) and two of three before that (ty). In it one flop is
still on the PH2 pin, the instrument's toggle that counts the pin's
falls: the count of falls that are no cycle's end is what a run of
this build on a start with the cable in would show - falls counted
and the machine running on is the change holding, no falls counted is
no test of it.
**ue0 flashed 2026-11-25 14:57** as a diagnostic (Ed: "Flash ue0"), over
USB with the machine off (the card said so: clock stopped, reset
held), first attempt, read-back verified, the card checked by its
serial number and the file by its sha256.
   **ue0 on the machine, 2026-11-25 15:05 to 15:12, the power bank
feeding the card** (seen: the card's lights stay on with the machine
off, and the firmware's count of ROM copies runs on through the power
cycle; build stamp read from the card `20261124230426`; captures
`usbin_1125/`). A start with the bank in first: fast mode, no fall
counted - no test. Five times the arm and the bring-up again from the
console: five of five in fast mode, no fall counted - no test. **Then
the machine off 4.7 s and on again: one fall that is no cycle's end
counted, its snapshot state 04 at `FF:BF7B` - the event and the
address of the two starts of the evening before that the old build
did not survive - and the machine runs on:** fast mode, the ROM image
valid, no mismatch, the cycle count advancing minutes later, and on
the screen a normal start (Ed: "Yes, normal"). One
start, not a count of them; that reset's 48 us blip was there too and
no pull followed it.
   **Five more such starts, 15:13 to 15:26 (Ed: "Done, all normal";
`usbin_1125/ue0_after_5cycles_*`).** The firmware's count of ROM
copies went 7 to 12 with no mismatch: five bring-ups, five in fast
mode. The count of falls is cleared at each arm and its snapshot is
not: the last start counted none, and the snapshot it left is not the
one before the five - state 04 at `FF:B7DF`, so at least one of the
first four had such a fall, and at a second place in the ROM: the
opcode fetch after `FF:B7DC STA $0119`, a 16-bit store with the data
bank E1 (the value stored not known). The counts of the first four
are not known, and the event log was full by then (128 entries; not
cleared before the five, it should have been), so those starts'
resets were not logged. **With the bank feeding the card: seven
starts from power-on on ue0, all seven normal, a fall that is no
cycle's end on at least two of them; on the build before, three
starts with such a fall and none survived.**

Provenance of ty0, ty1 and ty2 (the trace project with the bring-up
stopped by the ROM image alone, the read-data sweep and the count of
falls the PHY did not wait for, section 3n; **two placements of three
with no violation: not a closed build**; none flashed): sources = the
commit that adds this paragraph; the same tool and device. ty0 (267
setup violations): build stamp `20261122164147`, bitstream sha256
`5fe7891aacfd39c7...05ab1f57d66ca97c`, of the lines that are not header
`3e1a7ded6f617600...da1a61dff6188110`. ty1: `20261122170201`,
`df7b639e5aaf2dca...f4d85c4e30ab5563`, `eadf507a073e69e5...04cf8fea531cf27`.
ty2: `20261122172831`, `40a5687780d6aa39...2e0f34dabd8d8dd`,
`c8d6f596370b3f7e...969b24228f2620d`. Kept in `impl/pnr` by name.
**ty1 flashed 2026-11-22 20:55** as a diagnostic (Ed's decision), over
USB with the machine off, first attempt, read-back verified, the card
checked by its serial number and the file by its sha256.

Provenance of tx0, tx1 and tx2 (the trace project with the log of
verify mismatches, section 3n; **two placements of three with no
violation: not a closed build**; none flashed): sources = the commit
that adds this paragraph; the same tool and device. tx0: build stamp
`20261122122636`, bitstream sha256 `8ab342a00ab18363...0beaa732cb6a97d8`,
of the lines that are not header `203cb0d5f124f03e...2848a412111e12c3`.
**tx0 flashed 2026-11-22 15:49** as a diagnostic, over USB with the
machine off, first attempt, read-back verified.
tx1: `20261122124750`, `3415a2cf1f75ac14...6357fee867b8958a9f`,
`0c33da48ce822cf4...5f6922f922e3f9`. tx2 (34 setup violations):
`20261122125335`, `40b692c94bdeea40...43bdb53d6bd576e`,
`9d62561603c37bf8...89193adc67ec24f`. Kept in `impl/pnr` by name. (tw0
there is the first build of it, 561 violations, of no use.)

Provenance of tv0, tv1 and tv2 (the trace project, the speed rules'
shadow bit, and `nl_idx` to `nh_dq` at two clks, section 3n; three
placements with no violation; tv1 flashed 2026-11-22): sources = commit
`5673b885`; the same tool and device. tv0: build stamp
`20261121221658`, bitstream sha256 `dcd1f110c646a5e8…b4c08eac956491cf`,
of the lines that are not header `bf4e2dabc84117a6…7dbee9629a1b484e`.
tv1: `20261121223112`, `be14c761fcea03ea…299f4d2673093c43`,
`641ae8385debbcc5…aa617e69fa9c0d31`. tv2: `20261121224216`,
`207f7b2819018b9b…27796acfc4761788`, `3e9d60338b87c3e5…59fbe6745c839f39`.
Kept in `impl/pnr` by name. (tu0 to tu2 there are of the dropped change
of logic, each with violations: of no use.)
**tv1 flashed 2026-11-22 09:01** over USB with the machine off, first
attempt, read-back verified, the card checked by its serial number
before it. Loaded the same morning, the stamp read from the card.

Provenance of ts0, ts1 and ts2 (the trace project with the speed
rules' shadow bit, section 3n; **two placements of three with no
violation: not a closed build**; none flashed): sources = the commit
that adds this paragraph; the same tool and device. ts0: build stamp
`20261121202035`, bitstream sha256 `5cf9201ec3a7f875…ddd4678c7c4a483e`,
of the lines that are not header `fddd4459be7c4730…91e02e34a21612e8`.
ts1: `20261121202745`, `07641f1a9b3d3377…56edb5536b2bbe81`,
`376baac51cfe2759…f47a940b90a151dc`. ts2 (63 setup violations):
`20261121204450`, `d3cbf1071b8464ce…9ad428a2facf940b`,
`85d20d63a9da94da…5f922c3717202789`. Kept in `impl/pnr` by name.

Provenance of tr0, tr1 and tr2 (the trace build of section 3n,
`a2mega_accel_138B_trace.gprj`; three placements with no violation;
tr2 flashed 2026-11-21): sources = the commit that adds this paragraph; tool
V1.9.12.01, the same device. tr0: build stamp `20261121170651`,
bitstream sha256 `beed63d597b3af4d…39c5e123d4ecb81f`, of the lines that
are not header `738cf8356621cc10…ec856ac257004b89`. tr1:
`20261121172603`, `7d42b80e79f2585e…f51c52cacb5c0fb5`,
`6dea409032bff951…130768bc8d5b7f6a`. tr2: `20261121173753`,
`bbd358d2c686487a…2ed38234c5db4dca`, `06b286dcd9d43f9a…ce9a4f2396f43757`.
Kept as `impl/pnr/a2mega_accel_138B_tr0.fs` to `_tr2.fs` with their
reports.
**tr2 flashed 2026-11-21** over USB with the machine off, first
attempt, read-back verified, the card checked by its serial number
before it. Not yet loaded.

Provenance of p1r (p1 built again on 2026-11-21, after the scratch
directory with the kept bitstreams was emptied; for the comparison of
section 3m; flashed the same day): sources = commit `43cf0c96` in a separate
tree, with `prebuild.tcl` writing p1's own build stamp
`20261114213411` in place of the time of day, so the netlist is the one
p1 was placed from; tool V1.9.12.01, the same device. The report
repeats p1's to the last figure: no violation on any clock, worst slack
beyond the 0.5 ns +0.009 on the same path (the broker's run copy into
the last-address telemetry register), 13,215 logic cells, 11,918
flip-flops, 12,644 slices, 182 block RAMs; built in 4 minutes. The
file's sha256 is not p1's (`0be57353dadfe56f…0d5eddbc84d62e9e` against
`53133d79…`): the bitstream's header carries its time of creation, and
only the whole file's sum of p1 was recorded, so that the bits are p1's
is likely and not proven. The sum of the lines that are not header:
`4eb46b8e6092f363…31b4cbdd4c63c32b` (se2's, for the next time:
`f00f0e2151d1e4a6…bf3d103d2c3fad86`). Kept as
`impl/pnr/a2mega_accel_138B_p1r.fs`, with its timing report beside it;
se2 as `a2mega_accel_138B_se2.fs`.
**p1r flashed 2026-11-21** over USB with the machine off, first
attempt, read-back verified, after the card on the cable was checked
by its serial number (the first cable offered was the a2p25's). Not
yet loaded: the board has to be power-cycled.

Provenance of se0, se1 and se2 (the changed slot 6 rule and the
repair of a ROM copy begun under a RDY stall, section 3m; three
placements with no violation; se2 flashed 2026-11-16 07:26): sources = commit
`42b046a0`; the same tool and device. se0: build stamp
`20261115215920`, bitstream sha256
`175290c2fff44805…0feb6c19749ec7ee`. se1: `20261115222151`,
`8e7462c044c1a56a…fd8e056c7468c6f0`. se2: `20261115224949`,
`6053309260dd25bf…eff81916f3c07492`.

Provenance of sd0, sd1 and sd2 (the changed slot 6 rule, section 3m;
**two placements of three with no violation: not a closed build**; none
flashed): sources = commit `ba398b71`; the same tool and device. sd0:
build stamp `20261115204328`, bitstream sha256
`fbd43ef7d8b0c212…c45017b7a0aa4cc0`. sd1 (19 setup violations):
`20261115210940`, `a7563e040fda2d73…f33399564d4e0aa8`. sd2:
`20261115211624`, `95917a397d038a0f…2c6af4644759ac24`.

Provenance of sc0, sc1 and sc2 (speed control, section 3m; three
placements with no violation; sc1 flashed 2026-11-15 15:43): sources = commit `8df36beb`
(the bench alone changed after it); the same tool and device. sc0: build
stamp `20261115133453`, bitstream sha256
`40adcdbdd4aba2eb…0ddc1e832d552f46`. sc1: `20261115134447`,
`05d20b619356a6e0…7407890b74997d20`. sc2: `20261115140000`,
`a68adb5bf2c634a4…073399cfa4044519`. The firmware to go with it on the
test card: its own source `e96b40cf` with the four-file change of
sections 3l and 3m, sha256 `4691e43a65f1207f…3646f055191d74be`
(flashed 2026-11-15 15:43).

Provenance of p1 and p2 (the closed build of section 3k: section 3j's
logic, the period counter change, `Place_Option` 1; three placements
with no violation; p1 flashed 2026-11-15): sources = the commit that adds this
paragraph; the same tool and device. p1: build stamp `20261114213411`,
bitstream sha256 `53133d7907a9ee8a…bb40bcf65b6bc376`. p2: build stamp
`20261114215549`, bitstream sha256 `777cd2829cf717a9…80f3d3cb912e0ba9`.

Provenance of q1 (the write rule with the shadow register, section 3j;
an experiment, one clean placement of a source that closed two of five;
flashed 2026-11-14 19:20): sources = commit `b1aad584`; the same tool
and device; build stamp `20261114181935`; bitstream sha256
`2511dfa52b681192…31edcf9d3ad3`.

Provenance of x0 (the copy of the Mega II's RAM, section 3h; an
experiment, one clean placement of a source that closed two of three;
flashed 2026-11-14 15:39): sources = commit `7ab26835` without `rtag_q`
and with the `mc(2, NMQ, nh_dq)` line in `gen_sdc.py`; the same tool and
device; build stamp `20261114124800`; bitstream sha256
`308790d3bf5d88f2…6e5418a29d98`.

Provenance of t0 (the line memory, section 3e; flashed 2026-11-14 08:53):
sources = the
commit that adds this paragraph; the same tool and device; build stamp
`20261114020946`; bitstream sha256
`dd5d16229b2438a8…6339edea96909e7720`.

Provenance of m0 (the empty-entry fix, section 3c; on the card): sources
= the commit that adds this paragraph; the same tool and device; build
stamp `20261113175022`; bitstream sha256
`aaa7ca899b7fcd5a…bdfa95db0a7fa73711`.

Provenance of k0 (the DDR3 build at 105 MHz, section 3b): sources = the
commit that adds this paragraph; the same tool and device; build stamp
`20261113103322`; bitstream sha256 `4aad21337ff394c4…b620fb41072f`.

Provenance of fx2 (the early socket request, on the card): sources = the
commit that adds this paragraph; the same tool and device; build stamp
`20261112184610`; bitstream sha256 `cc7d3cb5a33f90d8…2476b571f5`.

Provenance of aoz: sources = the commit that adds this page; Gowin
V1.9.12.01, GW5AST-LV138PG484AC1/I0 device version B; build stamp
`20261112104329`; bitstream sha256 `48c06bbc72bca6da…7cb8c04baa`. The
bitstream options are the 138B full build's (`impl/a2mega_138B_process_config.json`
copied, with the probe's place and route options).
