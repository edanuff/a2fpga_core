# ESP32 consoles: serial CLI, telnet, FTP, bitstream port

Status (2026-11-16): documents the shared a2mega/a2p25 ESP32-S3 firmware in
[`src/a2fpga_esp32/`](../src/a2fpga_esp32/). Written after a scripted
`help` / `spireg …` paste into the telnet console was read as single
keystrokes and reloaded the FPGA four times under a running game. **Read the
telnet section before sending anything to port 23.**

The firmware exposes four network/serial surfaces:

| Surface | Where | Input model | Source |
|---|---|---|---|
| Serial CLI | USB1 (ESP32's own USB-C), CDC | **line** commands after `+++` | `a2fpga_esp32.ino` |
| Telnet console | TCP port 23 | **single keystrokes**; `:` opens a line mode | `telnetd.c` |
| FTP | TCP port 21 | standard | `ftpd.c` |
| Bitstream stream | TCP port 2323 | raw `.fs` bytes from `tools/fpga_stream.py` | `fpga_stream.c` |

Find the card's IP from the OSD console log, `net` (serial CLI or telnet line mode), or the
on-screen menu.

## Telnet console (port 23): a key-driven console

Connecting prints the current OSD console log (the "tee") and then forwards
every new log line. Since 2026-11-18 the tee also carries every **ESP-IDF
error-level log line** (`idf_log_tee.c`: `E (ts) TAG: msg` → `TAG: MSG`, in
40-column pieces), so `usb_host` failures such as `HCD DWC: NO MORE HCD
CHANNELS AVAILABLE` or `ENUM: STAGE ... FAILED` are readable here; the serial
console is USB1, the host port, and is unreachable whenever a dock is attached.
The same tee feeds one hook: `EXT_PORT: [h:p] Port disabled` starts the
hub-port power-cycle retry in `usbhost.cpp` (`USB HOST: HUB h PORT p ENUM
FAILED, POWER CYCLING PORT (TRY n/3)` ... `RECOVERED` or `FAILED TO
ENUMERATE, PLUG THE STICK DIRECTLY`; a2p25 ESP32_FEATURE_PORT.md P3). **Every byte you type is a hotkey**, dispatched
immediately, no Enter needed. There is no `help` command in key mode; the
banner lists the keys:

```
keys: c=console m=menu p=pd d=census x=regs z=viddbg e=eq +/-=eqstep l=lanes
      v=replug f=flip r=retrain g=fpgareload u=fusb t=trace i=i2cscan n=dp130
      :=cmdline q=quit
```

### Read-only keys (safe at any time)

| Key | Prints |
|---|---|
| `p` | USB-C PD / DP Alt Mode status (CC orientation, HPD, SRC/DFP, mux enable) |
| `d` | Adapter lane census: pin-assignment decode of the last Discover Modes ACK |
| `x` | TUSB1046 mux register dump (the AUX snooper view) |
| `z` | **Video/DOC debug block**: FPGA regs 0x70–0x78 plus the indexed DOC window. Serviced by the main loop, so the printout follows a moment later. Output: `VIDDBG MODE/FB/OVFL/RD`, on the a2p25 `DOC TIMEOUTS … LATMAX …` and `DOC/FRAME REQ … MEMRD … LATE …`, then `VGC HSYNC … STALE …  SHADOW DROPS …`, then (a2mega, 2026-11-29) the two `SLOTCAP` lines of window 58 (line-mode `slotcap`) |
| `u` | Raw FUSB302B status snapshot |
| `t` | PD event trace |
| `i` | Responders on the DP I2C bus (mux, PD PHY, DP130) |
| `n` | SN75DP130 register dump (a2p25 only) |
| `q` | Disconnect |

### Keys that change the running board

| Key | Effect | Recovery |
|---|---|---|
| `g` | **Reconfigure the FPGA from flash.** 2–3 s dark, the Apple II loses the card mid-cycle (in practice a reset). Bench tooling only. | power-cycle to be sure of a clean state |
| `r` | HPD pulse: restarts the DP training ladder. Display drops and re-trains. | self-recovers |
| `e` | Cycle the mux DP receiver EQ preset | `v` or power-cycle restores the ladder's choice |
| `+` `-` | Step the mux EQ one of 16 settings | as above |
| `l` | Toggle the unused mux DP2/DP3 inputs on/off (thermal A/B) | press again |
| `f` | Flip the mux FLIPSEL orientation live | press again |
| `v` | Virtual replug: CC-open detach and reattach | self-recovers |
| `w` | Toggle the wedge auto-recovery watch, and print its status | press again |
| `m` | Enter **menu mode**: the on-screen MCU menu is mirrored and arrows, Enter/`a`, Esc/Backspace/`b`, `y`, `s`/Tab are injected as gamepad buttons into the running board. `c` returns to the console view. | `c` |

### Line mode (`:`)

Typing `:` opens a prompt; **only in this mode is input line-oriented.** An
empty line **or ESC** returns to key mode. **Terminate each command with a
single `\r` (or a single `\n`), never `\r\n`:** the parser executes the line
on the `\r` and then sees the `\n` as an *empty line*, which leaves line mode,
so everything after it is dispatched as hotkeys (2026-11-16, second incident:
a `spireg …\r\n` loop became `p i r e g` = PD dump, I2C scan, retrain, EQ
step, **FPGA reload**, repeated). Commands:

```
spireg <reg 0..126> [val]    read or write an FPGA OSPI register (hex ok: 0x75)
screen                       the IIgs text page as the card holds it, 24 lines
                             of ASCII between `|` bars, read out of the video
                             shadow (HyperRAM on the 1.0a5 spine cores, DDR3 on
                             the others) through the debug reader regs
                             0x34-0x3B: flat region, word = address >> 1, lanes
                             {even main, even aux, odd main, odd aux}. 40 columns
                             from the main lane; 80 columns (COL80, window 58
                             byte 23 bit 4) with the aux lane at the even screen
                             columns. Page 2 ($0800) when PAGE2 is on without
                             80STORE. Screen codes come out plain: inverse
                             ($00-$3F) and flashing ($40-$7F) as their uppercase
                             / symbol character, normal ($80-$FF) as ASCII,
                             control codes as @A-Z[\]^_, mousetext as letters.
                             The header gives reg 0x70 decoded, so a SHR or
                             hires screen is named as such (the text page is
                             dumped all the same). An agent reads what the IIgs
                             shows (Monitor output, a BASIC prompt, the launcher)
                             instead of decoding bytes; with `gs type` the bench
                             runs from the console alone (2026-11-29).
slotcap [clear|m2b0 q3|<n>]  the slot-capture instrumentation (windows 58-60,
                             cores from 2026-11-29): counters of the slot write
                             cycles in $2000-$9FFF as apple_bus / apple_memory
                             sample them, beside the accelerator's posted-write
                             count (telemetry word 2); `clear` zeroes the
                             counters first. Two lines, see the window table
                             below. Also printed by `z`.
gs | gs set <idx> <val> | gs arm|listen|off|auto|mode <0-3>|hold <ms>
   |autotrig on|off|clear|freeze|run|trig|untrig | gs trace | gs events|evclear
                             IIgs CPU-socket module (a2mega 138B only)
gs type [-p <ms>] <text>     type <text> on the IIgs as keypresses while the
                             accelerator runs the CPU (accelerator cores since
                             2026-11-29: hdl/twgs/gs_kbd_inject.sv). The text is
                             the rest of the line, spaces included. Escapes:
                             \r or \n Return, \e Esc, \t Tab, \b left arrow,
                             \f right arrow, \cX Ctrl-X, \xHH the byte HH, \\ a
                             backslash. Keys go into a 16-deep queue the core
                             takes from as the program clears the keyboard
                             strobe ($C010), so the pace is the program's own;
                             after a Return the command waits for the queue to
                             drain (the line was taken) and then -p ms (default
                             0) before the next line. Times out with the count
                             still queued when nothing reads the keyboard
                             (socket not armed, program not polling $C000).
                             The real keyboard keeps working: a read of $C000
                             with nothing queued is the socket's byte.
gs kbd [flush]               the queue's status (count, one offered to the
                             core, full); `flush` empties it first.
ble [pair|cancel|list|connect <n>|forget|radio on|off|map|raw on|off]
                             Bluetooth HID device (ble_hid.c): status, start
                             the 60 s pairing scan, list what it found, connect
                             to entry n (-1/none = strongest), drop the bond;
                             `radio off` shuts the BLE host and controller
                             down at once (saved; the host is not started at
                             the next boot either), `radio on` starts it at
                             once. The paired device is kept.
                             `map` dumps the parsed report map (fields + input
                             characteristics); `raw on` logs every input report
                             as `RX<rid> <bytes> ><bits>` (pointer reports only
                             when their decoded bits change) — the way to find
                             out what a new remote's keys send.
                             Works without the FPGA link (2026-11-19).
usb [retry on|off]           every device the USB host has enumerated on USB1
                             and, since 2026-12-07, the hardware host channel
                             table: which device/endpoint holds each of the 8
                             channels, and the shared-control-channel counters
                             (idf_hcd_dwc.c: EP0 pipes take a channel only while
                             a control transfer runs)
                             and, since 2026-12-23, `enumeration since boot`:
                             hub-port enumeration failures, port power cycles,
                             recoveries, give-ups and hung-enumeration
                             recoveries (all 0 = every device came up first try)
                             (with `retry on|off`: first set USB HUB PORT RETRY =
                             ALL PORTS (default) / PER-PORT, the SETTINGS toggle,
                             and save; also prints storage read/write failure
                             totals and the last failure's SCSI stage/CSW/sense)
usb probe <lba> [read]       storage sector test at <lba>: READ(10) of one
                             sector with its time; then, unless `read` is given
                             and only if the sector is all zeros, a WRITE(10) of
                             the same zeros and a read-back (PASS/FAIL). A failed
                             step names the SCSI stage, CSW status and sense.
                             For bisecting a stick that fails above some address
                             (2026-11-20, the 64 GB PNY). Non-zero sectors are
                             refused for writing.
                             (address, VID:PID, kind, speed, product string,
                             [in use] when this firmware claimed it); hubs and
                             unclaimed devices included. Device mode = nothing.
wifi radio [auto|on|off]     the WiFi radio (setting `wifi_mode`, also NETWORK →
                             WIFI RADIO; from 2026-12-26). `auto` (default)
                             stops the radio once a USB-Ethernet adapter has
                             had link and an address for 5 s and restarts it
                             3 s after the wire is lost; `on` is the old
                             always-on behaviour; `off` never runs it. Live,
                             saved. Over WiFi, `off` ends the telnet session.
net                          Uthernet II uplink (WiFi / USB-Ethernet), the
                             adapter status line (mode, MAC, link, wired IP,
                             frame counters) and a diagnostic block: the
                             configuration in use and what the others offer,
                             endpoints, bulk IN transfers / bytes / overflows,
                             and for NCM the NTB parameters and the blocks that
                             yielded no datagram. The serial CLI's `net`,
                             reachable while USB1 is the host port (2026-12-20).
crash                        the last firmware panic, from the core dump the IDF
                             keeps in flash: task, PC, cause, backtrace, a0-a7
                             and the start of the crashing image's ELF SHA-256.
                             Decode with `xtensa-esp32s3-elf-addr2line -pfiaC -e
                             build/a2fpga_esp32.ino.elf <addrs>` (keep the .elf of
                             every image you flash). Cause 65 in
                             vTaskSwitchContext = a task stack overflow, the
                             named task's (2026-12-07).
tasks                        every task's smallest free stack so far, in bytes.
                             `ipc0`/`ipc1` read 80-88: their 1 KB stacks are fixed
                             by the precompiled Arduino libs (2026-12-07).
meminfo                      internal and PSRAM heap: free, largest block,
                             minimum ever (internal). The BLE host costs ~79 KB
                             internal; watch this after plugging things in.
```

Anything else in key mode is dispatched as hotkeys: a pasted `spireg 0x75`
is **s p i r e g** = select, PD status, I2C scan, retrain, EQ cycle, **FPGA
reload**. The only safe way to script the console is to send `:` first and
one command per line, or to use the serial CLI instead.

### Scripting from a shell

```bash
# read-only: DOC/video counters, then disconnect
(printf 'z'; sleep 3; printf 'q') | nc -w 5 192.168.x.y 23
```

```bash
# line mode: one register read, ESC back to keys, disconnect. Single \r per command.
(printf ':'; sleep 1; printf 'spireg 0x75\r'; sleep 1; printf '\033'; sleep 1; printf 'q') | nc -w 8 192.168.x.y 23
```

```bash
# several commands: stay in line mode the whole time, leave with ESC
(printf ':'; sleep 1; for i in 0 1 2; do printf 'spireg 0x7E %d\r' $i; sleep 0.5; printf 'spireg 0x7E\r'; sleep 0.5; done; printf '\033'; sleep 1; printf 'q') | nc -w 20 192.168.x.y 23
```

Never pipe a file or a multi-line heredoc into port 23 without the leading `:`,
and never use `\r\n` line endings (`printf`, not `echo`; no heredocs, whose
lines end in `\n` after a `\r` would).

## Serial CLI (USB1, `+++`)

The ESP32's own USB-C port enumerates as a CDC serial device. By default it
forwards the FPGA's serial stream; type `+++` to enter the CLI and `exit` to
leave it. Line commands, from `help`:

| Command | Purpose |
|---|---|
| `status` | system status |
| `spiinit`, `spitest` | bring up the OSPI link, loopback test |
| `spireg <reg> [val]` | read or write FPGA register 0..126 |
| `viddbg` | the same 0x70–0x77 debug block as telnet `z` |
| `spir <space> <addr> <len> [inc]`, `spiw <space> <addr> <inc> <b0> …` | raw OSPI space read/write |
| `meminfo`, `pins` | ESP32 heap, pin map |
| `wifi [<ssid> [psk]]`, `wifi radio [auto\|on\|off]`, `net` | WiFi credentials in NVS; `wifi radio` as in the telnet line mode; `net` = Uthernet uplink (WiFi / USB-Ethernet), adapter state and diagnostics, IP status (also in the telnet line mode) |
| `ble [pair\|cancel\|list\|connect <n>\|forget\|radio on\|off\|map\|raw on\|off]` | Bluetooth HID remote/keyboard/gamepad: status, pairing scan, candidates, connect, forget, radio on/off; `map` = parsed report map, `raw on` = log every input report with its decoded bits (2026-11-19) |
| `usb` | enumerated USB devices on USB1 (host mode only; in device mode the Mac is on that port, so there is nothing to list) |
| `pd`, `i2cscan` | PD status, DP I2C scan (PD boards) |
| `dp130 r <reg> [n] \| w <reg> <val> \| probe` | SN75DP130 registers (a2p25) |
| `a2reset` | pulse the Apple II /RES line 200 ms (boards with the reset pin) |
| `reconfig` | pulse FPGA RECONFIG_N: reload from flash (a2p25, rev 225) |
| `fwupdate [<file>\|go\|cancel]` | ESP32 self-update from a `.bin` on the volume (a2p25) |
| `restart` | reboot the ESP32 (asserts Apple II /RES while down) |

## FTP (port 21) and the bitstream port (2323)

- FTP: disk images and `wifi.txt` go to the ESP32's filesystem (a2mega) or
  the mounted USB stick (a2p25 with USB host). Any USER/PASS is accepted (LAN threat
  model).
- Port 2323: `tools/fpga_stream.py <ip> <image.bin>` writes a Gowin `.bin`
  into the FPGA's **config flash** through the ESP32's SPI-over-JTAG driver
  (erase, write, page verify, then FPGA reload and ESP32 restart; ~100 s for
  the a2p25's 0.9 MB image). The image **persists** across power cycles: a
  power-cycle after a stream boots the streamed image, not the previous one.
  The Mac's USB JTAG must be detached while streaming. Full notes:
  [bringup_1_0a3_log.md](bringup_1_0a3_log.md).
- Port 2323 also takes the **ESP32 firmware itself** (2026-12-23):
  `tools/mcu_stream.py <ip> <a2fpga_esp32.ino.bin>` sends a `MCU <size>`
  header and the image; the card writes it to its other OTA slot, validates
  it (image magic, ESP32-S3 chip id, checksum/hash), switches the boot slot
  and restarts, about 8 s. No stick and no menu, so it also works when the
  USB host is broken. A failed or cut stream leaves the running firmware in
  charge. The card cannot tell board revisions apart: build with the right
  `BOARD_REV`. Firmware older than this answers `ERR BAD HEADER`; it has to
  be updated once through the FIRMWARE menu (or USB).

## What the registers can and cannot show (a2p25, 2026-11-16)

Readable over `z` / `viddbg`: video mode, FB flags, shadow drops, VGC
hsync misses and stale swaps, DOC fetch timeouts, DOC max fetch latency,
and the per-frame DOC request / memory-read / late counts.

The indexed debug window (select register 0x5F, data register 0x4F) holds
the DOC telemetry; `z` reads it for you, or by hand in `:` mode:

| Index | Value |
|---|---|
| 40, 41 | DOC wavetable requests last frame, lo/hi |
| 42, 43 | DOC memory reads (cache misses) last frame, lo/hi |
| 44, 45 | DOC fetches past the slot deadline last frame, lo/hi |
| 46 | **GLU sound-RAM write-queue drops**, sticky. Nonzero = wavetable bytes lost on the way into memory: the DOC then plays wrong-but-plausible samples (distortion, pops) with every DOC-side counter clean |
| 47 | DOC fetch requests dropped, FIFO full, sticky. Design invariant: 0 |
| 48, 49 | **Audio CDC: mixed captures** on the raw sample path, any pixel-clock cycle, lo/hi, saturating. A clean sample lasts 18.5 ns and is captured ≥ 2 times by the 148.5 MHz pixel clock; a captured word that lasts one cycle is a mix of old and new bits |
| 50, 51 | Audio CDC: mixed captures that landed on the 48 kHz strobe = **pops the raw path produced** (or would have, with the mailbox path selected), lo/hi |
| 52, 53 | Audio CDC: consumed samples whose step vs the previous sample exceeded 2048 on L or R, on the path actually feeding the DP (symptom counter), lo/hi |
| 54 | Audio CDC: largest consumed step, high byte |
| 55 | Audio control read-back: bit 0 = mailbox path selected (a2p25 from the 2026-11-18 filter build: mailbox always, bit 0 read back but ignored, 48-51 read 0), bit 1 = counters held clear, bits 3:2 = Mockingboard gain select (shift 3 + value; power-up 2 = << 5). **Writing** this index sets the control byte (see below) |
| 56, 57 | **Keyboard injection** (a2mega accelerator cores from 2026-11-29): both read `{full, offered, 0, count[4:0]}` of the 16-deep key queue; **writing 56 pushes a key** (7-bit code, bit 7 is set on the way to the core), **writing 0x80 to 57 flushes** the queue. `gs type` / `gs kbd` drive these |
| 58, 59, 60 | **Slot-capture instrumentation** (a2mega cores from 2026-11-29 night, `apple_bus.sv` / `apple_memory.sv` / `bus/slot_capture_check.sv`; **built only with `A2MEGA_SLOTCAP`** (from 2026-12-05: the `_rb` instrument core's defines file) — in every other core bytes 21-27 (text switches, read eye) are live and the rest read zero, the instrument's ~2,600 LUT / 1,600 REG having cost the benchmax FAR_BRAM core its timing): an 83-byte sub-window (139 before the 2026-12-03 cut). **Write 58 = byte index 0-127 (bit 7 = clear the counters and captures) or 59 = any index; read 58 = the byte, read 59 = the index.** 24-bit counters, little-endian, read byte by byte (a counting one tears: read on a quiet machine). 0-2 `SEL` writes $2000-$9FFF with M2SEL at the address sample; 3-5 `E1` of those, M2B0 or aux; 6-8 `PUSH` of those, into the shadow FIFO (E1 − PUSH = FIFO-full drops, reg 0x74); 9-11 `NOSEL` /M2SEL high at the address sample; 12-14 `LATE` of NOSEL, /M2SEL low at the data sample; 15-17 `NOSEL_B1` of NOSEL, M2B0 = 1 (a count only: M2B0 is a Mega-II-cycle pulse, not selective); 18-20 `NOE1_HI` M2SEL writes in $6000-$9FFF not E1 — apple_memory drops them, so a bank-01 write whose M2B0 read 0 lands here and leaves E1 untouched (the dashes' shape); 21 text switches `{0, 0, ALTCHAR, COL80, STORE80, PAGE2, MIXED, TEXT}` (for `screen`); 22-27 the HyperRAM read eye (`{init_done, cal_ok, 0, rd_arrival[4:0]}`, `cal_tap`, `cal_map[31:0]`; a narrow map or a tap at its edge rejects a build before any screen is looked at); 28-30 `RW_LATE` (a write latched as a read: R/W high at the address sample, low at the data sample — in no other counter); 31-33 `ADDR_MOVED` (address pins at the data sample ≠ the latched address); **34-54 the scoreboard** (`slot_capture_check.sv`, 2026-12-03, Ed's idea: both ends are in the FPGA, so for every socket write the card knows what the slot must show): every posted bank-00/01 write and every direct E0/E1 write (text page or $2000-$9FFF) is queued at its PHI2 fall, and the first slot WRITE cycle carrying its address — as apple_bus sampled it — is classified from the samples alone: `SEEN_OK` 34-36; `M2SEL_EARLY` 40-42 (cores from 2026-12-05 12:00; `M2SEL_LATE` before): a write cycle with the address but /M2SEL high at the address sample - the socket's address through the FPI's always-on slow-bus buffers ahead of the Mega II cycle, not the write's cycle; counted and the entry KEPT for its selected cycle (before 12-05 such a sighting was scored M2SEL_MISSED and dropped the entry: the ~8 % 'missed' of 12-04/05 that the clean desktop contradicted); `M2SEL_MISSED` 37-39: sighted unselected and then never with /M2SEL low - a true miss, popped by the next write's cycle or the 8 µs timeout, its record carrying the bus cycle like NOT_SEEN's; `M2B0_WRONG` 43-45 (the latched M2B0 is not the bank bit: a bank-01 write read as E0 is dropped — the dashes' shape); `DATA_WRONG` 46-48 (the data pins at the data sample are not the posted byte); `NOT_SEEN` 49-51 (no write cycle with the address: the next write's cycle or 8 µs pops it); `ECHO` 52-54 (idle slow cycles repeating the last scored address with /M2SEL high — the Mega II bus idling, not a fault); 55 the queue level; 56-57 the stamp (PH1 rises, 16-bit) of the first SEEN_OK after a clear; 58 fault records held; 59-66 SEEN_OK by the predecessor socket cycle's class (park read, sync read, sync write, posted write; 16 bits each); **67-82 the first 2 faults** after a clear, 8 bytes each: addr lo, hi, posted data, flags `{valid, class[2:0] (1 M2SEL_MISSED, 2 M2B0_WRONG, 3 DATA_WRONG, 4 NOT_SEEN), e1, prev class[1:0], prev bank0}`, stamp lo, hi, the sampled data, the samples `{/M2SEL@addr, /M2SEL@data, M2B0@latch, M2B0@data, 0000}` (the raw-pin timeline rows and records 3-4 were cut on 2026-12-03 for placement room). Cores from 2026-12-04 22:00: a `NOT_SEEN` record has no cycle of its own, so it carries instead the FIRST slot cycle (read or write) the bus reported after the write was queued - its address in the stamp bytes, its data, its samples, byte 7 bit 1 = it was a write, bit 0 = such a cycle was seen (Ed's question: was the socket driving the address/R/W too late for the FPI's latch? then the bus shows a READ at our address, or a read at the previous cycle's address). **Window 60 (RW) = the M2B0 sample point** (bit 7 mode, bits 5:0 count; bit 6 = 1 lets the fault records take any write, default 0 = posted writes only, cores from 2026-12-04 21:30; bit 5 = 1 = records take NOT_SEEN / M2SEL_MISSED faults only, `slotcap rec posted|any|notseen|anyns`): 0 (power-up) = the raw pin at the Q3 fall in PH1 as always; `0x80 | n` = the 2FF-synchronised pin latched n clk_logic into PH1 (~n × 18.5 ns of raw time). `slotcap [clear]` prints the block (`z` too), `slotcap m2b0 q3|<n>` sets the sample point live — with `gs set 2 <n>` (the socket issue delay: 1 + n sequencer clocks after the fall; powers up at 0 since 2026-12-05 = one clock earlier than every build before 2026-12-04, the dashes' fix; 1 = the old issue point) that is the two-axis sweep whose score is the two BANK_MISMATCH counts. Bench: `boards/a2mega/hdl/bus/sim/run_slotcap_sim.sh` (synthetic slot cycles with /M2SEL, M2B0, R/W, data and address placed anywhere, the check's socket side driven by the bench: 21 cases, incl. the sample before / centre / on a ridge / after the pulse in count mode). |
| 61 | **Z80 SoftCard interrupt switches** (cores built with the card, CAP0 bit 5; RW): bit 0 = S1-4 (`/IRQ` to the Z80's `/INT`), bit 1 = S1-3 (`/NMI`). Bits 7:4 = {override, read-data tap} (diagnostic; acts only in an a2p25 core built with `A2_INSTR_Z80_TRACE`, and the firmware's own writes clear it). 0 at power-up, not cleared by the Apple II's reset; reads 0 and ignores writes in a core without the card. The firmware writes the saved `z80_switches` at boot and from SLOT ASSIGNMENTS |

```
: spireg 0x5F 46
: spireg 0x4F
```

Indices 46 and 47 exist from the 2026-11-16 build onward (cores before it
return 0 there); 48–55 from the audio-CDC instrument build of the same day.

**Audio CDC control (a2p25; a2mega once its top is rebuilt from 2026-11-16 source): a WRITE to window index 55.** Bit 0 = 1 feeds
the DP with the request/acknowledge mailbox word instead of the raw
double-flop word; bit 1 = 1 holds counters 48–54 at zero (pulse it to clear).
**Power-up value is 0x09 (mailbox, Mockingboard gain 2 = << 5) from the 2026-11-17 mixer build (0x01 on the 11-16 build);** bits 3:2 pick the Mockingboard level live: write 0x01 / 0x05 / 0x09 / 0x0D for << 3 / << 4 / << 5 / << 6 (keep bit 0 set). **From the 2026-11-18 firmware the ESP32 owns this byte:** SETTINGS → MOCKINGBOARD VOLUME (LOW/MEDIUM/HIGH/MAX = << 3..6, default MAX = << 6 after the ear pick) is written at boot with the slot map and live on change (`audio_ctl.c`), so a hand write here lasts until the next ESP32 boot; a telnet `g` reload without an ESP32 restart leaves the core at its power-up << 5 until then. the
instrument build of the same morning powered up on the raw path (0x00). Write 0
only to reproduce the pops for measurement.
Live, no reload. Not a scratch register: `w5100.c` rewrites scratch1–4
(regs 0x0C–0x0F) with bridge telemetry on every poll, which silently undid the
first version of this switch (2026-11-16).

```
: spireg 0x5F 55
: spireg 0x4F 1      mailbox path on, counters running
: spireg 0x4F 3      ... and clear the counters
: spireg 0x4F 1      release the clear
: spireg 0x4F 0      raw path (the pre-2026-11-16 behaviour; pops)
: spireg 0x4F        readback = {clear, sel_safe} as the module sees them
``` Until then they only fed the on-screen `DebugOverlay`, which
`A2_INSTR_DEBUG_OVERLAY` compiles out on the a2p25.

## Related

- [ESP32_ENHANCED_PORT.md](ESP32_ENHANCED_PORT.md): the OSPI register map
  the `spireg` numbers refer to.
- [ESP32_OSPI_DESIGN.md](ESP32_OSPI_DESIGN.md): the link itself.
- [../../a2p25/docs/ESP32_FW_A2P25.md](../../a2p25/docs/ESP32_FW_A2P25.md):
  building and flashing the firmware for the a2p25.
- [jtag_flash_reliability.md](jtag_flash_reliability.md): why `g` and
  `reconfig` are bench tools, not features.
