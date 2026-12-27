# a2mega ESP32 Co-Processor — Enhanced Feature-Set Port

> Status (2026-10-25): the port is live on both ESP32 boards (a2mega 1.0a3, a2p25 displayport1; verified on the IIgs); the firmware is `boards/a2mega/src/a2fpga_esp32/`. The register table in this document predates the 2026-10-22 merge, which remapped the DOC telemetry to window registers 40–45 and moved CORE_BUILD from 0x3F to 0x7E; `a2fpga_regs.h` in the firmware tree is the authoritative map until this table is re-synced. The hardware-differences table was updated for board 1.0a3 on 2026-10-25. 2026-11-30: on the PSRAM-spine cores (1.0a5) the menu/console text goes through the Apple II text renderer as its video bank 1, read from the OSD block RAM; the overlay renderer stays on the DDR3 cores and the a2p25 (section "OSD menu rendering"; simulated and built, not yet seen on a board).

Port of the a2n20v2-Enhanced BL616 feature set (on-screen menu, disk-image
serving, slot reconfiguration, Apple II reset hold, Uthernet II networking,
FPGA self-update) to the a2mega's ESP32-S3, continuing the `a2mega-usb-host`
branch work (FPGA-fabric `usb_hid_host` core).

## Hardware differences vs a2n20v2-Enhanced

| Function          | Enhanced (BL616)                   | a2mega (ESP32-S3-MINI-1-N8)                     |
|-------------------|------------------------------------|--------------------------------------------------|
| MCU↔FPGA link     | 4-wire SPI Mode 1, ~20 MHz         | Octal SPI (8-bit parallel), sync-pattern framing |
| Gamepad / HID     | BL616 USB host (XInput)            | **ESP32-S3 USB host** on the board's USB-C port (feature port item P2; the ESP32 writes the pad/key regs 0x16–0x1B) |
| Storage           | USB MSC stick (SD fallback tunnel) | **LittleFS on the ESP32 flash** (images by FTP) and USB mass storage on the ESP32's USB port; no SD card on this board |
| Networking        | USB Ethernet (CDC-ECM/RTL8152)     | **WiFi STA** (raw-frame bridge with MAC NAT) **or a CDC-ECM/NCM USB-Ethernet adapter on USB1** (`usbeth.c`, 2026-11-17; the wire wins when it has carrier; from 2026-12-26 the WiFi radio is stopped while the wire has link and an address, setting `wifi_mode` AUTO/ON/OFF) |
| Track/block buffers | SDRAM windows (0x200000/0x204000) | **BSRAM** buffers inside the OSPI connector spaces |
| Menu/console text | SDRAM OSD text page (0x020800), shown by the Apple II renderer through video bank 1 | OSD text RAM (SPACE 1, 2 KB block RAM), written by the ESP32 in the same Apple text page 1 layout as the Enhanced's SDRAM page. **PSRAM-spine cores (1.0a5):** shown by the same Apple II renderer as its video bank 1 (the bank-1 fetches read the block RAM, not the PSRAM). **DDR3 cores (1.0a3, 1.0a2x) and a2p25:** painted over the scan-out by a pixel-domain overlay renderer |
| FPGA self-update  | Bit-banged JTAG→W25Q64, GW2AR      | ESP32 JTAG pins (IO40/41/42/45) → GW5AT SPI flash (chip specifics TBV on hardware) |
| MCU self-update   | Staged flash install               | Arduino OTA partition or UF2/USB-CDC reflash (ESP32 is reflashable over its own USB-C) |

The Apple II-facing HDL (DiskII, HDD, Uthernet2, slotmaker) is shared and
unchanged; only the co-processor connector and buffer backing differ.

## Register map — esp32_ospi_connector additions

Existing a2mega layout is kept (device ID 0x00-0x07, video 0x10-0x15, slots
0x30-0x33, volumes 0x40-0x5F, GPU 0x60-0x6F). New registers:

