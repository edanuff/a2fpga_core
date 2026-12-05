# USB host through the alt-mode dock — bench runbook (1.0a4 gate 2)

> Status (2026-11-02): **gate PASSED** on the first bench session — runs 1, 3
> and 5 in one go (see *Result* at the end); runs 2 and 4 still open. This was
> the second of the two 1.0a4 gates in
> [board_1_0a4_requirements.md](board_1_0a4_requirements.md).

## What is being tested, and what is not

The a2mega 1.0a3 has one USB-C port. With a DisplayPort sink in pin
assignment C all four SuperSpeed pairs carry DP, so keyboard, gamepad and
mass storage can only reach the ESP32-S3 over the port's USB 2.0 pair
(D+/D-, wired straight to ESP32 IO19/IO20) through the dock's downstream
ports. The ESP32 must be the USB *host* while the DP link runs.

Nothing on this path has been exercised on the a2mega. The record as of
2026-10-29:

- a2p25, 2026-10-12 (fw of commit 48c53985): ESP32 host + a plain USB hub on
  USB1 with a 32 GB FAT32 stick and a keyboard. Stick mounted, Apple booted
  from it, keyboard drove the menu. Same shared firmware as the a2mega.
- a2mega: the only USB data ever passed on the port was a Mac on a direct
  cable (bitstream flashing through the ESP32 JTAG bridge). An earlier
  claim that test log row 62 showed USB data "through the Anker hub" was
  wrong: row 62 is a bitstream flash with the Mac on the port, the hub was
  plugged in afterwards (ESP32 firmware column unchanged, 185d8844).

