# a2mega 60K variant with an FPGA USB host port (scoping)

Status: scoping, 2026-11-29. Nothing here is built into a board or a core;
the only artefacts are three scratch builds of Gowin's host IP for the 60K
die (§4) and the reading of Gowin's and Sipeed's material recorded below.
Open questions for Gowin are in §8.

## 0. Summary

A cheaper a2mega on the Tang Mega 60K SOM instead of the 138K. The board
change is small: drop the 65C816 socket path (the IDC ribbon header and its
level shifters) and put a second USB port in its place, driven by the FPGA,
with the ESP32-S3 acting as the USB host-stack CPU over a link of its own.
No soft CPU in the FPGA.

The conclusion of the scoping is that this works if the split is the one
every SoC uses: a **USB 2.0 host controller in the FPGA**, the **ESP32 as
its driver** over a register-level link, and an **FPGA DMA engine** that
moves the bulk data between the controller and the DDR3 so that it never
crosses the ESP32. ULPI and UTMI are controller-to-PHY interfaces and
cannot be the ESP32 link (§2). Gowin ships a host controller that fits, and
it builds for the 60K (§3, §4). USB 3.0 is rejected (§2.3). The PHY is
either an external ULPI transceiver or Gowin's SoftPHY; the SoftPHY path
has one open question for Gowin (§5). The ESP32 driver is a from-scratch
EHCI port, because Gowin's demo stack ships only as a binary (§6).

## 1. Board change

| Removed | Added |
|---|---|
| 65C816 socket IDC header | second USB port (type A or C, host) |
| socket-side level shifters | USB VBUS switch (Sipeed uses a CH213K, 500 mA, on the Console) |
| 38 socket signals on the FPGA (`FPGA_GS_*`) | 9 or 13 FPGA pins for the PHY (§5) |

The 38 freed balls are 14 complete A/B pairs plus singles on 60B banks
5, 6, 7 and 8, all 3.3 V (the socket signals were 3.3 V on the FPGA side).
The one IOR pair among them is BANK5_IOR52, M15/M16 (`FPGA_GS_D1/D2`);
the rest are IOB pairs on banks 6 and 8. Source: the ball column of
[`a2mega_pinmap_1_0a3.csv`](a2mega_pinmap_1_0a3.csv) filtered on `GS_`.
The 1.0a5 rev moved ESP32 pins; the socket pins are assumed unchanged
and must be re-checked against the 1.0a5 schematic before layout.

Dropping the socket also drops the accelerator, which is the point of the
60K: the 60K core on `main` is not timing-closed with the full feature
set, and the accelerator was the large consumer.

## 2. Architecture

### 2.1 Why the ESP32 cannot sit on ULPI or UTMI

ULPI and UTMI are the interface between a USB *controller* and a *PHY*.
The ESP32-S3's OTG controller is full-speed only, has an internal PHY and
no external-PHY pins, and the S3 has no parallel-IO peripheral. Driving an
8-bit 60 MHz ULPI bus from software is the soft-CPU problem in another
form. So the controller must live in the FPGA and the ESP32 link is a
register and DMA-window bus, not a PHY interface.

### 2.2 The split

- **FPGA**: USB 2.0 host controller (EHCI), its PHY, a bridge that
  arbitrates the controller's CPU port between ESP32 register accesses
  and an FPGA-side DMA mover, and the mover itself, shuttling the
  controller's packet RAM to and from the DDR3 (disk images for the HDD
  card and Disk II; Uthernet II frames).
- **ESP32**: control plane only. Enumeration, class drivers, SCSI command
  issue and completion. A 64 KB READ(10) is one command block from the
  ESP32, then the FPGA streams the data into the DDR3, then one status
  block. Link bandwidth never limits throughput; only register latency
  matters, and a few microseconds per access is fine against 125 µs
  microframes.
- **Benefit beyond speed**: the ESP32's native host is full (dock hub +
  stick + remote consume all eight channels). Storage and Ethernet move
  to the FPGA port and the native port keeps HID.

### 2.3 USB 3.0 rejected