| Addr | Name | R/W | Description |
|------|------|-----|-------------|
| 0x07 | STATUS | R | [0]=ready(1) [1]=DDR3 calib done [2]=A2 RESET_N [3]=vol rd/wr pending [4]=HDD rd/wr pending [5]=W5100 doorbell pending [6]=pad report seen. First STATUS read latches `mcu_ready` (used by reset-hold policy). |
| 0x08-0x0B | SYSTIME | R | Free-running 32-bit cycle counter, LE |
| 0x0C-0x0F | SCRATCH1-4 | R/W | With SCRATCH0 (0x06): 40-bit scratch for DebugOverlay use |
| 0x16 | PAD_STATUS | R | [1:0]=last HID type (0 none/1 kbd/2 mouse/3 pad) [2]=connerr [7:4]=report counter |
| 0x17 | PAD_BTNS0 | R | [0]=U [1]=D [2]=L [3]=R [4]=A [5]=B [6]=X [7]=Y |
| 0x18 | PAD_BTNS1 | R | [0]=SELECT [1]=START [7:4]=extra[3:0] |
| 0x19 | KEY_MOD | R | HID keyboard modifiers |
| 0x1A | KEY_0 | R | First HID keycode |
| 0x1B | KEY_1 | R | Second HID keycode |
| 0x26 | HDD0 REQ / CTL | R/W | Read: {wr,rd} pending; with CAP0 bit 3 (`HDD_UNITS = 4`) [2]=the request is for unit 2 (unit 3 on HDD1); with CAP0 bit 4 (`HDD_ACK_TAG`) [5:3]=the request's number. Write: [2]=readonly [1]=mounted [0]=ready. Unit 0 only, write [7]=hide SmartPort (`$Cn07` = `$3C`) |
| 0x27 | HDD0 LBA_L / SIZE_L | R/W | Read: requested block LBA[7:0]. Write: volume size[7:0] (blocks) |
| 0x28 | HDD0 LBA_H / SIZE_H | R/W | Read: LBA[15:8]. Write: size[15:8] |
| 0x29 | HDD0 ACK / LBA_X / SIZE_X | R/W | Write: strobe, request served. With CAP0 bit 2 (`HDD_WIDE`, a2mega SmartPort card): read = LBA[23:16]; a write with [7]=1 loads size[22:16] from [6:0] and does not acknowledge. With CAP0 bit 3: a write with [7]=0 [6]=1 sets the bank from [0] (1 = CTL and SIZE writes on both channels land in units 2 and 3) and does not acknowledge; a plain ACK acknowledges whichever unit of the channel is asking. With CAP0 bit 4: a write with [7:6]=0 [5]=1 acknowledges only if [4:2] is the pending request's number |
| 0x2A-0x2D | HDD1 * | R/W | Same layout as unit 0 |
| 0x2E | A2_RST_RELEASE | R/W | Write 1: release Apple II from power-on reset hold |
| 0x3C | DBG_DP_RATE | R | Raw DPCD 0x001 MAX_LINK_RATE from the sink's caps read (0x06=RBR 0x0A=HBR 0x14=HBR2 0x1E=HBR3; 0x00 = no DPCD read this HPD session). Adapter-census second gate (telnet 'd'). |
| 0x3D | DBG_DP_LANES | R | Raw DPCD 0x002: [3:0]=MAX_LANE_COUNT, [7]=enhanced framing. Clears with 0x3C on HPD-presence loss. |
| 0x3E | DBG_DP_STATUS | R | [0]=link_established [1]=video_live [2]=wedge_suspect |
| 0x3F | DBG_DP_SERDES | R | SERDES bring-up status {fifo_afull, fifo_full, pll_lock, lane_ready[1:0], ~pcs_tx_rst, tx_running[1:0]} |
| 0x7A | U2_CMD_DOORBELL | R/W | W5100 per-socket Sn_CR pending; write-1-to-clear |

Same addresses as the Enhanced BL616 map for the HDD compact bank (0x26-0x2D),
reset release (0x2E) and doorbell (0x7A), so the firmware port keeps those
constants.

Behavioral fix: VOL0/1 ACK (0x4E/0x5E) becomes a **write-strobe** (one-cycle
pulse), matching `drive_ii`'s ack handshake, instead of the previous level
register.

## Memory spaces (XFER reg 0x7F)