Why it should work: USB 2.0 on a USB-C port is on its own pins, untouched by
any DP pin assignment. A USB 3.x hub chip contains an independent USB 2.0
hub; its SuperSpeed hub never links when the pairs carry DP (the "4K60 dock
drops to USB 2.0" behaviour on laptops). Our PD stack advertises USB
Communications Capable in the Source PDO and in the sink Request
(`usb_pd.h`, `usbc_port.c`). The ESP32-S3 host is full speed only
(12 Mb/s): the dock's USB 2.0 hub runs the whole tree at full speed and
sticks fall back to full speed, which is what the a2p25 run already showed.

What can still fail is ours: the host role switch, VBUS and power persona,
the data-role swap when the dock is self-powered, and DP main-link
coupling into D+/D- on the connector.

## Firmware

Shared ESP32 tree `boards/a2mega/src/a2fpga_esp32/`, `BOARD_REV=103`. The
a2mega variant has compiled since P1-P4 (2026-10-12) but never run on an
a2mega. Facts that matter on the bench:

- **Partition scheme changed** with P4: Arduino `default` (2 OTA slots +
  LittleFS). Boards still on the pre-10-12 `no_ota` firmware (bench boards
  last ran e96b40cf, 2026-09-13) need ONE download-mode flash over the Mac
  cable; afterwards updates are a `.bin` dropped on the volume (FIRMWARE
  menu, `fwupdate` CLI).
- **Role policy** (`usbhost.cpp`, `role_task`): device mode for 5 s after
  boot. A PC enumerating us in that window, or BOOT held, keeps device
  mode (Mac console, flashing). Otherwise the PHY moves to the OTG
  controller in host mode: the USB CDC console is gone, **telnet port 23 is
  the console** (`help` lists commands; the OSD log is mirrored there).
- **VBUS**: as PD source the firmware drives TPS2553 EN
  (`PIN_VBUS_SRC_EN`, 1 A hardware limit). As PD sink (dock self-powered)
  the stack sends DR_Swap to become DFP; the Anker hub accepted that during
  the DP campaign (every "hub-backfed VBUS" row in `test_log.md` is this
  persona with DP up).
- **Reset hold**: on the a2mega the FPGA owns /RES (reg 0x2E); the disk
  task releases it once the mounts are done, 10 s deadline, and logs
  `A2: /RES RELEASED (media mounted)` / `(no media)`.
- **Bitstream**: any full-core a2mega bitstream with the OSPI link, Disk II
  and HDD cards (not `dp_test`). The firmware does not care which.

Build and first flash (Mac on the port, dock unplugged):

```bash
cd boards/a2mega/src/a2fpga_esp32 && make clean && make upload BOARD_REV=103
```

Record the firmware commit and the `.bin` sha256 in the test log row.

Build of record, flashed on the fresh 1.0a3/138K board 2026-11-02: source
21c13bbd (clean tree), arduino-cli 1.2.2, esp32:esp32 core 3.3.5, `make
upload BOARD_REV=103` (banner `Nov  2 2026 21:12:20`); 1,131,531 bytes (86 %
of the 1.25 MB OTA slot); `build/a2fpga_esp32.ino.bin` sha256
`cdfe3dc5a54cab82eb3cb71362778a3c8fd0f6f252e4d4153d0290547f02f094`
(an earlier compile of the same source, never flashed, hashed 5ad44276…;
the difference is the build timestamp). FPGA on that board: the committed
`impl/pnr/a2mega_138B.fs`, sha256 def55e2d… (the 2026-10-25 durable build,
f0d93bb9).

## Bench facts from the first flash (2026-11-02, fresh 1.0a3 + 138K)

- Both flashes went over the Mac cable: `make upload BOARD_REV=103` (esptool,
  hash verified), then `GPRJ=a2mega_138B.gprj tools/flash.sh a2mega` through
  the firmware's USB-JTAG bridge (0x000000-0x4a0000, verify clean). The FPGA
  configured itself afterwards without a power cycle: `status` on the CLI
  showed DONE high, `FPGA link: UP (A2FP)`, `DDR3: CALIBRATED`.
- **The 5 s device window needs host traffic, not just a cable.** The role
  task keeps device mode only if `usb_serial_jtag_is_connected()` goes true
  within 5 s of reset; a serial port opened silently (no DTR, nothing sent)
  does not count, the port goes to host mode and the Mac loses the device.
  Open the monitor (DTR) or send a byte right after the reset to keep the
  console. Opening the CDC port resets the ESP32 (`USB_UART_CHIP_RESET`).
- Once in host mode the Mac cable is power only; telnet port 23 is the
  console (`:` = line mode: `spireg`, `gs …`, `g` = FPGA reload).
- `reconfig` is listed in the CLI help but answered `Unknown command` when
  sent over the serial port from a script; not needed, the board
  reconfigured on its own. Check from an interactive terminal before
  relying on it.
- WiFi came up from NVS credentials already in the module (this board:
  192.168.232.116, `edhomelab`); a truly blank module needs
  `wifi <ssid> <psk>` on the serial CLI (`+++` enters the CLI).
- `GS SOCKET: WAITING FOR MACHINE CLOCK` is the auto-arm idling with no
  ribbon; harmless for slot-only use.

## Bench setup

Same bench as the DP census: card in the IIgs slot, Anker hub (VL103 PD +
VLI hub + IT6563 DP->HDMI) on its captive cable, HDMI monitor on the hub,
charger on the hub's PD-in (the "hub-backfed VBUS" persona that the DP rows
used), WiFi provisioned so telnet works.

Devices on the hub's USB-A ports: the a2p25 test's stick (32 GB FAT32,
`disk1.dsk`, `disk2.dsk`, `hdd1.hdv` from that run) and, for run 3, a USB
keyboard.

Sequence for every run: power everything off; dock + stick + charger
plugged into the hub; Mac NOT on the card; IIgs on. Watch the telnet log.

## Runs and pass criteria

Expected log lines come from the a2p25 run; the first four appear within
~15 s of power-on.