No host IP exists; a SuperSpeed host needs xHCI and link training without a
CPU; the ESP32 cannot consume it; the 60K's single SERDES quad already
carries DisplayPort. Gowin's "USB 3.1 PHY" IP is listed for the 60K but
there is nothing to put above it. The Sipeed Console uses the SERDES lanes
only as a USB 3 *device*.

## 3. Gowin USB 2.0 Host Controller IP (IPUG1174-1.0.1E, catalog v2.0)

Read from the user guide and the installed IP core (`IDE/ipcore/USB20HOSTCONTROLLER`).

- EHCI-based; HS, FS, LS; control, bulk, isochronous, interrupt and the
  split forms of each (hubs work).
- **CPU side**: 8-bit SRAM-style port — `cs_n`, `rd_n`, `wr_n`, 8-bit
  address, 8-bit data in and out with a separate output enable (no
  internal tristate), `dreq`/`dack` DMA handshake, one interrupt.
  Each 32-bit register is four byte strobes on auto-incrementing
  addresses. The internal packet and descriptor RAM (24 KB in the guide;
  the generator offers 8, 16 or 32 KB via `addr_width`/`mem_space`) is
  reached only through the DMA window (`MEMADDR`, `DMACONFIG`).
- **PHY side**: ULPI (`dir`, `nxt`, `stp`, 8-bit data) to an external
  transceiver; a `UTMI` compile option exists in `static_macro_define.v`.
- **Clock**: one 60 MHz domain, the ULPI clock. Nothing faster.
- **Cost on GW2A-18 (guide)**: 6981 LUT, 3115 REG, 1253 ALU, 277 SSRAM,
  16 BSRAM.
- **Device support**: the website catalog row omits the 60K, but the
  installed `usb20hostcontroller.ipspec` lists `GW5AT-60B`, `GW5AT-60ES`
  and `GW5A-60B` as supported, and the netlist builds (§4).
- **Delivery**: encrypted Verilog (`pragma protect`, key GWK2023-09),
  compiled by GowinSynthesis from `data/USB20_Host_Controller.v` +
  `_TOP.v` + a generated `USB20_Host_Controller_define.v`
  (`` `define module_name X ``, `addr_width`, `mem_space`). Copying the
  three data files and writing that define file into a plain `.gprj`
  reproduces the GUI generator headlessly. The Education edition does not
  ship the IP folder but compiles the copied source without complaint.

## 4. Build test for GW5AT-LV60PG484AC1/I0 (2026-11-29)

Minimal wrapper (the IP's ports brought to pins, one 60 MHz clock
constraint, no pin locations), same sources and constraints on three
local toolchains. Scratch projects: `usbhost_60k_edu`, `usbhost_60k`,
`usbhost_60k_1912` in that session's scratchpad.

| Toolchain | LUT | FF | RAM16 | BSRAM | Setup at 60 MHz |
|---|---|---|---|---|---|
| 1.9.11.03 Education | 6,916 | 3,120 | 277 | 16 | 0 violations, worst +0.228 ns |
| 1.9.12.01 licensed | 17,277 | 19,721 | 0 | 16 | 831 violations, worst −0.578 ns |
| 1.9.12.03 licensed | 17,305 | 19,741 | 0 | 16 | 0 violations, worst +0.006 ns |

Findings:

1. **It builds for the 60K**, bitstream and all, on every toolchain, with
   no license error.
2. **The Education mapping is the intended one** (it matches Gowin's
   guide figures). Both 1.9.12 versions refuse to infer the IP's 277
   distributed RAMs on this die and build them from flip-flops, tripling
   the IP. Same toolchain split as the gray-pointer synchronisers in
   [`pixel_cdc_fifo.v`](../../../hdl/displayport/video/pixel_cdc_fifo.v),
   which carry a `syn_srlstyle = "registers"` attribute for it; for this
   IP there is no source to annotate. Build the variant core with the
   Education toolchain (also the CI toolchain), or get Gowin to say why
   1.9.12 does this.
3. **Timing is thin even standalone**: actual Fmax 60.829 MHz against a
   60 MHz clock that the ULPI PHY fixes. The critical paths are inside the
   IP's periodic-list engine (`PL_inst`, `itd_index_2` → data-structure
   pointer clock enables), 10 logic levels, 16.1 ns. Our closure rule is
   +0.5 ns durable on every clock; this has +0.23 alone on the chip. In
   the full core it will need a placement region of its own and
   probably a word from Gowin on compiling out the isochronous path
   (`` `define ISO `` is already commented out in the macro file; the iTD
   logic is still present).