| Space | Contents | Size | Backing |
|-------|----------|------|---------|
| 0 | Test memory | 64B | FFs (kept off BSRAM — the device is near its BSRAM limit) |
| 1 | OSD text page — Apple II text page 1: byte `{A, aux}` for Apple address `$0400 + A`, main byte even, aux byte odd | 2KB | one BSRAM (2048 × 8), write-only from the ESP32; its read port feeds `osd_text_bank_mux` (video-bank cores) or `osd_text_overlay` |
| 2 | Unimplemented (reads return 0xFF) | — | — |
| 3 | W5100 address space (0x0000-0x7FFF) | 32KB | Uthernet2 card port B |
| 4 | Disk II track buffers; addr[13]=drive, 8KB window each (track = 0x1A00 bytes used) | 16KB | 4 byte-lane BSRAMs: byte port (ESP32) + 32-bit byte-enable port (DiskII) |
| 5 | HDD block buffers; addr[9]=unit, 512B each. ESP32 writes must be sequential + 4-byte aligned (word-packing accumulator) | 1KB | one 32-bit BSRAM (the HDD card port is pure 32-bit) |

Track/HDD serving protocol is identical to Enhanced (poll VOL/HDD request
regs → XFER the data → ACK strobe), only the space/window differs (SPACE 4/5
at offset 0 instead of SDRAM SPACE 1 absolute addresses).

## OSD menu rendering

The a2fpga OSD is the **video-bank mechanism**: `video_control_if.enable` (reg
0x10) makes the shared Apple II renderer fetch its text from video bank 1 with
forced modes, so the MCU's text gets everything the renderer does (colours, 40 or
80 columns, inverse and flash). On the Enhanced board bank 1 is a second text page
in the SDRAM shadow, written by the BL616. The ESP32's side of the contract is the
same on every a2mega core and never forks:

- the ESP32 writes Apple II screen codes into SPACE 1 in Apple II text page 1
  layout: byte address `{A, aux}` for Apple address `$0400 + A`, `A = (y&7)*$80 +
  (y>>3)*$28 + x`, i.e. the main byte of each character at the even address and
  the aux byte (the extra column of 80-column text: screen column `2x` = aux,
  `2x+1` = main) at the odd one. This is the Enhanced's SDRAM text page
  (`0x020800 + 0x50*(y>>3) + ((y&7)<<8) + (x<<1)`) without its base, and the
  layout the PicoSoC used: the MCU writes Apple addresses, the gateware does no
  placement. `fpga_screen.c` keeps a 2 KB mirror and writes whole pages or row
  runs that carry the aux bytes between;
- reg 0x10 VIDEO_ENABLE takes the screen (0 = Apple II, 1 = menu/console);
- regs 0x11–0x15 hold the forced modes. Their reset values are the menu's (TEXT,
  AN3, 40 columns, page 1, text colour 15, background and border 2, SHR and mono
  off) and today's firmware leaves them alone. COL80 (reg 0x11 bit 6) shows the
  aux half.

Which gateware shows the page depends on the core.

### PSRAM-spine cores (a2mega 1.0a5, `a2mega_138B_1_0a5_psram*.gprj`): video bank

- The ESP32's `video_control_if` drives `apple_video_gen` and `vgc_gen`. With
  enable set the renderer latches bank 1 and the forced modes at vsync, the VGC
  stops, and the framebuffer source mux and the border follow the override
  (`top.sv`, as `boards/a2n20v2-Enhanced/hdl/top.sv` does).
- **Bank 1 is the OSD block RAM, not the PSRAM.** The connector's SPACE 1 RAM
  holds the page as the ESP32 wrote it. `osd_text_bank_mux.sv` sits between the renderer and
  `apple_memory`: a bank-1 fetch is four byte reads of that RAM, returned in the
  shadow's lane order `{aux A+1, main A+1, aux A, main A}` (6 clk, against 20 or
  more for a shadow fetch); a bank-0 fetch goes to `apple_memory` unchanged, which
  therefore only ever sees bank 0.
- The RAM is kept **byte-wide**, 2048 × 8 = one SDPB x8 block. A 512 × 32
  organisation would read a word at once, but the `Convert_SDP32_36_to_SDP16_18`
  option (on in every a2fpga project, see `docs/gotchas.md` and
  `boards/a2p25/docs/RESOURCE_AUDIT.md` §7.7–7.10) splits every x32/x36 SDP
  primitive into two blocks. Verified in the netlist: one SDPB, both ports x8.