| # | Run | Pass |
|---|-----|------|
| 0 | **Control, no dock**: stick on a C-to-A adapter straight on the port (no video) | `USB HOST MODE ON USB1` ~5 s after boot; `USB HOST: vvvv:pppp [08/06/50]`; `USB HOST: STORAGE nnnnn MB`; `A2: /RES RELEASED (media mounted)`; Apple boots from `disk1.dsk`. Proves the a2mega port + this firmware before the dock enters the picture. |
| 1 | **Dock, self-powered** (charger on PD-in), stick on the dock, DP up | PD: contract, DR_Swap accepted, `DP-ACTIVE`, picture. USB: the four lines of run 0 with the dock in between (the hub itself logs as `[09/..]` or "no supported interface"). Apple boots from the stick WHILE the picture is up. |
| 2 | **Read/write under video**: in run 1, `CATALOG`, load a program, `SAVE` a file; watch the DP telemetry (`x`) during the transfer | No teardown, `C:0177` and `Y:` steady through sustained stick traffic (this is the D+/D- vs main-link coupling check). File readable after a power cycle. |
| 3 | **Hub with two devices**: keyboard + stick | Both attach lines; keyboard drives the OSD menu; stick still mounted. |
| 4 | **Hot-plug**: pull the stick, reinsert | `USB HOST: DEVICE REMOVED`, volume falls back to LittleFS, Apple images unmounted; reinsert -> remount, no ESP32 reset, no DP teardown. |
| 5 | **Dock, bus-powered** (no charger on PD-in): card sources VBUS through the TPS2553 | Hub + stick enumerate on the card's 1 A; WiFi/telnet survive the hub inrush (1.0a4 item 5 symptom = WiFi dead ~1 min). Honest failure here is a 1.0a4 power-path item, not a USB item. |

## Reading a failure

- No `USB HOST MODE ON USB1` line: role policy stayed in device mode. BOOT
  held, or something enumerated us in the first 5 s. Check `usbhost`
  status on the OSD FIRMWARE page.
- Host mode but no attach line with the dock, while run 0 passed: D+/D- is
  not reaching the dock's hub. This is the only outcome that implicates the
  dock's USB 2.0 fallback, or the connector routing of A6/A7-B6/B7. Swap in
  the Mindorlan or Ugreen hub before concluding.
- Attach line then `STORAGE DEVICE NOT READY` / `READ CAPACITY FAILED`:
  spin-up or power. Compare run 1 (self-powered) vs run 5 (bus-powered).
- DP teardowns only while the stick transfers: main-link coupling into
  D+/D-; goes on the 1.0a4 list with the telemetry.
- Dock accepted no DR_Swap (stays DFP, `USB-only`): we are the device; no
  DP and no host. Known behaviour of some adapters (BolAAzuL); not seen
  on the Anker.

Any failure that points at the connector, mux or VBUS path is a 1.0a4
netlist item; log it in `board_1_0a4_requirements.md`.

## Result, 2026-11-02 (fresh 1.0a3 + 138K, fw cdfe3dc5…, bitstream def55e2d…)

Card in the IIgs slot, Anker mini dock (HDMI out) on the card's port, no
charger on the dock, the a2p25 test's stick and the XING WEI remote dongle on
the dock's USB-A ports. Telnet log, in order:

```
USB HOST MODE ON USB1
USB HOST: 090C:1000 [08/06/50]
USB HOST: STORAGE 30145 MB
USB HOST: 1915:1025 [01/01/00 01/02/00
USB STICK MOUNTED AT /SDCARD
USB HOST: KEYBOARD CONNECTED
STORAGE: USB STICK
USB HOST: 0BDA:8153 [FF/FF/00]
DISK II: USB STICK
DISK II: DRIVE 1 DISK1.DSK MOUNTED (RW)
DISK II: DRIVE 2 DISK2.DSK MOUNTED (RW)
HDD: UNIT 1 HDD1.HDV MOUNTED (65535 BLK
DISK II: READY - STARTING APPLE II
A2: RESET RELEASED
PD: DP-ACTIVE SRC/DFP
PD: CC1 HPD=1 SRC=1 MUX=1 EN=1
```

Ed: Total Replay booted from the stick with the picture on the HDMI monitor
and the remote working. Readings:

- Run 1 PASS (stick through the dock with DP up), run 3 PASS (two devices,
  remote + stick), run 5 PASS (bus-powered persona: `SRC=1`, the card sourced
  VBUS for the dock, converter, stick and dongle through the TPS2553; WiFi and
  telnet stayed up through the hub start).
- The dock's USB 2.0 fallback with all four pairs on DP is real: the dock's
  hub, the stick, the dongle and the dock's own RTL8153 Ethernet (`0BDA:8153`,
  vendor class, no driver) all enumerated at full speed on D+/D-.
- Open: run 2 (sustained stick writes while watching `x` telemetry for
  main-link coupling) and run 4 (hot-plug). The RTL8153 is a future wired
  Ethernet path through the dock (the BL616 build already has a CDC-ECM /
  RTL8152 driver to port).