## 5. PHY options

### 5.1 External ULPI transceiver (default)

USB3300, USB3320, USB3343 or TUSB1210: 12 ULPI signals plus reset, 13
single-ended pins on a 3.3 V bank (Gowin's reference design ran its PHY
on a 1.8 V bank; the parts accept either). No fast clock domain in the
fabric. The freed socket balls cover it without touching any differential
pair capability question.

### 5.2 Gowin USB 2.0 SoftPHY (v3.4, `IDE/ipcore/USBTwoSoftPHY`)

Supported on `GW5AT-60B` per its ipspec. Nine FPGA pins and a resistor
network, no chip, but a 480 MHz serialiser clock from a PLL and the
SoftPHY's own logic in the fabric.

Evidence that Gowin wired it to the host IP: the host reference design's
top level carries commented-out ports that are exactly the SoftPHY's pad
set (`d_usb_dxp/dxn_io`, `d_usb_rxdp/rxdn_i`, `d_usb_term_dp/dn_io`, two
pull-resistor pins), an unused 480 MHz PLL output, a divide-by-two block
and an `fclk` wire; the SoftPHY has a ULPI mode (`ulpi_dir_o`, `nxt_o`,
`stp_i`, split `txdata_i`/`rxdata_o`) that mates with the host IP's ULPI
port; and the host design exposes its ULPI data as separate in and out
debug buses, as an on-chip split bus would. Two pull-resistor pins (one
per data line) is the host-side 15 kΩ pull-down arrangement, where a
device needs one pull-up.

What is undocumented: the SoftPHY is described as "peripheral mode" for
both UTMI and ULPI, its generator has no host/device switch (options are
LVDS mode, RX mode, TX delay, ULPI/UTMI), and whether its ULPI register
set implements the host functions (DpPullDown/DmPullDown and, harder,
high-speed disconnect detection, which needs a receiver threshold the
device side never uses) is behind the encryption. A host can live without
HS disconnect detection by falling back to timeouts.

**Sipeed's wiring on a 60K** (Tang Mega 60K Console schematic rev 1.3,
sheet 7 "USB Soft Device"): D+/D- → common-mode choke → 47.5 Ω series
into the transmit pair `USB_DX` (BANK5_IOR41A/B, J19/H19, a true
differential IOR pair); 0 Ω into two receive pairs `USB_RXDP` (H17/H18)
and `USB_RXDN` (H20/G20), each pair's resistors kept adjacent; 3 Ω into
`USB_TERM_RXDP/RXDN` (J16, AA16) placed close to the SOM; 1.5 kΩ from D+
to `USB_DP_PULL` (P17) for device attach; a receiver reference
`LVDS_VREF_0V2` ≈ 0.13 V from 3.3 V via 1.8 kΩ / 75 Ω with 4.7 µF; 90 Ω
matched traces; ESD. All on 3.3 V banks. The 138K Pro demo uses the same
network with `LVPECL33E` on the transmit pair and `LVDS25` on the receive
pairs.

On the a2mega every one of those balls carries an Apple-bus signal, but
the freed socket set (§1) has pairs to spare. The constraint is the
transmit pair, which the Console puts on an IOR pair: whether the 60K's
IOB banks drive true LVDS was not confirmed (datasheet volume
unreachable on 2026-11-29). If they do not, M15/M16 is the one candidate
and must be reserved.

Note that the Console itself, with SoftPHY and SERDES both available,
ships **no high-speed host port**: its two USB-A ports are "Full-Speed
Host + Super-Speed Device" (plain GPIO D+/D- with 15 kΩ pull-downs for a
bit-banged 12 Mbps host, SERDES Q0 lanes 2/3 for a USB 3 device).

## 6. ESP32 side

### 6.1 Link: quad SPI on GPSPI3

