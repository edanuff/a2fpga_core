# Peripheral Card Emulation

> Status (2027-01-01): Z80 SoftCard boots CP/M on a real ][+ (2.23 60K) and a real //e (a2p25, Apple II variant) after its read-data sample point was moved; open: a garbled `DIR` with a 1980 Microsoft RAMCard on the ][+, and the a2n20v2 boards' read sample looks marginal on a ][+. Still off in every profile. 2026-12-30: the a2mega's card-on timing figures marked as the 105 MHz constraint's (the accelerator's clock is 115 MHz since). 2026-12-29: Z80 SoftCard added (off in every profile; simulated at RTL and gate level, timing closed on the a2mega 138K and the a2n20v2, not run on hardware by then). Wired on the a2mega, a2p25, a2n20v2 and a2n20v2-Enhanced (fits its dualrate project, not its framebuffer one).
> 2026-10-25: catalog re-read from the board tops and `hdl/slots/slots.hex`. Disk II,
> the ProDOS hard disk and Uthernet II ship on the coprocessor boards; CardROM is excised.

The catalog of virtual Apple II cards the core provides — what each emulates, the upstream cores it
reuses, and where the HDL lives. How cards attach to the bus and how to add one is in
[bus-interface.md](bus-interface.md); the sound mixing is in [audio.md](audio.md). This page is the
per-card reference.

Each card is a slave on [`a2bus_if`](../hdl/bus/a2bus_if.sv) + [`slot_if`](../hdl/slots/slot_if.sv)
with an 8-bit card **ID**, assigned to a slot by [`slots.hex`](../hdl/slots/slots.hex) (and
reconfigurable at runtime by the coprocessor). Default assignment:

| Card | ID | Default slot | Emulates | Boards |
|---|---|---|---|---|
| SuperSprite | 1 | 7 | Synetix SuperSprite (TMS9918A VDP + AY-3-8910) | Tang Nano 20K boards, a2mega 138K |
| Mockingboard | 2 | 4 | Sweet Micro Systems Mockingboard (2× AY-3-8910 + 2× 6522) | all but a2mega 60K and a2p25 |
| Super Serial Card | 3 | 2 | Apple Super Serial Card (6551 ACIA) | all but a2mega 60K and a2p25 |
| Disk II | 4 | 5 | Apple Disk II controller, images served track-on-demand by the coprocessor | a2n20v2-Enhanced, a2mega, a2p25 |
| Uthernet II | 5 | 3 | a2RetroSystems Uthernet II (WIZnet W5100), network engine on the coprocessor | a2n20v2-Enhanced (USB Ethernet), a2mega and a2p25 (WiFi or CDC-ECM/NCM USB Ethernet) |
| ProDOS HDD | 6 | 6 | AppleWin-style ProDOS hard-disk card, two block-device units served by the coprocessor | a2n20v2-Enhanced, a2mega, a2p25 |
| Videx VideoTerm | 7 | (3, Apple ][+) | Videx VideoTerm 80-column card | a2p25_ii |
| Z80 SoftCard | 8 | none | Microsoft Z80 SoftCard (Z80 as a DMA bus master, for CP/M) | wired on a2mega, a2p25, a2n20v2 and a2n20v2-Enhanced, **off in every profile** |

The per-board set is decided in `boards/<board>/hdl/<board>_profile.vh` (and per die on the
a2mega); the exact table is in [boards.md](boards.md#which-cards-each-board-carries).

## SuperSprite — [`supersprite.sv`](../hdl/supersprite/supersprite.sv)

Emulates the Synetix SuperSprite: a **TMS9918A VDP** plus an **AY-3-8910** PSG (the original's
TMS5220 speech synth is not implemented). The VDP is the **F18A** core ([`hdl/f18a/`](../hdl/f18a/),
`f18a.sv` + the VHDL core), a TMS9918A-compatible implementation. The PSG is the shared
[`YM2149`](../hdl/support/YM2149.sv) core; its three channels sum to a 10-bit mono output that feeds
the [audio mix](audio.md).

The card composites its VDP output **over** the Apple video: it takes the Apple RGB in and emits
`ssp_r/g/b` with the sprite/VDP layer overlaid (transparency or external-video mode), which then
goes to HDMI. The [`f18a_gpu_if`](../hdl/f18a/f18a_gpu_if.sv) (the F18A's on-VDP GPU) is wired but
held idle — present for future use, not driven today.

## Mockingboard — [`mockingboard.sv`](../hdl/mockingboard/mockingboard.sv)

Emulates the Mockingboard: **two AY-3-8910 PSGs** (two [`YM2149`](../hdl/support/YM2149.sv)
instances), each driven by a **6522 VIA** ([`via6522.vhd`](../hdl/support/via6522.vhd)). The left
VIA/PSG and right VIA/PSG are split by `addr[7]`, giving stereo (`audio_l_o`/`audio_r_o`, 10-bit
each → the [audio mix](audio.md)). `irq_n_o` is asserted when either VIA raises an interrupt. The
Votrax SC-01 speech chip is not implemented.

## Super Serial Card — [`super_serial_card.sv`](../hdl/ssc/super_serial_card.sv)

Emulates the Apple Super Serial Card: a **6551 ACIA** ([`uart_6551.v`](../hdl/support/uart_6551.v))
plus the card's **2 KB firmware ROM** ([`ssc_rom.vhd`](../hdl/ssc/ssc_rom.vhd)). The UART occupies
the slot's device register space; the ROM maps into the card's I/O/C8 ROM space when `INTCXROM` is
inactive (it reads `a2mem_if` for that). The UART's TX/RX connect to the board's host serial line
(over USB), giving **ADTPro**-compatible serial — including bootstrapping from it.

## Disk II — [`apple_disk.sv`](../hdl/disk/apple_disk.sv) (`DiskII`) + [`drive_ii.sv`](../hdl/disk/drive_ii.sv)

A Disk II controller (the Apple-II_MiSTer / Edwards `drive_ii` lineage) serving two drives
**track-on-demand**: on a seek, `drive_ii` raises a request on the drive side of
[`drive_volume_if`](../hdl/disk/drive_volume_if.sv) (`lba`/`blk_cnt`/`rd`), the coprocessor
streams the requested nibblized track (6656 bytes) into the card's memory window (an SDRAM /
DDR3 / HyperRAM port, or a BSRAM buffer inside the ESP32 connector) and pulses `ack`; writes go
back the same way. `.nib` images are served as-is; `.dsk`/`.do`/`.po`/`.2mg` are nibblized on the
fly in the coprocessor firmware (6-and-2 GCR, read-write with decode-on-flush). Design record:
[boards/a2n20v2-Enhanced/docs/disk_image_serving_design.md](../boards/a2n20v2-Enhanced/docs/disk_image_serving_design.md).
The "WORK IN PROGRESS / requires PicoSoC" header comments in the two source files predate this
and are stale.

Timing trap: the nibble register advances on the **rising** `phi0` edge (the start of the read
window), never on `phi1_posedge`; the wrong edge races the 6502's latch and produces boot hangs
and I/O errors.

## ProDOS hard disk — [`hdd.sv`](../hdl/disk/hdd.sv)

An AppleWin-style ProDOS HDD interface card with its own driver ROM
([`hdd_rom.a65`](../hdl/disk/hdd_rom.a65), assembled to `hdd_rom.hex`). Because the 6502 cannot be
halted on a real bus, commands are asynchronous: reading EXECUTE (`$C0s0`) latches the command
and sets the busy bit, the driver ROM polls STATUS until the coprocessor has served the 512-byte
block over the unit's `drive_volume_if`, then streams it through the NEXTBYTE port. Two units
(`.hdv`/`.po`/`.2mg` images, LBA 1:1 into the file), each with a 512-byte BSRAM sector buffer and
a block window in the board's memory. Code traps are recorded in the module header (an
`STA abs,X` false read, the Gowin DPB write mode, `data_out_en`). Until 2026-11-13 the WRITE
drain stored every word of a block one word late (word 0 stale), which corrupted ProDOS
directory blocks on every board that let the card write; root cause, fix and bench
(`sim/disk/run.sh`): [HDD_BLOCK_WRITE_SHIFT.md](../boards/a2p25/docs/HDD_BLOCK_WRITE_SHIFT.md).

**Volumes past 32 MB (a2mega only; hardware-checked 2026-12-13 on board #2: GS/OS 6.0.4 mounts a 169 MB HFS volume; deep reads and writes not yet exercised).** A ProDOS
block call carries a 16-bit block number, so the card above stops at 65535 blocks. Built with
`SMARTPORT = 1` the card carries a second firmware,
[`hdd_sp_rom.a65`](../hdl/disk/hdd_sp_rom.a65) (`hdd_sp_rom.hex`, 2 KB), which adds a SmartPort
interface next to the same ProDOS driver and boot code: SmartPort READBLOCK/WRITEBLOCK carry a
3-byte block number, which is how GS/OS reaches a large HFS volume. What changes:

- **ROM.** The firmware does not fit the 256-byte slot page. `$Cn00-$CnFF` is the image's last
  page (signature, three entry stubs, trailer) and the driver runs in the shared expansion ROM
  space `$C800-$CEFF`, which the card owns from an access to its `$Cnxx` page until an access
  to `$CFFF`. `$Cn07` is `$00` (SmartPort); `smartport_en_i = 0` makes the card serve `$3C`
  there instead, which hides SmartPort and keeps autoboot on a ][, ][+ or unenhanced IIe (the
  connector has the bit, HDD0 CTL write bit 7; the firmware has no setting for it yet).
- **Registers.** `$C0sC` block number bits 23:16 (the ProDOS entry writes 0), `$C0sD-$C0sF` the
  unit size in blocks, not saturated, and STATUS gains b6 write-protected / b5 on line for the
  selected unit. `$C0s9/$C0sA` still saturate at `$FFFF` for ProDOS 8.
- **Coprocessor side.** `esp32_ospi_connector` `HDD_WIDE = 1` (CAP0 bit 2): the plain register
  space is full, so the third byte rides on the ACK register (read = block number bits 23:16;
  a write with bit 7 set loads size bits 22:16 and does not acknowledge). The firmware reads
  the capability bit and then mounts images up to 2 GiB; on a core without it the 32 MiB limit
  stands.
- **Four units (2026-12-13).** Unit 3 checked on an a2mega 138K under GS/OS 2026-12-16 (Ultima VI
  ran from it; its writes and the last 512 reads were checked against the image); unit 4 has only
  been simulated, and the a2mega builds of record still have two units. `hdd.sv`
  `UNITS = 4` and the connector's `HDD_UNITS = 4` (CAP0 bit 3) add units 3 and 4. They exist
  only through the SmartPort entry, so GS/OS sees four devices; the ProDOS block entry still
  names two (drive 1 and 2), and whether ProDOS 8 2.x mirrors the other two onto spare
  slot/drive numbers has not been tried. `$C0s3` b0 is the second unit-select bit and STATUS
  b1 says the card has four; the firmware reads that for its device count. The card runs one
  request at a time, so units 3 and 4 use the block windows and register channels of units 1
  and 2: a request's REQ read has bit 2 set when it is for the channel's upper unit, and an
  ACK write with bit 6 set (bit 7 clear) selects which unit of each channel the CTL and SIZE
  writes land in. The menu's DISK IMAGES page shows HD3 and HD4 on such a core; the defaults
  are `hdd3.*` / `hdd4.*`. Saved settings from before this change are carried over.
- **Slow storage and late answers (2026-12-16; simulated, not yet run on hardware).** The card
  waits a limited time for the MCU to finish a block, then gives the Apple I/O error `$27`
  (`ACK_TIMEOUT_BITS`). The limit was 2.5 s, and a cheap USB stick was measured holding single
  writes for 6-7 s, so writes failed, and the acknowledge that came afterwards completed
  whatever the Apple had asked for next: a read got the previous block in the window, a write
  was reported stored when it was not. On the a2mega the limit is now 40 s, and requests are
  numbered (`hdd_ack_gate`, connector `HDD_ACK_TAG`, CAP0 bit 4): REQ bits 5:3 carry the number
  and an ACK write of `0x21 | number << 2` completes that request only. On a core without the
  numbers the firmware re-reads the request before it acknowledges, which closes all but a very
  short gap. The a2p25 and the Enhanced keep the 2.5 s limit and have no numbers. Console `hdd`
  shows how many answers came too late; `hdd trace` marks them `LATE`.
- **SmartPort calls.** STATUS (codes 0 and 3), READBLOCK, WRITEBLOCK, FORMAT (no-op) and INIT.
  CONTROL answers `$21`; the character-device and extended (`$40+`) commands answer `$01`. The
  device reports as a non-removable hard disk: swap an image from the menu, then restart GS/OS.

Benches (`sim/disk/run.sh`): the firmware on an emulated 6502 (`test_hdd_sp_rom.py`) and the
card's expansion ROM and 24-bit registers (`tb_hdd_smartport.sv`).

## Uthernet II — [`uthernet2.sv`](../hdl/uthernet2/uthernet2.sv)

Emulates the register/memory front end of an a2RetroSystems Uthernet II: the WIZnet **W5100** in
indirect bus mode, four `$C0nX` registers over an on-chip dual-port copy of the W5100 address
space (9 BSRAM blocks on the Tang Nano 20K). The socket engine and the network bridge run on the
coprocessor, which reaches the backing store through the connector's memory SPACE 3 and is
notified of socket commands by a per-socket doorbell. MACRAW mode is implemented (IP65, ADTPro,
Contiki, Marinetti); the hardware TCP/UDP socket modes are not. On the Enhanced the frames go
out a USB-Ethernet adapter (RTL8152 / ASIX vendor drivers); on the a2mega and a2p25 the ESP32
bridges them to WiFi with MAC NAT, or to a CDC-ECM/NCM USB-Ethernet adapter on its USB-C port
(same MAC NAT; ECM is the working mode, on RTL8152B, RTL8153 and AX88179B adapters, and NCM does
not work yet; see the ESP32 port notes). Design and the FPGA-to-firmware contract:
[UTHERNET2.md](../boards/a2n20v2-Enhanced/docs/UTHERNET2.md) and
[UTHERNET2_PROTOCOL.md](../boards/a2n20v2-Enhanced/docs/UTHERNET2_PROTOCOL.md); the ESP32 side in
[ESP32_ENHANCED_PORT.md](../boards/a2mega/docs/ESP32_ENHANCED_PORT.md#networking). On the a2p25
since the 2026-11-15 BSRAM pass.

Throughput and integrity test for real machines: [`apple2/u2test`](../apple2/u2test/README.md),
a ProDOS program that sends and receives a checked pattern through socket 0 against
`tools/u2test_server.py` (bench: `sim/u2test/run.sh`; first runs on the a2p25 //e and ROM 03 IIgs 2026-12-31: no data
errors; it found a lost-command race and an ingress ring overflow in the ESP32 firmware, both fixed, see the README).

## Z80 SoftCard — [`z80_softcard.sv`](../hdl/softcard/z80_softcard.sv)

Emulates the **Microsoft Z80 SoftCard**: a Z80 that takes the Apple II bus over from the 6502 so
the machine can run CP/M. The Z80 is the **T80** core; the CPU select flip-flop, the address
translation and the clocking scheme were lifted from the Apple-II_MiSTer core's SoftCard
(`rtl/apple2_top.v` there).

**Status (2027-01-01): boots CP/M on a real ][+ and a real //e, on the a2p25's Apple II variant
only; simulated only on every other board; off in every profile.** It is the first card in this
project that **masters the Apple II bus**. Read the hardware status (with one open issue) and the
bring-up list below before turning it on.

How it works:

- Any write to the card's `$Cnxx` page toggles which CPU owns the bus (the Z80 sees that page at
  `$Enxx`). Reset gives the bus back to the 6502 and resets the Z80.
- While the Z80 has the machine the card holds **RDY** low throughout and, for each Apple cycle
  it uses, `/DMA` low, which stops the 6502's clock and floats its address and R/W drivers;
  the card turns the address transceivers round and drives address, R/W and (on writes)
  data. The Apple performs each access exactly as it would for the 6502, so RAM,
  ROM, soft switches, the language card and all other cards, physical and virtual, behave as
  usual, and the core's own bus capture (shadow memory, video, slot decode) follows the Z80's
  cycles off the pads.
- **The 6502 is refreshed.** An NMOS 6502 is dynamic and `/DMA` stops its clock. Apple's DMA
  note (Tech Info Library 106) allows 40 µs, but Wozniak's own advice is "five or six"
  microseconds, the figure he gives for the SoftCard, after 6502s that survived 40 µs when new
  stopped surviving it as they aged; Rockwell's manual says state can be lost after 5 µs with
  the clock low. The original card frees the 6502 for one full cycle at every Z80 opcode
  fetch, so its gap runs from 2 Apple cycles to about 10 (the longest Z80 instruction), with
  RDY keeping the 6502 from advancing. (The GGLabs GZ/80 schematic shows the arrangement:
  `RFSH` and an `NMOS` strap into the GAL that makes `DMA`, and `CARD_ON` pulling RDY.) The
  MiSTer core has nothing of the kind, since its 6502 is a core it freezes. This card gives the
  Apple cycle after every Z80 memory access back to the 6502: `/DMA` is released for that whole
  cycle, the 6502 re-reads the address it is parked on and stays there. The Z80 never starts a
  memory access in that cycle, so it costs no speed, and the 6502 is clocked every second Apple
  cycle (about 2 µs). If `REFRESH_MAX` (4) card cycles ever pass without one, a refresh is
  forced, which keeps the worst case inside Wozniak's figure. `/DMA` changes only just after
  PHI0 falls, as Apple's note asks.
- Address translation is the SoftCard's: Z80 `$0000–$AFFF` → Apple `$1000–$BFFF`,
  `$B000–$DFFF` → `$D000–$FFFF`, `$E000–$EFFF` → `$C000–$CFFF`, `$F000–$FFFF` → `$0000–$0FFF`.
- The Z80 gets two clock enables per Apple cycle, both early in PHI1, and `/WAIT` stretches T2 of
  a memory access across PHI0. A memory access therefore takes exactly one Apple cycle, with the
  address on the bus about 200 ns into PHI1, and internal T states run at 2 MHz, as on the
  MiSTer core. A card cycle in which the Z80 turns out to have no access is driven as a read of
  `$FFFF`, so the Z80's refresh address never touches a soft switch.
- Read data is taken from the raw data pads as PHI0 falls, by default about 9 ns after it (see
  **Read-data sample point** below; `a2bus_if.data` is sampled mid-PHI0, which is right for 6502
  write data and too early for RAM read data). On the a2bridge boards there are no raw pads; see **Boards**.

Differences from the MiSTer original, all because the 6502 here is a real one on the
motherboard and not a core in the same FPGA: the Z80 cannot simply be muxed onto an internal CPU
bus, so the card is a DMA master that takes the bus a cycle at a time (`/DMA`, then transceiver
direction, then the FPGA pins) and refreshes the 6502 in between;
and the MiSTer core's two-cycle guard counter after a toggle is not needed, because each write
is one discrete strobe here.

**Interrupts**, as on the Microsoft card and off by default. Its switch S1-4 lets the slot's
`/IRQ` reach the Z80's `/INT` and S1-3 lets `/NMI` reach `/NMI`. Each is a run-time setting
(2027-01-01): the card's `int_en_i` / `nmi_en_i` inputs, driven on the a2mega, a2p25 and
a2n20v2-Enhanced by a coprocessor register and set from the SLOT ASSIGNMENTS screen (see
"Slot menus" below). The parameters `INT_ENABLE` / `NMI_ENABLE` (`Z80_SOFTCARD_INT_ENABLE` /
`Z80_SOFTCARD_NMI_ENABLE` on the board tops) remain as a build-time "always on" and are the
only control on the a2n20v2, which has no coprocessor. The switch sits ahead of the line's
synchronizer, so turning S1-3 on while `/NMI` is low gives the Z80 an `/NMI` edge. Nothing
drives the data bus on the Z80's interrupt acknowledge, and the original's pull-ups make it
read `$FF`: RST 38h in mode 0, so the handler is at Z80 `$0038` = Apple `$1038`. The card
supplies that `$FF`. The handler is not meant to service the device: it hands the machine to
the 6502 (SoftCard manual, part 2, "Interrupt Handling"), which sees the same interrupt and
services it. With both off (the GGLabs gZ80 has no routing at all, and the MiSTer core ties
both inputs high) an Apple interrupt that arrives in Z80 mode stays pending until CP/M next
calls the 6502. On the a2mega and the a2p25 the `a2_irq_n` pin is read back
(it goes through an LSF0108, which passes both ways), so the Z80 sees physical cards'
interrupts as well as this FPGA's own. `/NMI` is the slot pin.

Not modelled: the DMA daisy chain (the card does not wait for DMA IN). The card has no ROM
(the original has none either).

**Boards.** The card's bus-master port is board-neutral (`dma_n_o`, `rdy_n_o`, `addr_dir_o`, `addr_oe_o`,
`addr_o`, `rw_n_o`, `data_oe_o`, `data_o`). The a2mega and a2p25 tops wire it: `a2_a`, `a2_rw_n`,
`a2_dma_n` and `a2_rdy_n` become `IOBUF`s inside `generate if (Z80_SOFTCARD_ENABLE)` and `a2_a_dir` follows
the card, so a build with the card off has the same input-only pins as before.

The **a2n20v2** reaches the bus through the a2bridge CPLD, which needed no change: it already
has address and data output registers and `/DMA`, RDY and R/W among its open-drain control
bits. `apple_bus` (`BUS_MASTER_ENABLE`, set by the card's profile flag) turns the card's cycle
into host-port transactions; [bus-interface.md](bus-interface.md#bus-mastering-dma) has the
sequence. What differs from the level-shifter boards:

- **Everything lands later in PHI1.** PHI1 as the FPGA sees it is about 8 `clk_logic` late
  (`cdc_denoise`) and each bridge register takes two more. In the bridge bench `/DMA` moves
  about 270 ns into PHI1 (still well inside it, so the 6502 never sees a cut clock), the
  address is complete by 400 ns and R/W by 435 ns (PHI1 is
  489 ns), against about 210 ns on the a2mega. A real 6502 is allowed 300 ns plus its
  clock delay.
- **The read sample looks marginal on a ][+ (open, 2027-01-01).** 445 to 465 ns into PHI0 is
  24 to 44 ns before its fall; the ][+ measured below was clean at 28 ns and unreliable at 46.
  `run_bridge.sh` still gives read data from 300 ns into PHI0, so it does not test this.
- **Read data comes from the bus capture** (`a2bus_if.data`, `READ_TAP` 0). In a card cycle
  `apple_bus` reads the data register three ticks earlier than usual (`MASTER_READ_COUNT`),
  445 to 465 ns into PHI0; its ordinary read lands just after PHI0 has fallen, which suits a
  6502 cycle and not a card read.
- **R/W can only be pulled low.** The CPLD's control bits are open drain and neither the
  CPLD nor the a2n20 board has a pull-up on R/W, so in a card read cycle (6502 off the bus)
  nothing drives R/W high. The Microsoft card and the gZ80 drive it. Whether the motherboard
  holds it high well enough is the first thing to scope on this board; if it does not, the
  fix is in the CPLD (drive bit 0 push-pull while `bus_address_oe_n` is low), not here.
- **The slot is a top parameter** (`Z80_SOFTCARD_SLOT`, default 1, the one slot `slots.hex`
  leaves empty), written into the slot table once after FPGA reset, because this board has
  no slot menu.
- The Z80's `/IRQ` and `/NMI` inputs are the control lines `apple_bus` reads back from the
  CPLD (with `BUS_MASTER_ENABLE` they are sampled while the CPLD drives the host port).

The **a2n20v2-Enhanced** is wired the same way (one `top.sv` serves its three projects, and
all three list the card's files), except that the slot comes from the slot table the BL616
manages (its slot screen offers the card when the core has it; see "Slot menus" below). Trial
builds with the card on (2026-12-29, one each):

| Project | card off | card on |
|---|---|---|
| dualrate | 14,736 logic (72%), 30 BSRAM, clean | 17,610 logic (85%), 94% of slices, 31 BSRAM, **0 setup / 0 hold** (`clk_logic` 64.5 MHz against 54, `clk_sdram` 128 against 108) |
| framebuffer (`_fb`) | 16,089 logic (78%), 37 BSRAM, clean | **does not route**: 19,013 logic (92%), 98% of slices, 281 unrouted nets |
| classic | not built | not built (the profile records it as BSRAM-bound) |

So on the Enhanced the card is a dualrate-only option today; the framebuffer project would
have to give something up first. Both SDCs carry the six T80 lines, commented out.

**Slot menus (2027-01-01; firmware compiled, not run on hardware).** The card has no place in
`slots.hex`, so it reaches a slot only through the coprocessor's slot map. Both connectors
advertise a core built with it in CAP0 (register `0x05`) bit 5: `esp32_ospi_connector` and
`bl616_spi_connector` take a `Z80_SOFTCARD` parameter that the a2mega, a2p25 and
a2n20v2-Enhanced tops set from `Z80_SOFTCARD_ENABLE`. The ESP32 firmware (`A2CAP_Z80_SOFTCARD`,
`A2CARD_Z80_SOFTCARD` in `a2fpga_regs.h`) and the BL616 host firmware (`CARD_Z80_SOFTCARD` in
`settings.h`) read the bit when the SLOT ASSIGNMENTS screen opens and list Z80 SOFTCARD as a
choice only when it is set. A core from before this reads 0 there, so older cores and every
stock build (flag 0) never show the card. A saved map that names the card on a core without it
leaves that slot empty.

The card's two interrupt switches are on the same screen, on a core that has the card:
`Z80 /IRQ SWITCH S1-4` and `Z80 /NMI SWITCH S1-3`, each OFF or ON, part of the same draft as the
slot rows (SAVE keeps them, SAVE + APPLY NOW also writes them to the core). They are saved as
`z80_switches` in the settings blob (bit 0 = S1-4, bit 1 = S1-3; one reserved byte, so older
blobs load as both off) and written to the core at boot with the slot map, before the Apple II
is released. The register is GS window index 61 on `esp32_ospi_connector` and `0x6F` on
`bl616_spi_connector`: RW, 0 at power-up, not cleared by the Apple II's reset, and absent
(reads 0, writes ignored) in a core without the card.

**Cost.** On the a2mega 138K (2026-12-29, card on against card off) the card adds about 2,600
logic cells, 870 registers and one BSRAM (part of the T80's opcode decode); nearly all of it
is the T80. The 138K has the room. The a2p25's Apple II variant takes it, barely: on
2027-01-01 `a2p25_ii.gprj` with the card on used 19,918 of 23,040 logic cells (87%, against
16,807 with the card off), 12,439 registers (against 11,581), 44 of 56 BSRAM (against 43) and
11,207 of 11,520 slices (98%, against 92%). The a2n20v2 has it: on 2026-12-29 the
card-on build used 11,656 of 20,736 logic cells (57%, against 8,715 and 43% with the card
off), 5,244 registers (34%, against 4,410) and 41 of 46 BSRAM (against 40). That is about
2,940 logic cells and 830 registers on this family, the bridge bus-master path included.

**Read-data sample point** (`READ_TAP`, level-shifter boards). The card keeps the last eight
samples of the data pads and takes one of them at the `phi1_posedge` strobe; tap *k* is *k*+1
`clk_logic` ticks before it. On a ][+ RAM data reaches the bus through latches clocked by `/RAS`
rising, one 14M period (70 ns) before PHI0 falls, and until then they hold the **video** byte.
The first hardware core sampled at tap 4 and the Z80 often ran on video data. Parked 6502 reads
of `$0303` on that ][+ (2027-01-01, a2p25, times nominal from PHI0 falling):

| tap | time | correct of 119 |
|---|---|---|
| 0 | +28 ns | 119 |
| **1 (default)** | +9 ns | 119 |
| 2 | -9 ns | 119 |
| 3 | -28 ns | 119 |
| 4 | -46 ns | 82 |
| 5 to 7 | -65 ns and earlier | 0 |

These are 6502 reads of motherboard RAM on one machine. Nothing has been measured later than
+28 ns, and a slot card that lets go of the bus as PHI0 falls would show up on that side first.

**Bus trace** (`hdl/softcard/z80_bus_trace.sv`, a2p25 only, off by default:
`A2_INSTR_Z80_TRACE`, 3 BSRAM). Records 256 Apple cycles, 16 of them before the trigger (a
write to `$C4xx` or any access to `$C400`), with address, data, R/W, `/DMA`, RDY, the Z80's own
strobes and the data pads at all eight taps. It assumes the card is in slot 4. It survives the
Apple's RESET, not a power cycle. `tools/z80_trace_read.py` reads it over the ESP32's telnet
console and can move the sample point at run time (`--tap 0..7`).

**Hardware status (2027-01-01)**, a2p25, one core build with the trace. On a ][+ with the a2p25 in
slot 7, the virtual card in slot 4 and both interrupt switches off:

- A Z80 test program took the machine and handed it back five times out of five.
- CP/M 2.23 60K boots and runs, with the virtual Videx in 80 columns, using a modern (JD Micro)
  language card in slot 0.
- **Known issue, cause unknown:** with a 1980 Microsoft RAMCard in slot 0 instead, CP/M boots and
  `STAT` works but `DIR` is garbled and sometimes hangs. That RAMCard has not been cleared or
  blamed. 6502 reads of it were right at all eight taps; the Z80's own accesses to it have not
  been traced.

On a //e, the same core: CP/M boots and `DIR` is clean.

Not tested: the interrupt switches, long Z80 sessions, any other board.

**Bring-up list** (before `A2_FEATURE_Z80_SOFTCARD` goes to 1 on a board):

1. Build with the card on and close timing. **a2mega 138K: done (2026-12-29)**, three rolls
   of the final source at 0 setup / 0 hold with the card and both interrupt switches on
   (`tools/roll_farm.sh a2mega -g a2mega_138B.gprj -n 3`), and three more with the card off.
   What it took:
   - **The T80's VHDL port defaults had to go.** GowinSynthesis V1.9.12.04 does not honour a
     default value on a VHDL input port: it wired `CEN`, `DIRSet`/`DIR` and `out0` to
     unrelated nets of the design, so the Z80 as imported could not run and the stray nets
     showed up as timing paths from other cards into the core. See `hdl/softcard/t80/README`.
     Every timing figure taken before that fix is void.
   - **A multicycle exception for the core**, in `a2mega_138b.sdc`, **shipped commented out**:
     Gowin stops with TA2003 on a constraint whose objects do not exist, so the six lines can
     only be live while the card is built. Uncomment them when the profile flag goes to 1.
     What they say: the T80 only advances on
     `z80_cen_r`, at most every third `clk_logic`, so paths inside it (register to register,
     and from the decode block ROM's outputs) have two periods. Without it the core misses
     54 MHz by about 1.8 ns. The card's own registers and every path between the card and
     the core stay single-cycle. Caveat, recorded in the SDC: Gowin folds the enable into
     the D logic of most T80 flops, so the exception rests on the enable spacing
     (`CEN_A_TICK`/`CEN_B_TICK` three apart), not on CE pins; keep that spacing.
   - **The power-up flag.** Gowin gives the T80 a flop that is 0 for one clk after
     configuration and 1 afterwards, and merges it with the identical flop of the
     Mockingboard's 6522, far away. Its paths into the core get the same two periods, by
     the flop's name (`mockingboard/m6522_left/port_b_c_7_s0`). If the name changes the
     constraint matches nothing and the path fails timing again, which is the safe way round.
   - `clk_gs`, `clk_sym` and `clk_pix` have no card logic on them, but the card's logic
     moves their placement. Three rolls each of the final source, worst slack per clock:

     | | `clk_logic` | `clk_gs` | `clk_sym` | `clk_pix` |
     |---|---|---|---|---|
     | card off | +0.24 | +0.04 | +0.30 | +0.76 |
     | card on, both interrupt switches on | +1.46 | +0.12 | +0.24 | +0.31 |

     All six rolls are 0 setup / 0 hold. These clocks run at hundredths to tenths of a
     nanosecond on this board with or without the card (the accelerator's `u_brk`
     `ea_r → fx_c` cone is the `clk_gs` floor; an earlier card-on roll missed it by 0.15 ns),
     so a card-on build needs its own three rolls. (These figures are from the 105 MHz
     `clk_gs` constraint. The accelerator's clock is 115 MHz since 2026-12-30.
     Three card-on rolls at it with `READ_TAP` 1 and the interrupt switches at run time
     (2027-01-01) are also 0 setup / 0 hold; worst slack `clk_gs` +0.05, `clk_sym` +0.02,
     `clk_logic` at least +1.94.)
   - **One board path outside the card**: the HyperRAM calibration readout's two-flop
     synchronizer (`dbg_slotcap_cal_s0`) missed hold by 0.018 ns in two card-on rolls. Its
     first stage is now a false path in `a2mega_138b.sdc`, like the SDC's other quasi-static
     sources.
   **a2n20v2: one clean build each way (2026-12-29)**, card on and card off, 0 setup /
   0 hold (`tools/build.sh a2n20v2`; card on: `clk_logic` 73 MHz against 54, worst setup slack +4.9 ns;
   card off: 77 MHz). `a2n20v2.sdc` carries the same six
   lines, commented out in the same way; without them the T80 misses by 1.5 ns and nothing
   else fails. One build is not the three rolls a release wants.
   **a2p25, Apple II variant: one clean build each way (2027-01-01)**, `a2p25_ii.gprj` card on
   and card off, 0 setup / 0 hold (`clk_hr` 62.6 MHz against 54 with the card on). `a2p25.sdc`
   carries the same six lines, commented out. With the card and the trace: 88% of logic, 50 of
   56 BSRAM, also clean. Each is a single build: roll it three times before relying on it. The IIgs variant (`a2p25.gprj`, same SDC) has not been
   built with the card on.
   The a2mega 60K SDC (`a2mega.sdc`) has no exception yet and has not been built with the
   card on. With the card off the four bus ports synthesize as plain `IBUF`s
   and no card logic is built.
2. Scope `/DMA`, RDY, an address line, R/W and a data line against PHI0 on a ][+ (NMOS 6502)
   and a //e: `/DMA` moving only just after PHI0 falls and high every second cycle, no
   contention where the bus changes hands, address stable by ~250 ns into PHI1 (~400 ns on
   the a2n20v2, where it is the figure to worry about: check a //e's MMU and a ][+'s ROM
   read with it), R/W back high and write data held past PHI0's fall. Then the test that matters on the NMOS machine: leave
   the Z80 running for minutes and hand back; the 6502 must carry on. The tick positions are parameters of the card
   (`CEN_A_TICK`, `CEN_B_TICK`, `BUS_TICK`, `READ_TAP`).
3. Check the LSF0108 path for R/W: it is driven push-pull from the FPGA while the card has the
   bus and released otherwise (nothing on a ][+ motherboard drives R/W while `/DMA` is low).
   **a2p25: R/W read back right at the FPGA pin in every traced cycle (2027-01-01).** **On the a2n20v2, check R/W in a card read cycle first**: it
   is undriven there (see **Boards**), and a low or slow R/W turns Z80 reads into writes.
4. Assign the card to a slot (the coprocessor's SLOT ASSIGNMENTS screen, which lists
   Z80 SOFTCARD on a core built with it; `Z80_SOFTCARD_SLOT` on the a2n20v2; CP/M expects slot 4, which displaces the Mockingboard) and boot a SoftCard CP/M
   disk.

Benches, in `sim/softcard/` (Verilator):

- `run.sh`: a modelled 6502, RAM with realistic read-data timing and the `a2bus_if` strobes as
  `apple_bus` builds them; checks both hand-overs, the translated reads and writes,
  address/R/W/data stability around PHI0, no bus contention, no soft-switch access from idle
  Z80 cycles, release on reset, and the 6502 refresh: clocked at least every `REFRESH_MAX` + 1
  cycles with RDY low and never advancing (a second run forces the refresh path). Verilator
  does not read VHDL, so the Z80 here is `t80s_pin_model.sv`, a stand-in that reproduces the
  T80s pin timing for a handful of opcodes.
  Read data is on the bus only from about 14 ns before PHI0 falls (the ][+ worst case) until
  30 ns after; the old sample point fails with it. `+tap=N` overrides the tap.
- `run_trace.sh`: `run.sh` with `z80_bus_trace.sv` beside the card, every recorded cycle compared
  with the bench's own record; a second run dips R/W and the trace must show it.
- `run_gate.sh`: the same testbench on the **synthesized netlist** of the card and the real T80
  (GowinSynthesis, then Verilator with small cell models; needs a Gowin install, about two
  minutes). This is the only check that the T80 itself runs on the card, and it is not
  optional: as first imported, the T80 simulated nowhere and synthesized wrong.
  GowinSynthesis does not honour default values on VHDL input ports and wired the core's
  clock enable, save-state inputs and `out0` to unrelated nets; `hdl/softcard/t80/README`
  records the changes that fix it. The script also fails if any card net other than the
  three the card really drives is an input of the T80 in the netlist, because the test
  program alone does not exercise every such input. Run it after any change under `hdl/softcard/` and after a Gowin
  upgrade.
- `run_bridge.sh`: the `run.sh` testbench with the card behind the **real
  `hdl/bus/apple_bus.sv`** (bus-master path on) and `a2bridge_model.sv`, a register-for-
  register model of the CPLD, as on the a2n20v2. The same checks, with the later address
  and R/W limits above, plus: the CPLD never pulls R/W against the 6502, the FPGA and the
  CPLD never both drive the host port, and a card cycle's read data is sampled 400 to
  480 ns into PHI0. Run it after any change to `apple_bus.sv`. It does not cover a IIgs
  (`m2sel`), the other cards answering a Z80 read, or an IRQ change colliding with the
  card's transactions.

## CardROM — [`cardrom.s`](../boards/a2n20v2-Enhanced/src/cardrom/cardrom.s) (excised)

CardROM was the A2FPGA's own **$F000–$FFFF ROM presence**, not a slotted peripheral: at power-up
it asserted the Apple **INH** line to inhibit the internal monitor ROM and hold the machine until
the FPGA was ready, releasing INH once readiness was signalled **and** the Apple fetched the
reset vector at `$FFFC`. The 6502 source and `cardrom.hex` remain under
`boards/a2n20v2-Enhanced/src/cardrom/`, but no board top instantiates the HDL any more (the
Enhanced top ties `cardrom_active_i` to 0, "CardROM excised"): the reset hold that keeps an
Apple from booting before the coprocessor has mounted its volumes is now done directly on the
reset line itself: `apple_bus` holds `/RES` until the coprocessor releases it (BL616 register
0x2E; on the a2mega the FPGA's `a2_res_out_n` through a 74LVC2G06; on the a2p25 that output has
no pin and the ESP32 drives `/RES` from its own GPIO). See [bus-interface.md](bus-interface.md) for the a2bridge power-on-reset hold.

## Reused cores

The card logic is built on established open cores (full attributions in the top-level
[README.md](../README.md) credits):

| Core | File | Used by | Upstream |
|---|---|---|---|
| F18A (TMS9918A VDP) | [`hdl/f18a/`](../hdl/f18a/) | SuperSprite | Matthew Hagerty (dnotq), Tang port by Felipe Antoniosi |
| YM2149 (AY-3-8910 PSG) | [`hdl/support/YM2149.sv`](../hdl/support/YM2149.sv) | SuperSprite, Mockingboard | MikeJ / Sorgelig (MiSTer) |
| 6522 VIA | [`hdl/support/via6522.vhd`](../hdl/support/via6522.vhd) | Mockingboard | Gideon Zweijtzer |
| 6551 UART | [`hdl/support/uart_6551.v`](../hdl/support/uart_6551.v) | Super Serial Card | Gary Becker (CoCo3_MiSTer) |
| T80 (Z80 CPU) | [`hdl/softcard/t80/`](../hdl/softcard/t80/) | Z80 SoftCard | Daniel Wallner, MikeJ, Sorgelig (version 351, as shipped in Apple-II_MiSTer) |

## Enabling cards & board differences

Each card has an `*_ENABLE` (and `*_ID`) parameter in `top.sv` whose default comes from the
board's `*_profile.vh` (`A2_FEATURE_SUPERSPRITE`, `A2_FEATURE_MOCKINGBOARD`, … see
[build_profiles.md](build_profiles.md)); on the a2mega the three classic cards are per die
(`dp_test_die_pkg`: off on the 60K, on on the 138K). Resource-limited boards drop cards: **a2n9**
omits SuperSprite (the F18A VDP doesn't fit), the **a2p25** carries only Disk II and the HDD
(logic at 97%, BSRAM 52/56). An `ENABLE=0` card is removed from the build but keeps its slot ID
reserved. Slot assignment is via [`slots.hex`](../hdl/slots/slots.hex) at build time and the
coprocessor's `slotmaker_config_if` at runtime (the Enhanced and ESP32 menus apply it before the
Apple's reset is released).

> Adding a new card (the `a2bus_if`/`slot_if` slave pattern, the data/IRQ mux, registering it in
> `slots.hex`) is covered in [bus-interface.md](bus-interface.md#adding-a-new-virtual-card).

## See also

- [bus-interface.md](bus-interface.md) — how cards attach to the bus and how to add one.
- [audio.md](audio.md) — how the Mockingboard / SuperSprite / Ensoniq audio is mixed.
- [coprocessor-interface.md](coprocessor-interface.md) — disk volume I/O and runtime slot config.
- [boards.md](boards.md#which-cards-each-board-carries) — which board carries which card.
- [README.md](../README.md) — the cards as user-facing features, and the full open-core credits.