- The ESP32 never touches the PSRAM: no arbiter port, no back-pressure question
  (a page repaint is 2 KB at one byte per SCLK with no flow control in the
  XFER protocol, faster than single-word PSRAM writes), and no effect on the
  shadow write FIFO.
- Bank 1 holds text page 1 only; PAGE2, hires or mixed modes forced on bank 1
  read the same page.

Benches (`boards/a2mega/hdl/esp32/sim/run_osd_text_bank_sim.sh`): `bank` runs
the connector's RAM, `osd_text_bank_mux`, `apple_memory`, `hyperram_ports` and
`apple_video_gen` over a behavioural memory with framebuffer and DOC load. The
renderer's words and every pixel of a frame match the page in 40 and 80 columns
and in forced colours, with the takeover off (the Apple's text) and on, over SHR
too; no shadow read is issued during a bank-1 frame; 30 000 slot writes at 1 MHz
with the ESP32 repainting the page back to back leave the shadow FIFO at a peak
of 1 of 16 and reg 0x74 at 0, as without the ESP32. `overlay` renders the same
page through `osd_text_overlay` (exact glyph match, aux bytes filled with
garbage). The firmware's writer has a host test,
`src/a2fpga_esp32/tests/host/test_fpga_screen.c`.

What the video-bank path needs that the overlay did not:
1. the framebuffer, hence a working PSRAM (the overlay painted after it).
2. Apple II bus clocks (the scan timer). Card on USB power with the Apple off:
   no menu on the monitor; the telnet mirror and the DebugOverlay still work.
3. the Apple II out of reset. `scan_timer`, `apple_video_gen` and the
   `apple_memory` read side reset on `system_reset_n`, which includes the card's
   own power-on reset hold, so **the boot console is dark during the hold** and
   shows its lines at release. Lifting that needs a video reset that ignores the
   card's own hold (two shared modules); open.
4. Colours are the Enhanced contract (white on dark blue with a dark blue
   border); the overlay was white on black. Regs 0x12–0x14 change them.

`` `define A2MEGA_OSD_OVERLAY `` in a spine core's defines file builds the
overlay below instead (bring-up fallback for a board whose bus timing is not
up). It replaces the video-bank path; the two are never both in a core.

### DDR3 cores (a2mega 1.0a3 / 1.0a2x) and a2p25: pixel-domain overlay

- `osd_text_overlay.sv` (clk_pixel, modeled on DebugOverlay) renders the 40×24
  page (the main bytes of the same Apple layout) over the framebuffer output using
  its own copy of the Apple video ROM (`video.hex`), at the Apple display's scale
  and rectangle.
- Reg 0x10 VIDEO_ENABLE gates the overlay; regs 0x11–0x15 and the aux half have
  no effect. Inverse/flash screen codes behave as on a real Apple II.
- Visible whatever the Apple II or the memory is doing. Costs a second font ROM
  (one block RAM) and a clk_pixel path from the text RAM into it that does not
  close on the 60K (`BRINGUP_1_0A5_PLAN.md`).

Moving those cores to the video bank is the same few edits in each top (the
mux, the control interface, the framebuffer-source and border overrides); not
done.

**Firmware and gateware go together.** Every core built from 2026-11-30 on
expects the Apple layout, cores from before expect the old linear `y*40+x`
layout, and the firmware writes one or the other. A mismatched pair shows the
menu scrambled. Update the ESP32 firmware with the core on every board (1.0a5,
1.0a3, 1.0a2x, a2p25).

### Decision record, 2026-11-30

The 2026-07-04 port (db231cbd) added the overlay renderer because the shadow sat
behind the DDR3 arbiter and "needs no DDR3 arbiter changes". That was a departure
from the a2fpga OSD architecture: a second text renderer and a second font ROM,
and the renderer's features (colours, 80 columns) lost to the MCU text. Options
weighed (Ed, 2026-11-30): leave the overlay; the hybrid, OSD text in its own
block RAM read through the renderer; or the ESP32 writing the PSRAM shadow
directly, as the PicoSoC and the Enhanced do (one memory for OSD and Apple
displays, and the way to ESP32-owned DHR/SHR screens later). Chosen for now: the
hybrid with a read mux. A first version copied the block RAM into the PSRAM
shadow for back-pressure reasons; the mux reads it directly instead, so the ESP32
never reaches the arbiter. A second version kept the firmware's linear `y*40+x`
contract and placed the characters in gateware; the page is now written in Apple
layout by the ESP32, as originally intended, which removed that logic. The direct-to-PSRAM path stays the option for graphics
banks (it needs an accumulator + FIFO port with a drained flag the firmware polls,
and bank bits in `apple_memory`'s unified region). The overlay source is kept,
out of the spine builds, behind `A2MEGA_OSD_OVERLAY`.

## Reset hold

`a2bus_control_if.reset_hold` policy ported verbatim from
`bl616_spi_connector` (release on reg 0x2E write, ~3 s no-MCU fallback, 15 s
backstop). Top-level drives `a2_res_out_n = reset_hold` — the board routes
FPGA_RES_OUT through an inverting open-drain gate (74LVC2G06, sch p.2), so
logic 1 pulls the Apple II RESET line low.

## Gamepad path

`usb_hid_host` outputs (clk_usb, 60 MHz) are latched on `full_report` and
double-flop synchronized into clk_logic, exposed at regs 0x16-0x1B. The ESP32
polls PAD_STATUS ~50 Hz for menu navigation (SELECT toggles Apple⇄menu, same
button semantics as the Enhanced menu). Keyboard keycodes are exposed for
future use (e.g. Bluetooth keyboards can come in via the ESP32 side later).

## Networking

The FPGA side ports the Enhanced `Uthernet2` (W5100 MACRAW, card ID 5)
unchanged; SPACE 3 + doorbell 0x7A are the same contract. The ESP32 firmware
bridges MACRAW frames to WiFi STA using raw L2 TX
(`esp_wifi_internal_tx`) + promiscuous/std RX callback with **MAC NAT**:
egress frames are rewritten to the ESP32's MAC (ARP sender-MAC and DHCP
chaddr/broadcast-flag fixups included), ingress unicast is rewritten back to
the Apple II's SHAR. This is required because 802.11 STA links only pass the
station's own MAC.

### USB-Ethernet uplink (2026-11-17; RTL8152B running on the a2p25 2026-11-18; RTL8153 and AX88179B on the a2mega 2026-12-20)

Adapters with a hardware result (all on the ECM path; ESP32 side = wired DHCP
address answering ping, telnet and FTP from the LAN):

| Adapter | USB ID | Mode used | Card | ESP32 side | Apple II side |
|---|---|---|---|---|---|
| Realtek RTL8152B | 0BDA:8152 | ECM, configuration 2 | a2p25 | works (2026-11-18) | works (IP65 DATE65, 2026-11-18) |
| Realtek RTL8153 (Anker hub) | 0BDA:8153 | ECM, configuration 2 | a2mega 1.0a5 board #2 | works (2026-12-20) | not exercised |
| ASIX AX88179B (Ugreen hub) | 0B95:1790 | ECM, configuration 3 | a2mega 1.0a5 board #2 | works (2026-12-20) | not exercised |

**NCM does not work yet (2026-12-20).** The AX88179B offers NCM on
configuration 2 and ECM on configuration 3. The firmware of 12-16 took the
first match, NCM: the adapter attached (`USB ETH: 0B95:1790 NCM CFG 2`), both
bulk pipes opened, the link was assumed up, and DHCP never completed (`USB
ETH: IP LOST` 120 s later with no address in between; reproduced on two
boots, WiFi connected throughout). The same card, hub, stick and HID remote
on ECM configuration 3 got an address at once, so the fault is in the NCM
path, cause not found: that run predates the receive counters below, so it
is not known whether transmit or receive failed. Since 12-20
`usbeth_attach_alt()` surveys configurations 2-4 and **prefers ECM**, using
NCM only when no configuration offers ECM; an NCM-only adapter is expected
to fail until this is diagnosed. NCM remains covered by the host unit tests
only.

The 12-20 AX88179B run had hub + HID remote + stick + adapter on one hub at
7 of 8 host channels (EP0 pipes share a channel since 2026-12-07), so the
"stick + Ethernet + a HID dongle do not fit" limit below no longer held on
that build.

`net` (serial CLI, and the telnet line mode since 12-20) prints the uplink,
the adapter status line with frame counters, and a diagnostic block: the
configuration in use and what the others offer (`cfg 3 (offers 2:NCM
3:ECM)`), endpoints, completed bulk IN transfers and bytes, receive
overflows (re-armed silently and uncounted before), and for NCM the
adapter's NTB parameters, the count of blocks that yielded no datagram and
the first 16 bytes of the last one. Counters reset at each attach.

Hardware result 2026-11-18 (a2p25, fw 0c0bf6fb, dock with stick, no HID
dongle): `USB ETH: 0BDA:8152 ECM CFG 2 F4:4D:AD:07:36:0A`, `LINK UP
(ASSUMED)`, `UTHERNET UPLINK: USB ETHERNET`, `USB ETH: IP 192.168.232.176`;
from the LAN the wired address answers ping (1.9 ms), telnet, FTP (full
stick listing) and port 2323 while the WiFi address stays up too. Apple II
side confirmed the same evening: IP65 DATE65 on the IIgs got its DHCP lease
and the time over the wire; the NETWORK page afterwards read `USB A2 FRAMES
RX/TX 576/6`, `WIFI A2 FRAMES RX/TX 0/0` (the 576 are LAN broadcasts copied
to the Apple II while MACRAW was open). The remote dongle has to be out of
the dock for this (channel budget, above).

A USB-Ethernet adapter on USB1 (through the same hub/dock as the gamepad and
stick) is a second uplink. `usbeth.c` is a generic **CDC-ECM / CDC-NCM host
driver** on ESP-IDF `usb_host` (claim control + data interface,
SET_INTERFACE to the data alt setting, SET_ETHERNET_PACKET_FILTER, bulk
IN/OUT, NETWORK_CONNECTION notifications; NCM adds NTB16 framing in
`usbeth_proto.c`, unit-tested in `tests/host/`). It feeds two consumers:

- the Apple II, through the same MAC-NAT scheme as WiFi (adapter MAC as the
  outer MAC), so no promiscuous mode or vendor "set MAC" register is needed
  and any adapter works the same way;
- the ESP32's own lwIP, through an `esp_netif` attached to the driver
  (route priority 120, above WiFi STA's 100), so telnet/FTP/port 2323 are
  reachable over the wire with or without WiFi configured.

`net_uplink.c` owns the `w5100_bridge_*` hooks and routes them: USB when the
adapter reports carrier, WiFi otherwise; only the active uplink delivers
frames to the Apple II. The CLI's `net` shows the active uplink and the
adapter's state; the OSD **NETWORK** page (also over the telnet menu mirror)
shows `UTHERNET UPLINK`, the adapter's MAC/link/IP and the Apple II frame
counters per uplink (`USB A2 FRAMES RX/TX`, `WIFI A2 FRAMES RX/TX`) with a
REFRESH item, so "did that go over the wire?" is answerable on screen. The
page's WiFi block also shows `SIGNAL <rssi> DBM (EXCELLENT|GOOD|FAIR|WEAK|POOR)`
for the associated AP (`net_rssi()`), since an Apple II case is a shielded
box and how much WiFi gets in through the back-panel openings is worth
seeing. The
console logs `UTHERNET UPLINK: ...` whenever the choice changes. Caveat: on
adapters without a usable notification pipe (Realtek, see below) a pulled
cable is not detected, so the Apple II stays on the wire instead of falling
back to WiFi; re-plugging the adapter does switch.

Limits and the two 2026-11-18 hardware findings:

- **Eight host channels.** The ESP32-S3 OTG core has 8 host channels and
  the IDF host library pins one to every pipe for the life of the device:
  each device's EP0, each claimed endpoint, each hub's EP0 + status
  interrupt. On the a2p25 dock that is hub 2 + USB stick 3 + the 4842
  keyboard/remote dongle 3 = 8, so a USB-Ethernet adapter could not even get
  its EP0 pipe: enumeration failed inside the library with no event to the
  firmware (`HCD DWC: No more HCD channels available`). An adapter needs
  EP0 + bulk IN + bulk OUT = 3, so **stick + Ethernet + a HID dongle do not
  fit together**; the driver claims the data interface first and takes the
  notification pipe only if a channel is left (otherwise the link is
  assumed up after 3 s). IDF error lines are now mirrored into the OSD /
  telnet console by `idf_log_tee.c` (the serial console is USB1, i.e. the
  host port, so it is unreadable exactly when a dock is attached).
- **Dual-configuration Realtek parts.** RTL8152B 0BDA:8152 (measured): cfg 1
  = vendor FF/FF with bulk 0x81/0x02 + interrupt 0x83; cfg 2 = CDC-ECM on
  the same bulk pair, iMACAddress 3. The library enumerates configuration 1
  only (its enumeration filter is compiled out of the Arduino libs, and the
  internal `usbh_dev_set_config_desc()` only works in the addressed state).
  `usbeth_attach_alt()` reads the other configurations itself, sends
  SET_CONFIGURATION, then overwrites the library's cached copy of the
  active configuration (the buffer `usb_host_get_active_config_descriptor()`
  returns, parsed on every claim/release) with a 32-byte stand-in that lists
  only the ECM data interface and its two bulk endpoints
  (`cdc_build_min_config()`), and claims that: exactly two pipes, no
  endpoint-coincidence requirement, no notification pipe. Host-tested with
  the captured RTL8152 descriptors. The same path serves the RTL8153
  (configuration 2 = ECM) and the AX88179B (configuration 3 = ECM, chosen
  over its configuration 2 NCM; see the table above).

The ESP32-S3 OTG is **Full Speed** (adapters run at 12 Mbit/s with 64-byte
bulk packets — fine for the Apple II). The wired netif always uses DHCP (the
static-IP setting applies to WiFi). Why generic class drivers rather than the BL616's vendor drivers:
the Enhanced's CDC-ECM failure was a CherryUSB host-side bulk-IN problem,
not an ECM one, and the IDF bulk-IN path is proven by mass storage.

## Firmware (boards/a2mega/src/a2fpga_esp32, Arduino CLI build)

Continues the existing sketch + `a2fpga_ospi_link` transport. New modules
ported from `a2n20_bl616/firmware_host`:

- `fpga_link.*` — register/XFER helpers over `a2spi` (mutex-guarded)
- `fpga_screen.*` — 40×24 screen-code text writer (SPACE 1, Apple text page 1 layout)
- `menu.*`, `osd_console.*` — ported UI, gamepad polled from FPGA regs
- `settings.*` — same blob layout, stored in NVS (Preferences)
- `disk.*`, `gcr_dsk.*` — image mount/track-serve, FatFS→VFS (`SD_MMC`)
- `w5100.*`, `wifi_bridge.*`, `usbeth.*`, `net_uplink.*` — W5100 poll loop; WiFi raw-frame MAC-NAT bridge; CDC-ECM/NCM USB-Ethernet uplink; uplink selection.
  Configured by `wifi.txt` in the SD card root (line 1 SSID, line 2
  password; optional lines 3-5 = static IP/netmask/gateway, else DHCP)
- `fpgaupdate.*` — GW5AT JTAG flash writer (reuses `a2fpga_jtag` bit-bang;
  GW5A IDCODE/opcodes to verify at bring-up)

## Out of scope for the first pass

- CardROM/INH bootstrap and the bus-event FIFO (Enhanced debug machinery)
- Paddle/joystick emulation from gamepad (not in Enhanced either)
- ~~Bluetooth HID~~ — **in since 2026-11-19** (`ble_hid.c` + `hid_map.c`,
  BLUETOOTH menu with a PAIR screen; one bonded remote / keyboard / gamepad,
  OR-ed into `menu_tick()` like the USB host). Study, measurements and the
  partition decision and the first hardware pass (heap!):
  [BLE_HID_FEASIBILITY.md](BLE_HID_FEASIBILITY.md). The MAIN MENU also
  gained a **USB DEVICES** page (2026-11-19): every device the ESP32 host
  enumerated on USB1, as the a2n20v2-Enhanced menu had.
- MCU firmware self-update from SD (ESP32 reflashes over its own USB-C;
  OTA-from-SD can come later)