Ten unused, routed ESP32↔FPGA lines exist: IO33–IO37 (`ESP32_GPIO0..4`;
IO38 is the JTAG-bridge reset dummy) and IO6–IO10 (the 4-bit PPO group
plus its clock, reserved for a DOC-on-ESP32 that is not happening). The
GPSPI2 host is the existing octal link and is the only octal-capable one;
GPSPI3 does quad. Through the GPIO matrix 40 MHz is clean, 80 MHz possible
with input-delay tuning. Allocation: 6 lines quad SPI (CLK, CS, D0–D3),
1 interrupt (the host IP's `hardware_interrupt_o` to an ESP32 GPIO
interrupt), 1 DMA-window ready/flow flag, 2 spare. An 8-bit i80 bus on
LCD_CAM does not fit in ten lines with a read strobe and its read path is
slow; not chosen.

A 32-bit EHCI register access is a command byte, an address byte and four
data bytes, about 0.3 µs of wire at 40 MHz, dominated by ESP-IDF
transaction overhead of a microsecond or two from a pinned task.
Enumeration is a few hundred accesses. A 64-byte descriptor burst into the
IP's RAM through the DMA window is about a microsecond.

### 6.2 Driver

Gowin's reference design runs its host stack on a VexRiscv soft CPU
(SpinalHDL `UsbSnifferTop`, APB → `apb3_to_sram.v` → the IP's 8-bit port)
and ships the firmware only as a 32 KB RAM-initialisation blob (RV32 code;
strings "USB ehci demo", "ASYNCHRONOUS_SCHEDULE_ENABLE"). No C source. So
the ESP32 driver is a from-scratch EHCI port against the IPUG register map
(capability, operational and DMA registers). CherryUSB's EHCI host layer
is the starting point, with the complication that it assumes descriptors
in CPU memory while this controller keeps them in its own RAM reached
through the DMA window. This is the dominant software cost of the plan.

The `apb3_to_sram.v` bridge is the template for the FPGA-side bridge:
~300 lines, four clocks per byte strobe, `dack = !dreq`, two addresses
that read back `dreq` for polling.

## 7. FPGA-side blocks to write

1. Quad SPI slave + command decoder (register access vs DMA-window burst).
2. Arbiter in front of the IP's 8-bit port: ESP32 register path vs DMA mover.
3. DMA mover: IP RAM ↔ DDR3 through the existing memory arbiter.
4. The host IP and its PHY (§5), in a placement region.
5. Consumers: HDD card and Disk II image reads from the DDR3 cache;
   Uthernet II MACRAW frames.

Budget on the 60K after the socket and accelerator go: the IP is 6.9K LUT
/ 16 BSRAM of 59.9K / 118 on the Education mapping; the bridge, mover and
SoftPHY (if chosen) are on top.

## 8. Open questions for Gowin

1. Does USB 2.0 SoftPHY v3.4 in ULPI mode operate as the PHY for the
   USB 2.0 Host Controller v2.0, as the host reference design's
   commented-out ports suggest? Which host functions does its ULPI
   register set implement (pull-downs, HS disconnect)?
2. Why do 1.9.12.01/03 map the host IP's distributed RAM to flip-flops on
   GW5AT-60B where 1.9.11.03 infers RAM16 (§4)?
3. Can the isochronous/periodic engine be compiled out to shorten the
   critical path (§4 item 3)?
4. Is there C source for the reference host firmware?

## 9. Next steps

1. Gowin support request with §8.
2. Build the host IP inside the 60K core (Education toolchain) with a
   placement region, to see what timing it costs in company.
3. SoftPHY standalone build for the 60K to get its LUT cost and whether
   480 MHz closes on the C1 speed grade.
4. Confirm the 1.0a5 socket pins and the IOB true-LVDS question against
   the datasheet, then pick the PHY.
5. Schematic: port, VBUS switch, PHY or resistor network, ESD.

Sources: IPUG1174-1.0.1E; `Gowin_USB_2.0_Host_Controller_RefDesign`
(GW2A-18, 1.9.9.01); Gowin IP catalog page 7; Sipeed
`TangMega-138KPro-example/usb2_soft`; Tang Mega 60K Console schematic
V32001C rev 1.3 (2025-04-24).
