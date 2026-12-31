# a2mega 1.0a5 — bring-up plan

> Status (2026-11-27, evening): boards not yet in hand. Ready to flash: the
> ESP32 firmware at `BOARD_REV=105` (section 5, compiled), the standalone PSRAM
> test for both SOMs (built, timing in section 4, simulated against the
> APS6408L model), the `_1_0a5` variants of the dp_test colorbars benches
> (both clean) and of both full cores — the 138K clean, the **60K not closed
> on current main** (section 4.3; a source-drift finding, the 1.0a3 project
> misses on the same cones).
>
> **Bench 2026-11-27 (board #1): the PSRAM controller works on the APS6408L
> on BOTH dies** — section 6: 60K CK 108 932 M words / 0 errors, eye clean
> taps 80–248; 138K CK 90 121 M words / 0 errors, tap D8. **11-28: the 138K runs CK 108 / logic 54 from the board's 135 MHz DP oscillator through the SERDES quad; the full core on the PSRAM spine (`a2mega_138B_1_0a5_psram`) builds clean on that clock and RUNS THE IIgs (Total Replay through the hub, then SHR with DOC audio; counters clean, VGC STALE 0–9/frame baseline), sections 4.3 / 6. Board #2 (138K SOM) brought up 11-28 night: fw 105, PSRAM PASS at CK 108 (eye 24–176), the same spine core RUNS THE IIgs (Total Replay through the hub; telnet .198: 0x2F 0x8F, 0x3E 0x03, counters clean), section 6** (`a2mega_psram_test_138b_refclk`: integer PLL, eye taps 40–184, 0x391FE370 (958 M words, 308 s) / 0 errors) — the 138K clock problem is closed without a board change, section 4.2 / 6. **DP colorbars on
> both dies through the Anker hub and the Fangor direct, both plug orientations**
> (closed-loop AUX; the one-orientation failures were the FUSB302 toggle settling on the
> cable's Ra pin — firmware, fixed 11-27 night, §6.1). **The 138K full core is in the 138K SOM's flash
> and RUNS THE IIgs**: Total Replay from a USB stick through the Anker hub in
> the TWGS machine (slot card only). Firmware rev 105 on the ESP32. First flash
> attempt through the bridge failed verify twice (auto-boot race), the test
> ran from SRAM; the `reconfig` CLI command clears the wedged TAP without a
> replug. The flash write then succeeded with `OFL_GW5A_SRAM_FIRST=1` (verify
> clean, exit 0) and the image boots from flash after a power cycle (DONE
> high, 0 errors). Side finding: the pre-calibration device-ID read is
> unreliable at tap 0 on this board (MR2 9B/9F for 93); the test image now
> probes at tap 128 and reads 930D every time; the controller-side fix
> (re-read after calibration) is owed.

The 1.0a5 is the board revision gated by
[board_1_0a4_requirements.md](board_1_0a4_requirements.md) and reviewed in the
a2-mega repo (`review_1_0a5.md`). Against 1.0a3 it adds the PSRAM, the AUX
front-end network, the Apple-off interlock, a WS2812B status LED, RECONFIG to
the ESP32, and relocates the GS socket nets. Pin map:
[a2mega_pinmap_1_0a5.csv](a2mega_pinmap_1_0a5.csv) (regenerated with
`tools/btb_pinmap.py /Users/edanuff/GitHub/a2-mega 1_0a5`).

## 1. First thing to test: the PSRAM and its controller

**The boards carry an AP Memory APS6408L-3OBMX-BA** (Xccela / OPI DDR PSRAM,
3.0 V, 64 Mbit) on the U10 HyperRAM footprint. The a2-mega schematic and the
PCBWay BOM still name the Infineon S27KL0642 at that position; the two parts
are footprint- and voltage-compatible but **not** protocol-compatible (the
a2-mega repo's `xccela_vs_hyperbus.md`, 2026-11-03). The shared controller
`hdl/hyperram/hyperram_ctrl.sv` speaks both: `PROTOCOL 1` = Xccela, `PROTOCOL
2` = probe the device at boot and report what answered. The Xccela path is
simulation-verified against `boards/a2p25/tests/sim_models/aps6408l_model.sv`
(`make -C boards/a2p25/tests xccela xccela_auto xccela_cold`, all PASS
2026-11-27) and has **never run on hardware**. That is what the first bitstream
proves, in isolation, before any full-core build is attempted on the new
board.

### 1.1 The test bitstreams

Port of the a2p25 HyperRAM bring-up (`boards/a2p25/docs/PSRAM_TEST.md` has the
full register map, console commands, eye scan and bench matrix; everything
there applies).

| | 60K SOM (GW5AT-60B) | 138K SOM (GW5AST-138B) |
|---|---|---|
| Project | `a2mega_psram_test.gprj` | `a2mega_psram_test_138b.gprj` |
| Top | `hdl/psram_test/a2mega_psram_test_top.sv` | same, `PSRAM_TEST_138B` defined |
| Clocks | 50 MHz → board PLLA (`clk_pll`, 54 MHz) → `hr_clk_pll` (PLLA): **CK 108**, logic 54 — the a2p25-proven cascade and the full core's clk_logic rate | **(11-28) 135 MHz DSC1103 DP oscillator → GTR12 quad `FABRIC_CMU_CK_REF_O` (IP port `dp_phy_q0_ln2_refclk_o`) → `hr_clk_pll_138b` (IDIV 2, MDIV 16 = VCO 1080, ODIV 10/20): CK 108, logic 54, integer end to end** — `a2mega_psram_test_138b_refclk.gprj`, the clock plan for the 138K core. History: the first 138K test ran 50 MHz → `hr_clk_pll_138b`: **CK 90**, logic 45 (no PLLA on this die, no integer path to 108 from 50 MHz: VCO must be a multiple of 25 MHz and 108·n never is; the IDE's '108.000' from 50 MHz is ODIV 6.25, i.e. three 6-VCO-cycle periods and one 7, unusable as a memory clock; the full core's 54 MHz is the same fractional trick at /12.5). CK 100 was built first and missed timing (section 4). Two cascade experiments (fractional 54 → second PLL) were built and the CK 90 one benched (0 errors, 15 clean bins) before the quad reference was found; kept as `_casc` / `_casc108` for the record |
| Controller | `hyperram_ctrl` PROTOCOL 2, XC_RLC 5 / XC_WLC 5 (in spec to 133 MHz on the 3 V part), drive 50 Ω; `DLY_DEFAULT 128` since 2026-11-27 so the pre-calibration detect read samples mid-range (tap 0 is in this board's error band, section 6) | same controller parameters; still `DLY_DEFAULT 0` |
| Constraints | `hdl/psram_test/a2mega_psram_test.cst` (shared: all balls are 3.3 V I/O on both dies) + `a2mega_psram_test.sdc` | same `.cst` + `a2mega_psram_test_138b.sdc` |
| Console | FPGA G13 ← ESP32_TX (IO43), FPGA H13 → ESP32_RX (IO44), 115200 8N1 = the ESP32's UART0; the firmware's **serial forwarding mode** (default; `+++` enters the CLI, `exit` returns) makes the USB console the FPGA console | same |
| LEDs (active low) | led[0] D2 heartbeat 1.5 Hz (6 Hz = errors / cal failed / nothing detected); led[1] D3 lit = init done, calibrated, device identified | same |
| Simulation | `make -C boards/a2mega/tests psram_test_top` (60K configuration over its UART against the APS6408L model: PASS, 0x27 = 0001930D, 0 error words) | not simulated (PLL + PLL_INIT has no sim stand-in; the RTL is identical) |

PSRAM balls (U10 → J3 → SOM): CK AB15, CS# AA15, RWDS/DQS Y16, DQ0..7 = V14
V15 W15 V13 T14 AA14 U15 W14. CK# (B1) is grounded and RESET# (A4)
unconnected on the board: fine for both parts (the Xccela part has no CK# and
is reset with the Global Reset frame, which the boot probe sends).

Build (one at a time; both write `boards/a2mega/impl/`):
```bash
GPRJ=a2mega_psram_test.gprj tools/build.sh a2mega
```
```bash
GPRJ=a2mega_psram_test_138b.gprj tools/build.sh a2mega
```
Flash (`/flash` skill; `tools/flash.sh` applies the GW5A rules — SecurityBit
off, bulk erase, 500 kHz flash phase — see `docs/gotchas.md`):
```bash
GPRJ=a2mega_psram_test.gprj tools/flash.sh a2mega
```
The only JTAG path to the SOM is the ESP32's USB-JTAG bridge, so the ESP32
must run a firmware with the 1.0a5 pin fix of section 5 **before** this.

### 1.2 What to expect on the console

Within a second of configuration (tPU 150 µs + probe + calibration), with
the ESP32 in forwarding mode:
```
S 02=0000020D 12=00000000 13=00000000 1B=00000001 21=00xx68yy
```
- `02` bit 0 busy, bit 2 init_done, bit 3 cal_ok; `0000020D` = running the
  first pass, errors clear. Bit 4 set = errors.
- `12`/`13` error words / bits must stay 0; `1B` pass count climbs about
  once a second (one pass = the whole 8 MB written twice and read once).
- `21` = `[7:0]` live tap, `[15:8]` calibrated tap, `[20:16]` read arrival,
  `[21]` cal_ok, `[22]` init_done.

Then:
```
W F2 0          quiet the status line
R 27            device: 0001930D = APS6408L (vendor 0D, MR2 93: good die, gen 3, 64 Mb) <- expected
                        0001 9B0D / 9F0D = the same part with MR2 bits 2-3 mis-captured: the detect
                        read happens before calibration at the first detect tap (see section 6)
                        00000C81 = a HyperRAM S27KL0642 answered instead
                        0002xxxx = bit 17: nothing answered (probe failed)
R F0            5053006C = CK 108 build (60K); 5053005A = CK 90 (138K)
R 20 / R 21     calibration pass map and tap (see PSRAM_TEST.md for the eye scan)
R 19            reads that arrived later than the 1x window (refresh push-out
                on the Xccela part; nonzero is normal, see hyperram_ctrl.sv)
R 1A            read timeouts: must be 0
```
Then the a2p25 bench matrix: a 100-pass error-rate run, the eye scan, and the
scope checks (CK vs DQ phase, CK duty, ringing at the U10 end of PSRAM_CK).

Failure signatures:

| Symptom | Points at |
|---|---|
| LED dark or solid | bitstream / PLL not running (both PLLs must lock for the heartbeat) |
| `27` bit 17 set, LED 6 Hz | no device answered the three probes: wrong balls, part unpowered, CE#/CK not reaching U10. First check with the ESP32 off the UART that the status line is really coming from this bitstream (`R F0`) |
| `27` = 0001930D but cal_ok = 0 | the Xccela command layer works, the read capture window does not: run the eye scan (`PSRAM_TEST.md`), try `W 0A 1xx` tap overrides; the 138K build at CK 90 is the slower cross-check |
| errors concentrated at page ends | the BIST's 1 KB clamp (below) is being bypassed by a manual START_ADDR/LENGTH combination; use 16-word-aligned ranges |
| random errors, cal_map narrow | signal integrity on the new routing (scope CK/DQ at U10); the 138K CK 90 build and the drive-strength sweep (MR0[1:0] via `W 09`) separate board from gateware |

### 1.3 Xccela specifics that the test already accounts for

- **1 KB page wrap.** A linear burst on the APS part wraps inside its 256-word
  column page. The BIST's random-length bursts used to cross page ends; the
  2026-11-27 clamp in `hyperram_bist.sv` (burst ≤ words left in the page)
  fixed 0x27F error words / 150 wraps per 3 passes in simulation to 0. The
  clamp is harmless on a HyperRAM (the a2p25 `hyperram_bist` and
  `psram_test_top_xc` simulations still pass). `hyperram_ports` never crosses
  a page (size-aligned bursts), so the full core needs nothing.
- **Strobe idle.** DQS is Hi-Z through the command phase on the Xccela part;
  the pad pull-down on RWDS (in the `.cst`) gives the controller a defined
  level there. No board part.
- **Latency.** LC 5 is in spec to 133 MHz; LC 4 is legal only to 109 MHz and
  is the stretch experiment, not the baseline. `W 09 {MR4,MR0}` + `W 01 10`
  reprograms both at run time (PSRAM_TEST.md's CR0 sweep, Xccela encoding in
  the `hyperram_ctrl.sv` header).
- **Speed ceiling.** The 3 V APS part is a 133 MHz part. 108 (60K) and 90
  (138K) are inside it; the HyperRAM's 166 MHz headroom is not available.

## 2. Every other point of difference, 1.0a3 → 1.0a5

From the BTB pin-map diff (`a2mega_pinmap_1_0a3.csv` vs `_1_0a5.csv`) and the
a2-mega 1.0a5 netlist. Ball names are identical on both SOMs.

| Signal | 1.0a3 | 1.0a5 | Gateware impact |
|---|---|---|---|
| PSRAM U10 (11 signals) | — | J3.38–90: CS# AA15, CK AB15, RWDS Y16, DQ0..7 V14 V15 W15 V13 T14 AA14 U15 W14 | new; section 1. Five of these balls carried GS nets on 1.0a3 (RESET AA15, DATA_~OE AB15, ADDR_~OE Y16, ~OE W15, RDY_OUT V15, VP W14) |
| GS socket control + data (20 signals) | | **all moved** (data D0..D7 shifted one connector pin; controls re-spread). Address A0..A15, RW (U18), D_DIR (W21) unchanged | `hdl/a2mega_138b_1_0a5.cst` + `hdl/twgs/gs_socket_pins_138b_1_0a5.cst` carry the new balls. The `accel_only` / `accel_probe_138b` `.cst` files still hold the 1.0a3 GS balls — regenerate them from the reference copy before an accelerator build targets a 1.0a5 board |
| LEDs D3/D4 | R14 / P14 (J3.55/57) | D5/D6 via R39/R40 on J3.49/51 = **R16 / P15**; J3.55/57 unconnected | led[2]/led[3] move; D1/D2 → D2/D3 (D15/D14) unchanged |
| WS2812B status LED D4 | — | J2.60 = **J14** (FPGA-driven, VDD +3V3) | new output; port a status driver (the a2n20v2-Enhanced `ws2812` block is the model). Not in top.sv yet |
| BUS_PWR_ACTIVE | — | J1.4 = **V19** (TLV803 on BUS_5V + divider; also Q2's gate) | new input: "Apple II is powered". `top.sv` port `bus_pwr_active` since 2026-11-27 (**`PULL_MODE=NONE`, see §6.1**); the hardware interlock works without it |
| FPGA_BUS_~OE | U21 direct | U21 → Q2 source; Q2 passes it to the transceivers only while BUS_PWR_ACTIVE | same ball, same polarity; transceivers are off whenever the Apple is off regardless of the FPGA |
| FPGA_~RECONFIG | — | J1.61 = N12 (dedicated RECONFIG_N) ← ESP32 **IO38**, 10 k pull-up | dedicated pin, no `.cst` entry. Firmware: section 5 |
| DP AUX pair | G15/G16, on-die pull-downs as bias | same balls behind R35/R36 100 Ω; receiver bias dividers on the board | `IO_PORT dp_aux_p ... PULL_MODE=NONE` (requirement 1(d)); retest AUX idle levels on this board before attributing any oddity elsewhere (the 1.0a3 SBU bleeds were 100 k, not 2 M) |
| DIP switch SW1..4 | J16 F13 F14 F15 | **switch not fitted**; nets reach the BTB as stubs | reads all-off on the pull-ups; GS detection runs in autodetect |
| Clock module / oscillators | Y1, Y2 | removed (the 135 MHz DSC1103 DP refclk stays) | none |
| ESP32_GPIO5 | J2.4 = C20 (SRST dummy) | gone (IO38 is now RECONFIG) | section 5 |
| UART, OSPI, PPO, ESP32_GPIO0..4, HPD, Apple bus, DDR3, DP lanes, refclk, FPGA_DONE, 50 MHz, button | | unchanged | — |
| SBU bleeds R48/R49 | 100 k (BOM erratum) | 2 M | board-only; AUX crossbar now in spec |
| LM66100 CE, VBUS bleed R43 | CE at GND | CE on VOUT (reverse blocking), 10 k bleed | firmware: the vSafe0V check can come back |

### 2.1 Constraint files

The 1.0a3 boards stay in use, so the 1.0a5 constraints are **new files, not
edits**, and each has its own `_1_0a5` project (same source list, only the
`file.cst` line and the output name differ; the `impl/<proj>_process_config.json`
is a copy with its `OUTPUT_BASE_NAME`). The original `.gprj` files still build
for 1.0a3:

| Board rev | 60K core | 138K core | GS reference block | dp_test 60K | dp_test 138K |
|---|---|---|---|---|---|
| 1.0a3 | `hdl/a2mega.cst` (`a2mega.gprj`) | `hdl/a2mega_138b.cst` (`a2mega_138B.gprj`) | `hdl/twgs/gs_socket_pins_138b.cst` | `hdl/dp_test/a2mega_dp_test.cst` (`a2mega_dp_test.gprj`) | `hdl/dp_test_138b/a2mega_dp_test_138b.cst` (`a2mega_dp_test_138b.gprj`) |
| 1.0a5 | `hdl/a2mega_1_0a5.cst` (`a2mega_1_0a5.gprj` → `impl/pnr/a2mega_1_0a5.fs`) | `hdl/a2mega_138b_1_0a5.cst` (`a2mega_138B_1_0a5.gprj`) | `hdl/twgs/gs_socket_pins_138b_1_0a5.cst` | `hdl/dp_test/a2mega_dp_test_1_0a5.cst` (`a2mega_dp_test_1_0a5.gprj`) | `hdl/dp_test_138b/a2mega_dp_test_138b_1_0a5.cst` (`a2mega_dp_test_138b_1_0a5.gprj`) |

The 1.0a5 files are byte-identical to their 1.0a3 parents except for the LED
balls, the AUX pull mode, the DIP-switch and bus-OE comments, the commented
new-signal entries (BUS_PWR_ACTIVE, WS2812B_DIN, PSRAM) and, on the 138K, the
GS block. The dp_test variants carry only the LED balls and the AUX pull mode
(the colorbars bench has no GS port). `psram_test` has no variant: its pins
only exist on 1.0a5. Build results for the `_1_0a5` projects are in section 4.
The `accel_only` / `accel_probe` / `cpu_probe` constraint files still carry
the 1.0a3 GS balls — regenerate them from `gs_socket_pins_138b_1_0a5.cst`
before running an accelerator image on a 1.0a5 board.

## 3. Order of work when the boards arrive

1. ESP32 first, Apple II off, card on the Mac's USB only:
   ```bash
   make -C boards/a2mega/src/a2fpga_esp32 BOARD_REV=105 upload
   ```
   (a clean `build/` if the last compile was another rev — all revs share
   it). The boot banner must say `board rev 105`; `pins` in the CLI (`+++`)
   lists `RECONFIG_N=38 ... SRST dummy=37`. Then WiFi credentials, confirm
   the USB console and the `+++` CLI. **Never start the JTAG bridge from a
   rev-103 image on this board** (section 5).
2. FPGA: `GPRJ=a2mega_psram_test.gprj tools/flash.sh a2mega` (60K) or the
   `_138b` project through the bridge; section 1.2. Record the bench matrix
   row in `PSRAM_TEST.md`'s format (this doc, section 6). `reconfig` in the
   ESP32 CLI reloads the fabric from flash without a power cycle.
3. `GPRJ=a2mega_dp_test_1_0a5.gprj` / `_138b_1_0a5` colorbars to confirm
   DP/AUX on the new front end (AUX pads un-pulled; the 1.0a3 "offset-blind"
   sink class in `adapter_census_results.md` is the thing to retest).
   **Done 2026-11-27 on the 60K** (section 6): Sceptre colorbars + audio
   closed-loop; the Fangor's AUX replies decode with PULL_MODE=NONE; the
   `SCHED_HEX` bench defect found and fixed; EDID-NACK give-up added. The
   Mac cannot share the USB-C with the sink, so the bench is driven over
   WiFi: `tools/fpga_stream.py <ip> <proj>.bin` (an `.fs` converts to `.bin`
   by packing its bit lines, 8 per byte, MSB first — byte-exact against the
   tool's own `.bin`) and telnet port 23 for the telemetry.
4. Full core: `GPRJ=a2mega_138B_1_0a5.gprj` (138K, clean, section 4.3). The
   60K `a2mega_1_0a5.gprj` does **not** close on current main (section 4.3:
   the OSD VRAM → character-ROM address cone in clk_pix and the framebuffer
   issue cone in clk_logic; the 1.0a3 project misses on the same source), so
   a 60K full-core test waits for that structural fix — register
   `vram_data_i` in `osd_text_overlay.sv` and shift the glyph pipeline one
   cycle, then the `framebuffer_1080p.sv` issue compare — under the
   `timing_round2.md` bar (dp_test gate + three rolls of the final source).
   Then the open bench items of `TODO.md`.
5. Then the integration work this board exists for: the PSRAM as a core
   client (slot-side arbiter ADR 0002 / the S7 accelerator memory), BUS_PWR_
   ACTIVE in the reset contract, the WS2812B status LED.

## 4. Build provenance

### 4.1 ESP32 firmware, `BOARD_REV=105`

| | |
|---|---|
| Source | this branch at the commit that adds section 5's fix (`board_pins.h`, `a2fpga_esp32.ino`, `Makefile` on top of `a0fcabeb`) |
| Toolchain | arduino-cli 1.2.2, esp32:esp32 core 3.3.5, FQBN `esp32s3:USBMode=hwcdc,CDCOnBoot=cdc,CPUFreq=240,FlashSize=4M,PSRAM=enabled,PartitionScheme=min_spiffs`, `-DA2MEGA_BOARD_REV=105` |
| Result | compiles clean (0 errors); 1,354,371 bytes = 68 % of the 1,966,080-byte OTA slot; 76,440 bytes static RAM |
| Image | `build/a2fpga_esp32.ino.bin` sha256 `cb27085e4ef4e74066a5b44f916acf971eddf627b50f08c9d506c2fd8e5c2c02`; copies at `~/a2fpga_fw/a2fpga_esp32_a2mega_rev105_cb27085e{,.merged}.bin` |
| Regression | `BOARD_REV=103` and `BOARD_REV=225 DP_TEST=0` recompiled from the same source (the `reconfig` command moved to a pin-keyed `#ifdef` shared by both); `tests/host/run.sh` all pass |

### 4.2 Gateware (psram_test)

Toolchain: Gowin V1.9.12.03 (`/Applications/GowinIDE.app`), `tools/build.sh`,
both SDCs carry the a2mega 0.5 ns setup uncertainty on clk / clk_mem /
clk_mem_90.

| Project | Result (2026-11-27) |
|---|---|
| `a2mega_psram_test` (60K, CK 108), first build | **clean**: 0 setup / 0 hold violations, TNS 0.000 on every clock; Fmax clk 59.9 MHz (constraint 54.0), clk_mem 112.4 (108.0), clk_mem_90 156.8 (108.0). Logic 8836/59904 (14 %), registers 3738, CLS 19 %, BSRAM 2/118. sha256 `1fe74f0d46d07d78754efcd603820358c4726832dedbc86e224b1334442da208` (the image of the first bench run) |
| `a2mega_psram_test_138b` (138K, CK 90), `DLY_DEFAULT 128` (shared top) | **clean**: 0 / 0. sha256 `f1d04c26643b3975…` — in the 138K SOM's flash. Tap 128 is in this die's error band at CK 90 (see section 6), so its `27` reads 9F0D; data path unaffected |
| `flash_rescue_138b` (138K) | the 60K `flash_rescue.gprj` with the device line changed and its own process config (`MSPI: true`); clean. SRAM-load it to chip-erase a 138K SOM whose flash holds a valid image (the JTAG-to-SPI passthrough reads 0xFF on that die until the flash is blank) |
| `a2mega_psram_test` (60K, CK 108), `DLY_DEFAULT 128` | **clean**: 0 / 0, TNS 0; Fmax clk 61.1 (54.0), clk_mem 113.3 (108.0), clk_mem_90 221.0 (108.0). Logic 8921 (+85). `impl/pnr/a2mega_psram_test.fs` sha256 `424584ff82559fd6…` — the image now in the board's flash |
| `a2mega_psram_test_138b` at **CK 100** (first attempt, not kept) | 2 setup violations, both the controller's clk_mem → clk done handshake `i_ctrl/rq_wp_m_1 → i_ctrl/fstate_2 / fstate_1`: slack −0.917 and −0.319 ns against the one-clk_mem-period (10.0 ns) relation, data delay 10.33 / 9.72 ns, under the 0.5 ns margin. Fmax clk 53.9 (50), clk_mem 100.9 (100), clk_mem_90 178.3. This is the cone the `hyperram_ctrl.sv` header describes as already restructured for the a2p25 at 108 MHz; the GW5AST fabric needs ~1 ns more on it than the GW5AT-60B. Decision: run the 138K *test* at CK 90 and leave the controller alone; a 138K integration at ≥100 MHz CK would have to fix this cone structurally (and solve the fractional-54 MHz reference problem first) |
| `a2mega_psram_test_138b` (138K, CK 90) | **clean**: 0 setup / 0 hold violations, TNS 0.000 on every clock, worst setup slack +0.892 ns after the margin; Fmax clk 56.4 MHz (constraint 45.0), clk_mem 97.9 (90.0), clk_mem_90 202.3 (90.0). Logic 8998/138240 (6 %), registers 3778, CLS 8 %, BSRAM 2/340. `impl/pnr/a2mega_psram_test_138b.fs` sha256 `2f852880504ad66301745538b651d1fb7b7645db065bace748d3d99178c4096a` |
| `a2mega_psram_test_138b_casc` (138K, **cascade** CK 90: `clk_pll` fractional 54 → `hr_clk_pll_138b` VCO 1080, ODIV 24/12) | **clean**: 0 / 0, TNS 0. `impl/pnr/a2mega_psram_test_138b_casc.fs` sha256 `3460999e866c63bf…`. Control for the cascade question (same CK as the crystal-direct build) |
| `a2mega_psram_test_138b_casc108` (138K, cascade CK 108 / logic 54, **`HS_RETIME 1`** — `hyperram_ctrl`'s retimed done handshake, +1 clk per transaction, sim-verified in `boards/a2p25/tests` with `HR_RETIME=1`) | **clean**: 0 / 0, TNS 0; Fmax clk 57.2 (54.0), clk_mem 108.07 (108.0), worst slack +0.006 on the controller's own clk_mem write-buffer cone (knife-edge, measurement build). sha256 `eb963871730e75fc…`. Built, not benched: superseded by the row below |
| **`a2mega_psram_test_138b_refclk`** (138K, **CK 108 / logic 54 from the 135 MHz DP oscillator through the SERDES quad**, `HS_RETIME 1`; the quad is instantiated with both lanes idle, DRP idle, only its POR released; registers 0x28/0x29 = refclk / lane-2 word clock counts per ms, 0x2A quad status) | **clean**: 0 setup / 0 hold, TNS 0 on all 7 clocks; Fmax clk 55.1 (54.0), clk_mem 108.04 (108.0), clk_mem_90 205.8, refclk135 204.4, clk_sym 207.5, cm_life 77.0 (66.7). BSRAM 2/340. `impl/pnr/a2mega_psram_test_138b_refclk.fs` sha256 `11c9c5738845ffba…`. **Benched 11-28, section 6** |

### 4.3 Gateware (`_1_0a5` colorbars benches and full cores)

Same toolchain as 4.2 (gw_sh 1.9.12, `tools/build.sh`), source = this commit.

| Project | Result (2026-11-27) |
|---|---|
| `a2mega_dp_test_1_0a5` (60K) | **clean**: 0 setup / 0 hold, TNS 0 on all 5 clocks; Fmax clk50 60.0 (50), clk100 112.1 (100), clk_sym 137.9 (135.0), clk_pix 176.6 (148.5), cm_life 126.2 (66.7). Logic 5800/59904, BSRAM 17. `impl/pnr/a2mega_dp_test_1_0a5.fs` sha256 `eb3742c2eb09bcfc3a5b72cb64f490d67e80570dff0f91e81d7d1e62193a9999` |
| `a2mega_dp_test_138b_1_0a5` (138K) | **clean**: 0 / 0, TNS 0; Fmax clk50 89.1 (50), clk100 100.8 (100), clk_sym 136.1 (135.0), clk_pix 161.1 (148.5), cm_life 84.4 (66.7). Logic 6163/138240, BSRAM 17. `impl/pnr/a2mega_dp_test_138b_1_0a5.fs` sha256 `91687c899f43fd51d4e8733f2e7d80a6f5f7262b484f03f4fcb438b1e4d51dec` |
| `a2mega_dp_test_1_0a5` build 3 (60K; a2p25 ladder settings + `EDID_NACK_GIVEUP` + `SCHED_HEX` 1080p; AUX PULL_MODE=DOWN) | **clean**: 0 / 0; Fmax clk50 67.8, clk100 110.4, clk_sym 144.2, clk_pix 175.8, cm_life 150.1. Logic 6022. sha256 `e250871f4c3ab6f2…` — the image that lit the Sceptre (not kept: PULL_MODE goes back to NONE in build 4) |
| builds 1 and 2 of the same project | clean on timing too (build 1 sha `eb3742c2…` = the row above; build 2 sha `98e1cc43…`); both carried the 720p schedule and showed no picture |
| `a2mega_dp_test_1_0a5` build 6 (committed) / `a2mega_dp_test_138b_1_0a5` build 6 (committed) | both **clean**, 0 / 0. 60K sha256 `20305aca371118fa…`, 138K sha256 `aa930349b91bc1f4…`. = builds 3–5 plus PULL_MODE=NONE and the EDID give-up on timeout; the 60K image is what the Sceptre colorbars and the Fangor rows above were last read on. The 138K image is **untested** (no 138K SOM on the bench today) |
| `a2mega_1_0a5` (60K full core) | **NOT clean — 18 setup violations**, two cones: (a) clk_pix, 8 endpoints, TNS −8.3: `esp32_ospi/osd_vram` BSRAM `DO[7:0]` → `osd_overlay/viderom_a_r` (the OSD text overlay computes `charRomAddr(vram_data_i, …)` straight off the VRAM block-RAM output inside one 6.73 ns period; data delay 7.7 ns, slack −1.1 to −0.98); (b) clk_logic, 10 endpoints, TNS −2.8: `u_framebuffer/packed_width_r → issue_word_r/CE` (`framebuffer_1080p.sv` issue-side compare/subtract, 14 logic levels, −0.19 to −0.38). Fmax clk_pix 127.5 (148.5), clk_logic 52.9 (54.0). Logic 21179/59904, CLS 71 %, BSRAM 104/118. `impl/pnr/a2mega_1_0a5.fs` built but **not committed and not to be flashed** |
| `a2mega` (60K, **1.0a3 constraints, same source — control**) | **also NOT clean — 13 setup violations**: the same `osd_vram DO → viderom_a_r` cone (8 endpoints, −0.61 to −0.89, clk_pix) plus `i_dp/i_pixel_cdc_fifo mem DO → CEB` (3 endpoints, clk_sym, −0.36/−0.38). Fmax clk_pix 131.1, clk_sym 128.5. So the miss is **source drift, not the 1.0a5 pins**: the committed clean 60K build (`c34f7765`, 2026-11-15) predates the audio CDC mailbox (+170 LUT / +387 REG), the slotmaker and OSPI growth (+83 / +66 LUT) and the S7 merges; the core is now at 71 % CLS and the OSD VRAM read cone, always within the roll spread, no longer fits. The control's outputs were discarded (`git checkout` of `impl/pnr/a2mega.*`, its report and the resource snapshot) so the last clean 60K bitstream stays on record |
| `a2mega_138B_1_0a5` (138K full core) | **clean**: 0 setup / 0 hold, TNS 0 on all 10 clocks; Fmax clk 118.8 (50), clk_logic 58.6 (56.25), clk1x 81.3 (81.0), clk100 101.4 (100), clk_sym 135.8 (135.0), clk_pix 152.3 (148.5), cm_life 121.7 (66.7), clk_gs 134.5 (110.0); worst reported slack +0.039 (DDR3 IP wr_fifo, clk1x), +0.042 clk_sym — the usual 138B knife-edge, one placement only (the durability bar is three rolls of the final source). Logic 29447/138240 (21 %), CLS 38 %, BSRAM 131/340. `impl/pnr/a2mega_138B_1_0a5.fs` sha256 `7a3f95515ddc12a8950caa1c05edd94f00e93a91ef611999b6590af4f2dba30e` |
| **`a2mega_138B_1_0a5_psram`** (138K full core on the **PSRAM spine**, 11-28: `hdl/a2mega_psram_spine_defines.v` sets `A2MEGA_PSRAM_SPINE` + `A2MEGA_NO_DDR3`; the top keeps the DDR3 IP, sequencer and arbiter under those switches for the accelerator build, which sets only the first) | **clean on the first roll**: 0 setup / 0 hold, TNS 0 on all 10 clocks; Fmax clk_logic **57.5 (54.0 — INTEGER now, not 56.25)**, clk_mem 109.6 (108.0), clk_mem_90 453, clk100 103.4 (100), clk_sym 136.0 (135.0), clk_pix 148.9 (148.5), cm_life 86.4 (66.7), clk_gs 110.2 (110.0); worst slack +0.018 (gs_socket hold_samples, clk_gs), +0.020 (overlay, clk_pix) — the usual 138B knife-edge, one placement. Logic 24884/138240 (18 %), regs 18843, CLS 29 %, **BSRAM 89/340** (DDR3 core: 131). Clocks: `i_hr_pll` (hr_clk_pll_138b 2/16/20+10) on `dp_refclk_w` = `i_dp.refclk_out` = the quad's `FABRIC_CMU_CK_REF_O` (new `refclk_o`/`refclk_out` ports on `transceiver_bank_gowin` / `dp_transmitter`, constant 0 on other PHYs); no board PLL, no USB/DDR3 PLL. Memory: `i_hr_ctrl` (PROTOCOL 2, DLY_DEFAULT 128, HS_RETIME 1) + `u_hr_ports` (hyperram_ports_if) on the same seven `ddr3_mem_ports`, a2p25 priorities (DOC 0, shadow read 1, shadow write 2, GLU 3, FB write 4, FB read 5, debug 6), baseline DOC through doc_fetch_cache. SDC `hdl/a2mega_138b_psram.sdc`, cst `a2mega_138b_1_0a5_psram.cst` (PSRAM balls live). `impl/pnr/a2mega_138B_1_0a5_psram.fs` sha256 `b5137c5d95aaa556…` |

The first attempt at all four failed in PnR with `CM2031 csr file should be
specified`: a cloned `.gprj` has no `.gprj.user`, and that file is where the
SERDES `.csr` sidecar is registered (now in `docs/gotchas.md`; the four
`_1_0a5.gprj.user` files are force-tracked like their parents).

Both psram_test logs carry one `PR1014` warning (the 50 MHz oscillator on V22 reaches the
PLL over generic routing — V22 is the EMCCLK ball, not a GCLK input; the
full core's `clk_pll` has the same input) and, on the 138K, two `EX3791`
truncation warnings inside Gowin's own `pll_init.v`.

## 5. ESP32 firmware: what 1.0a5 changed on the module

**Done 2026-11-27:** `board_pins.h` has `A2MEGA_BOARD_REV 105` (the 1.0a3
block shared, `PIN_SRST` → IO37, `PIN_FPGA_RECONFIG_N 38`, `PIN_BOOT_BTN 0`),
the `reconfig` CLI command is keyed on `PIN_FPGA_RECONFIG_N` instead of the
a2p25 revision, and the Makefile has a `BOARD_REV=105` branch (1.0a3 module
and `min_spiffs` partitions, rev flag only). The default stays 103 for the
1.0a3 cards on the bench. The build record is in section 4.

From the 1.0a5 netlist (U6 pads), against `board_pins.h` revision 103:

| ESP32 pin | 1.0a3 (rev 103) | 1.0a5 | Action |
|---|---|---|---|
| IO38 | `PIN_ESP_GPIO5`, consumed as `PIN_SRST` — the USB-JTAG bridge's TRST dummy (`a2fpga_jtag.cpp` sets it OUTPUT and routes `USB_JTAG_TRST_IDX` to it) | **FPGA_~RECONFIG** (10 k pull-up) | **Was the blocker; fixed in rev 105.** Driving TRST onto RECONFIG_N reconfigures or holds the FPGA every time the bridge starts. Rev 105 moves the TRST dummy to IO37 (ESP32_GPIO4, J2.5 = ball A21, unused by every `.cst`) and defines `PIN_FPGA_RECONFIG_N 38` as an input; the `reconfig` CLI command pulses it low open-drain style (reload from flash, useful after an FPGA self-update) and nothing ever drives it high |
| IO0 | — | S2 (boot button to GND) | `PIN_BOOT_BTN 0` in rev 105 (read only): held after boot = USB device mode, as on the a2p25 |
| EN (CHIP_PU) | — | S1 reset button, R26 pull-up | none |
| IO45 | unconnected | unconnected | keep refusing it (VDD_SPI strap) |
| IO26 | unconnected | unconnected | internal flash on the MINI-1, unusable |
| everything else | | **identical** to rev 103: I2C 1/2, FUSB INT 3, INT_N 4, PPO 5–10, OPI 11–18/21/47, GPIO0–4 = 33–37, JTAG 39–42, UART 43/44, VBUS_SRC_EN 46, FPGA_DONE 48 | the Makefile's rev-103 flash settings carry over |

Also on the firmware side: the WS2812B is FPGA-driven (no ESP32 pin), the
DIP switch is gone (if the firmware ever read it through the OSPI, it reads
all-off), and the LM66100 rewiring means VBUS now reads 0 V with the port
empty, so the vSafe0V check removed during the 1.0a3 phantom-VBUS saga can be
restored.

## 6. Bench record

### 6.1 Power-path interlock (BUS_PWR_ACTIVE → Q2 → FPGA_BUS_~OE): VERIFIED 2026-11-27

New on 1.0a5 and in series with every bus transceiver, so a fault here would
have made the board unusable in a slot: U18 TLV803 watches the slot's 5 V
rail and drives BUS_PWR_ACTIVE (J1-4 / ball V19, R76/R77 divider); Q2
(BSS138, gate = BUS_PWR_ACTIVE, source = the FPGA's `a2_bus_oe` on U21, drain
= FPGA_BUS_~OE with R22 4.7 k pull-up) passes the FPGA's enable to the
74ALVC164245 transceivers only while the Apple II is powered. The transceivers'
B side, the level-shifter bias and U16 now sit on BUS_5V (the Apple-off
back-feed rework, review items 4c/13).

| What | Evidence | Status |
|---|---|---|
| Supervisor asserts, Q2 conducts, enable reaches the transceivers with the Apple on | The 138K full core (which drives `a2_bus_oe` low unconditionally, as on 1.0a3) boots the IIgs, serves Disk II and HDD, decodes the $C029 writes and plays Total Replay — every one of those is bus traffic through the transceivers, so the whole chain U18 → Q2 → ~OE is working | **PASS** |
| USB-first power-up ordering | The card was powered and configured (USB from the Mac / the hub) before the IIgs was switched on, then the machine booted normally: the card coming up ahead of the machine did not break the reset contract on this board | **PASS** (one run) |
| Apple-off isolation (transceivers disabled while the card is USB-powered and the machine is off) | Not measured: no probe on the bus pins today. Inferred only from the machine booting cleanly afterwards | **owed** — DMM/scope on a bus pin with the card on USB and the Apple off |
| BUS_PWR_ACTIVE as a gateware input (V19) | **Added 2026-11-27** (Ed: it is the best indication that the computer is off): `top.sv` port `bus_pwr_active`, two-flop synchroniser + ~1.2 ms level filter; the "machine alive" view the ESP32 and the socket auto-arm use is now `PHI1 running AND rail present` (with Q2 disabling the transceivers the PHI1 input floats, so activity alone was never proof); window reg **0x2F** = {present[7], /RESET[3], alive[2], raw[1], filtered[0]}; firmware `status` prints `SLOT POWER: ON/OFF … A2 CLOCK: … A2 /RESET: …` and the main loop logs `A2: SLOT POWER ON/OFF, CLOCK RUNNING/STOPPED` on every change (visible in the telnet tee; `spireg 0x2F` reads it raw). The 1.0a3 `.cst` files pull the (unconnected) ball up so those cores keep the old behaviour. `a2_bus_oe` is left constant — Q2 is the enable gate | **VERIFIED 2026-11-27 evening** on the no-pull build (sha `d3f7d415…`, next row): IIgs off, card on Mac USB → `SLOT POWER: OFF (raw 0)  A2 CLOCK: STOPPED  A2 /RESET: RELEASED`, reg 0x2F = **0x88**; IIgs on → `SLOT POWER: ON (raw 1)  A2 CLOCK: RUNNING  A2 /RESET: RELEASED`, reg 0x2F = **0x8F** (present + /RESET + alive + raw + filtered; two reads a second apart). The first bench (PULL_MODE=DOWN) had FAILED — next row |
| ⚠ **V19 must have NO pull** (`PULL_MODE=NONE`) | The first port build set `PULL_MODE=DOWN` (copied from the board-review template). With it, reg 0x2F read **0x88 with the IIgs on AND off**, the IIgs screen stayed black and the card never saw the bus ("we have somehow taken the bus offline with this build" — Ed), while the build without the port had run Total Replay in the same machine minutes earlier. Schematic (`fpga_som_btb0`): the supervisor is a **TLV803E** = open-drain active-low (TI SLVSES2J), VDD = BUS_5V, trip 4.38 V; its output node has 22 K to BUS_5V and 33 K to GND, so "power good" = output released = **a 3.0 V divider with a 13 kΩ source**, and that one node is both Q2's gate and V19. The FPGA's weak pull-down loads it below the LVCMOS33 VIH (reads 0) and leaves Q2's gate near its threshold (bus offline). Fix: `PULL_MODE=NONE` on V19 in both `_1_0a5` csts; rebuilt the 138K core | **CONFIRMED 2026-11-27 evening**: the rebuilt 138K core (0/0 violations, sha `d3f7d415…`) reads 0x8F with the IIgs on and 0x88 off (row above); the main-loop tee logged `A2: SLOT POWER ON, CLOCK RUNNING` at power-up; with the Anker hub back on the card the IIgs picture is back (Ed confirmed on screen; reg 0x3E = 0x03, link + video live; PD `DP-ACTIVE`, HPD 1). ⚠ **Cable orientation:** the first hub orientation after the Mac session gave a no-signal black screen — PD stuck in `SOURCE-WAIT-REQUEST`, every Source_Caps a transmit fail (trace `TXFL 00/01/02`, FUSB302 Status0a RETRYFAIL set, no RX SOP) even after a virtual replug; flipping the plug cured it instantly. Same symptom as the Fangor (§DP bench). **Root-caused the same night (firmware, not board):** with the hub plugged the failing way and the FUSB302 toggle engine disabled by hand (telnet `fusb 0x08 0x02`), Rp on both pins measured **CC1 = BC_LVL 00 (Ra, the captive cable's VCONN side) and CC2 = BC_LVL 10 (a termination — not open)**, while STATUS1A `TOGSS` had settled to "SRC on CC1". The DRP toggle stops on any pull-down below vOpen, Ra included, and the driver took its CC1 answer at face value and sent BMC into the Ra pin. Fix in `usbc_port.c`/`fusb302.c`: after a source-side settle, toggle OFF, measure both pins, use the one with Rd; Ra-only → quiet re-toggle (host tests T13-T15). ⚠ measuring with CONTROL2.TOGGLE still set reads 0x00 on both pins (the first fix build did exactly that and attached nothing). Telnet gained `fusb [reg [val]]` and a two-line `u` dump. The 60K/1.0a3 Fangor 'orientation dependence' is presumably the same. **CONFIRMED 2026-11-27 ~21:45 (fw build 21:37):** hub plugged the failing way → `PD: DP-ACTIVE SRC/DFP`, **CC2**, HPD 1, MUX 1, reg 0x3E = 0x03, SWITCHES0 0xD8 (TX/measure CC2, VCONN on the Ra pin CC1), stick + keyboard enumerated. Minor, noted: after an esptool upload the ESP32 can miss the Mac in its 5 s device-first window and go USB-host (no serial console until a power cycle). Getting the build onto the card cost two detours worth knowing: (1) the WiFi stream to the configured 138K died at `ERASE TIMEOUT AT BLOCK 0x01000` **after erasing block 0**, so the SOM no longer configured at power-up (DONE low) → `GPRJ=flash_rescue_138b.gprj tools/flash.sh a2mega --sram`, `FR … E:D` on the serial tee, then the plain Mac flash verified first try; (2) the ESP32 decides its USB role once, 5 s after boot — booted with the hub attached it stays a host and ignores a Mac plugged in later until S1 (EN) is tapped or the card is power-cycled |

### 6.2 Bench table


| Date | Board / SOM | Bitstream | `27` | cal_map / tap | passes | words | err words | err bits | `19` | notes |
|---|---|---|---|---|---|---|---|---|---|---|
| 2026-12-30 21:00-22:12 | **BOARD #2**, ROM 01 IIgs, USB Ethernet uplink | **`a2mega_138B` with the accelerator's clock at 115 MHz (57.5 MHz steps): `c4b6f64f`, farm 3 of 3, run 3 (seed 20261230191611, sha256 `a1cf9430…`)** flashed over Mac USB, the loader pinned to serial 90:DA:72:49:CE:08 because a second card was on USB, IIgs off; write + verify 3 min 22 s, exit 0, first attempt; it replaced 20261227234040 (105 MHz) | — | — | — | — | — | — | — | **55.44 MHz in BenchmarkV2 at the first cold start, and a clean desktop.** One run in the program's whole ticks: 18 / 50 / 25 / 84 / 88 / 68 = 333 ticks against 365.0 at 105 MHz, x 1.096, the clocks' 115 / 105. Stamp 20261230191611 read back; `gs trace` word 12 `2CEC057E` (the gateware reports 115.00 MHz), word 8 `01017EE8` (one ROM copy, version byte 01, sum 7EE8); `gs`: ACCEL FAST, mode 9A, out_extra 0, 0 stalls, 0 BE trips, verify 0 (the verify counts compare in paced mode only, and count reads of the ROM image only). No dashes (Ed), with the address issued 3.3 to 4.1 ns earlier than at 105 MHz. The card's firmware predates the change and prints PHI2 4.5 % long. At 22:10 over telnet: `gs accel slow` for 21.5 s (mode 8A, about 52 M paced socket cycles) and back to fast, both verify counts still 0 (ROM-image reads; card RAM's count, word 30, was not read); then **20 ROM recopies from fast mode** by hand (`gs set 29 0x33`, `0x3B`), 20 of 20 with the copy count +1, sum 7EE8 and mode 9A, no stall; `gs accel go` gave the bring-up back to the firmware. Not yet run: warm resets, a cold start with USB in, a soak; and the committed build of record itself (the merge with main, placed 23:41 to 23:54, run 2), which adds the SuperSprite's menu change to what this card ran: with it, the DisplayPort link coming up and the SuperSprite under the menu. Detail in [gs_socket_s7_accel_only_build.md](gs_socket_s7_accel_only_build.md), section 3s |
| 2026-12-06 15:24-15:50 | **BOARD #2**, ROM 01 IIgs, hub + stick | **`a2mega_138B_1_0a5_psram_accel_fb` build of record on main df1f4d31 (boot-video fix, PR #52) = 91aec8ed (seed 20261206144623, PR #53, farm 2 of 3 clean)** flashed the plain way (Mac USB, serial 90:DA:72:49:CE:08 checked, IIgs off; write + verify ~5 min, exit 0) | 0x8F | — | — | — | — | — | — | **The FAR_BRAM core on the integrated main benchmarks the same as 12-05: 50.53 MHz.** Overlay stamp 20261206144623 on screen; `gs accel` FAST mode 9A, `gs` out_extra 0 (issue delay 0), 0 stalls over 416 M socket cycles. BenchmarkV2 five runs: 20.0 / 55.2 / **27.2 / 91.6** / 96.0 / 74.6 = 364.6 ticks, **50.53 MHz**, 185.6 % — the 12-05 fb core at delay 0 gave 364.6 / 50.52 (27.6 / 91.2), so the two SANE tests trade 0.4 within run noise and the total is identical. This core carries everything that landed after the 12-05 fb build: the rb timing work's CE-copy split in the accelerator (F65C816 CEX 7, mcode EN_B, the broker's near-memory read enable on an eighth CE copy, f5292df3), the registered socket mode bits (gs_cfg_r), the video-bank OSD, the SHR droop fix and the boot video — none of it costs a cycle. Context: the morning's rb core 12718b70 (ROM_BRAM, far RAM on the DDR3, stamp 20261206093226) gave ten runs 19.8 / 55.4 / 28.7 / 96.7 / **97.9** / 74.6 = 373.1, 49.61 MHz — float / Gamm = the 11-29 ROM_BRAM core (28.3 / 95.2) plus the issue-delay-0 cost (0.4 / 1.4), as expected for that variant, but Fibonacci 97.9 is 1.8 ticks over every earlier core (96.0-96.3). On the fb core Fibonacci is 96.0 again, so the 1.8 is the rb core's own (far RAM on the DDR3 under the new issue point), not the CE-copy change. The fb core stays the benchmark core; rb is the video-first core |
| 2026-12-05 16:00-16:45 | **BOARD #2**, ROM 01 IIgs, hub + stick | `a2mega_138B_1_0a5_psram_accel_fb` 5f49ad0d, same session as the row below (warm, no reload) | 0x8F | — | — | — | — | — | 0x23 = 0 | **The issue-point A/B/A settles the SANE gap: the dashes' fix IS the 0.4 / 1.4 ticks.** `gs set 2 <n>` at runtime, accelerator FAST throughout, 0 stalls. Leg A (delay 1 = every build before 12-04, one run): 20 / 55 / 28 / 90 / 96 / 74 = 363, 50.54 MHz. Leg B (delay 0, the power-up default, five runs): 19.8 / 55.2 / 27.6 / 91.2 / 96.2 / 74.6 = 364.6, 50.52 MHz — float / Gamm 27.6 / 91.2 reproduce the morning's ten-run 27.6 / 91.5 to tenths. Leg A again (delay 1, five runs): 19.8 / 55.4 / **27.2 / 89.8** / 96.0 / 74.4 = 362.6, **50.76 MHz** = the accelerator-only card's 27.2 / 89.8 / 50.75 exactly. So the full core's spine costs nothing on the bus: the whole SANE delta is the socket address, R/W and bank byte reaching the FPI one sequencer clock (~9 ns) earlier, which the FPI answers with cycles it had run (wrongly) fast before — the same cycles whose writes it dropped from the shadow. And at delay 1 the Launcher transition came up with **blotches over the whole desktop** (Ed: 'massive amount of dashes'), far beyond the 30-40 dashes counted on 12-04/05; at delay 0 the identical transition dumped clean at 14:35. Delay 1 is a lab setting only; delay 0 restored (out_extra 0) at the end. The remaining 0.6 / 0.2 ticks to the GS Turbo's rounded 27 / 91 are therefore the price of the writes the Mega II must see; the structural comparison before the A/B found the accelerator in the full core identical to the card's (same gs_accel parameters, 105 MHz, 324/81 MHz DDR3, a private 2-port arbiter with nothing else on the DDR3 in the PSRAM-spine build) |
| 2026-12-05 14:10-14:35 | **BOARD #2**, ROM 01 IIgs, hub + stick | **`a2mega_138B_1_0a5_psram_accel_fb` = FAR_BRAM benchmax, build of record 5f49ad0d (seed 20261205133049)** flashed the plain way over the glitch session's instrument core (verify clean), `g` reload, stamp 20261205133049 read back | 0x88 → 0x8F with the IIgs on | 0x1E; PSRAM eye `tap 76 map 000FFFFF 20 bins arrival 8/1` | — | — | — | — | 0x23 = 0 | Ladder to FAST unaided: mode 9A, ROM copy 1 sum 7EE8, verify 0, E0/E1 copy built, 126 DDR3 banks, speed reg 82; socket out_extra 0 (the dashes' fix at power-up), 0 stalls, 0 hold mismatches; link 0x03, SHR desktop up. **BenchmarkV2 ten runs: 20.00 / 55.10 / 27.60 / 91.50 / 96.00 / 74.80 = 365.0 ticks, 185.6 %, 50.42 MHz average** — float 27.6 and Gamm 91.5 against the accelerator-only card's 27.2 / 89.8 (its far set exactly) and the ROM_BRAM core's 28.3 / 95.2; total 4.4 ticks under the rb core, 26 under the GS Turbo's 391. Best full-core number so far. **Dashes check after the benchmark-to-Launcher transition: CLEAN** — SHR rows 100-199 dumped from the HyperRAM shadow (`shadow_dump.py`, 368 s): 0 zero bytes flanked by the $DD dither on both sides (the dashes' signature; the 968 zeros in the dump are the open Eject/Initialize dialog's and the Launcher window's white interiors), render unbroken. First full-core build with the fix benchmarked AND transition-clean |
| 2026-12-05 13:30-13:52 | build farm (M1 Ultra), no hardware | **`a2mega_138B_1_0a5_psram_accel_fb` = FAR_BRAM benchmax on the merged source + the `A2MEGA_SLOTCAP` gate** (3e352d42: the slot-capture instrument built only in the `_rb` core), 3 rolls, Place 2 / Route 1, nothing pinned, CPU cap 4200 s | — | — | — | — | — | — | — | **3 of 3 clean (0/0)**, PnR CPU 842 / 875 / 949 s, every roll's PSRAM write-pin check PASS (slow tDS 2.820 / tDH 1.791, fast 1.878 / 2.744 — the rb figures; clk_mem_w on PBR1+PBR2 in all three, harmless under CK_MODE 1). Margins (clk_sym / clk_pix / clk_gs / clk_logic / clk_mem): roll 1 +0.095 / +0.270 / +0.016 / +0.831 / ≥+1.33; roll 2 +0.020 / +0.000 / +0.026 / ≥+1.39 / +1.130; roll 3 +0.015 / +0.103 / +0.002 / +1.317 / +0.640. **Build of record = roll 1 (seed 20261205133049, sha256 `5f49ad0d…`, Created 13:49:49)**, logic 25 %, CLS 44 %, BSRAM 248/340; it carries the dashes' fix (issue delay 0 at power-up), the PHY CK_MODE 1 and `gs type`. Not durable by the +0.5 ns rule (the DP symbol encoder, the pixel path and the fast-core cone sit at hundredths, as every accelerator roll); UNFLASHED — board #2 is with the glitch session |
| 2026-12-05 12:58-13:25 | build farm (M1 Ultra), no hardware | `a2mega_138B_1_0a5_psram_accel_fb` on the bare merge of `claude/slot-capture-instr-ebd18e` (5fc5c50f: dashes fix, PHY CK_MODE 1 + pin check, slot-capture scoreboard, `gs type`), 3 rolls, same options | — | — | — | — | — | — | — | **0 of 3**: 113 / 123 / 93 setup violations, clk_gs worst −1.616 / −2.097 / −1.566, clk_sym −0.74 / −0.40 / −0.79, clk_logic −0.56 / −0.08 / +0.07. Cause = the slot-capture instrument, built unconditionally: +2,600 LUT / +1,600 REG over the 11-29 build of record (u_slotcap_check 1286 / 1100, the ESP32 window-58 mux +526, apple_bus +225 / +158, apple_memory +213 / +101) displaced the accelerator's near-memory → core and microcode cone (103 / 95 / 91 endpoints at `g_line.g_nb.nmem`, AddrGen −1.57, MCode −1.58) and pushed the DP SERDES / encoder paths to the 0.5 ns margin. Fix = the `A2MEGA_SLOTCAP` define (next row). Benches on the merged source before the farm: slot-capture 23 cases, socket Sim 1, broker program suite (296 rows incl. b105_2t) all PASS |
| 2026-12-05 00:05-00:40 | 138K SOM, board #2, in the IIgs socket (ROM 01) | `a2mega_138B_1_0a5_psram_accel_rb` roll 1 (sha `cfa365c0…`, source 16a203af) + firmware 240ded13 | — | 0x1E, tap 80, bins 0-20 | — | — | — | — | — | **Where the posted bank-01 writes are lost: at the socket-to-FPI handoff, by issue timing.** Four identical transitions (y/n prompt → Launcher), counters cleared at the prompt: gs window 2 = 1 (the issue point of every build before) NOT_SEEN 345 then 476, RW_LATE 21 then 7, dashes on the desktop (30-40 by Ed's count); window 2 = 0 (address/R/W/bank byte one sequencer clock ≈ 9 ns earlier) NOT_SEEN 0 twice, RW_LATE 0, clean desktop (SHR rows 100-199 dump unbroken). M2B0_WRONG 0 in all four. Section 8 has the datasheet numbers |
| 2026-11-27 | 1.0a5 #1 (ESP32 MAC 90:da:72:49:cd:88), GW5AT-60 SOM (idcode 0x1481b) | `a2mega_psram_test` CK 108, `F0` = 5053006C, sha256 `1fe74f0d…`, loaded to SRAM | **0001930D** on the cold start; **9B0D** (6 of 8) / **9F0D** (2 of 8) after `reconfig` reloads and on the SRAM-loaded run — Xccela detected, det_fail 0, AP Memory; MR2 bits 2-3 mis-captured by the pre-calibration detect read at tap 0 (in this board's error band, see the eye scan); datasheet MR2 = 0x93 | `20` = FFFFFC00, `21` = 0071A4A4: tap A4 calibrated and live, arrival 17, cal_ok, init_done | 446 (`1B` = 0x1BE) before the eye scan, then 0 errors again after it | 0x377FE440 (932 M) | 0 | 0 | 0 (`1A` timeouts 0) | **PASS — first run of the Xccela controller on hardware.** USB power only, Apple II off. Eye scan (`W 08 400008`, 64 reads/tap): errors at taps 0–72 (0x3ED…0x400 of 0x400 words to tap 64, 0x51 at 72), **clean 80–248** = the boot pass map exactly; the window runs to the end of the tap range (note per PSRAM_TEST.md: capture phase near the high edge, ~1.05 ns from the error edge at tap A4). LED 1.5 Hz throughout except the 6 Hz during the scan. `22` = 00004008, `23` = 143F9BCF |
| 2026-11-27 | same board, same SOM | `a2mega_psram_test` rebuilt with `DLY_DEFAULT 128` (sha256 `424584ff…`), 4 SRAM loads then flashed (`OFL_GW5A_SRAM_FIRST=1`, verify clean) | **0001930D** on all 4 loads | `21` = 0071A4A4 on all 4 (calibration unchanged) | 0x17 at the read, 0 errors on each load | | 0 | 0 | 0 | Confirms the detect-read theory: with the first probe read at tap 128 (inside the clean window) MR2 reads the datasheet 0x93 every time; at tap 0 it read 9B/9F on 8 of 9 boots. Datasheet v4.0 tables 9-11: MR2[7] good die, [4:3] device ID 10 = gen 3, [2:0] 011 = 64 Mb. **Owed in `hyperram_ctrl`:** re-read the ID after calibration (the boot probe's `xc_id_ok` checks only MR1[4:0] and MR2[2:0], so a bad first tap can pass with a wrong ID or fail a good part) |
| 2026-11-27 | same board, 60K, `a2mega_dp_test_1_0a5` build 1 (AUX PULL_MODE=NONE, 1.0a3 ladder settings) | **Fangor USB-C monitor** (CC1, VDO 00000405, pin C) | — | — | — | — | — | — | — | PD `DP-ACTIVE`, HPD/MUX up. **AUX replies DECODE for the first time on this monitor** (`E:` counting every status line; on 1.0a3 it was `E:00` forever). Ladder loops presence → D0 → `edid_addr` (D:35) → error: the monitor **I2C-NACKs the EDID address write** (`R:4`), and the ladder had no NACK exit in the EDID states (only a DEFER budget). No picture |
| 2026-11-27 | same, build 1 | **Anker USB-C hub, DP→HDMI converter** feeding the Sceptre's HDMI input (CC2, VDO 00000C05, pins CD; caps `O:14C2` = the hub class's 2 lanes). Logged as "Sceptre" during the session; Ed clarified at the end that every colorbars pass today went through the hub, the direct USB-C→DP cable path was not retested | — | — | — | — | — | — | — | Link trained closed-loop: `D:2E`, `C:0177`, `HLVC:111x`, `R:0`, symbol-error counters `SE0/SE1 = 8000` (valid, 0 errors), ADJUST `A:0022` honoured. **Black screen; DPCD 0x205 SINK_STATUS `K:02` = no valid stream.** Same on build 2 (a2p25 ladder settings, PULL_MODE=DOWN) |
| 2026-11-27 | same | hub → Sceptre HDMI, **control: the September bitstream `a2mega_dp_test.fs` (sha 232c81f1, the 1.0a3 census image), converted to .bin and streamed** | — | — | — | — | — | — | — | **Colorbars + audio.** Board exonerated; the regression is in the bench source since 2026-09-02 |
| 2026-11-27 | same | hub → Sceptre HDMI, build 3 = build 2 + `SCHED_HEX("video_sched_1080p_2l.hex")` (sha `e250871f…`) | — | — | — | — | — | — | — | **Colorbars + audio, `K:03`.** Root cause: commit 10111926 (2026-09-03) switched the bench to the packer's schedule ROM without naming the 1080p schedule, so the ROM carried the module default 720p walk under a 1080p stream — a stream the sink cannot decode on a link with zero errors. Every `a2mega_dp_test*` project from 09-03 to today had it; the shipping cores never did (`top.sv` names the hex) |
| 2026-11-27 | same, build 3 (PULL_MODE=DOWN) | **Fangor** | — | — | — | — | — | — | — | **Blind again**: `E:00`, `D:02`, `T:000F` — the 1.0a3 signature. Build 1 (PULL_MODE=NONE) decoded it. On this board's bias network the pad pull-downs move the receiver's operating point enough to lose the Fangor's small-swing replies; the Sceptre's full-swing AUX trains either way. Verdict: **1.0a5 AUX pads = PULL_MODE=NONE** (the board review was right; the a2p25 copy was wrong) |
| 2026-11-27 | same, builds 4–6 (PULL_MODE=NONE, a2p25 ladder settings, `SCHED_HEX`, `EDID_NACK_GIVEUP` on NACK / malformed reply / **reply timeout**) | **Fangor** | — | — | — | — | — | — | — | Replies decode again (`E:` counting). The EDID exit now works: `U:40` (edid_giveup) and the ladder reaches `read_sink_count` (D:0C) — but stalls there: `T:000F` timeouts and **every decoded reply header reads 0x4x** (`R:4`; an ACK is 0x00), so no native read ever completes. Not a stuck sink (Fangor power-cycled: same), not the crossbar (`f` both ways: same). Classification: **AUX offset-marginal on 1.0a5** — the receiver sees this monitor's small-swing replies (1.0a3 saw nothing) but decodes them with a stuck bit; the Sceptre's full-swing replies decode cleanly on the same pads. Lever = the AUX bias network values (R35/R36) on the next rev, or a different IO_TYPE if one exists at 3.3 V bank; see `adapter_census_results.md` for the 1.0a3 "header-only" class (Cable Matters VMM7100) |
| 2026-11-27 | **138K SOM** (GW5AST-138, idcode 0x1081b) on board #1 | `a2mega_psram_test_138b` CK 90, `F0` = 5053005A, sha256 `f1d04c26…` (DLY_DEFAULT 128 build) | **00019F0D** — MR2 bits 2-3 mis-captured AGAIN: on this die at CK 90 the probe tap 128 is inside the error band (see cal_map), so a fixed probe tap is wrong by construction → the post-calibration ID re-read in `hyperram_ctrl` is required, not optional | `20` = FF80003F (clean bins 23-31 and 0-5 = taps 184-255 wrapping to 0-47), `21` = 0071D8D8: tap **D8**, arrival 17, cal_ok, init_done | 0x37 at the read, 0 errors throughout | 0x073D16A4 (121 M) | 0 | 0 | 0 (`1A` 0) | **PASS at CK 90.** Eye scan (64 reads/tap): clean 192-248 and 0-8, soft fringe 16-56 / 168-184, hard 64-168 → ~0.4 ns to either fringe from D8; narrower than the 60K's window at CK 108. SOM flash was NOT blank (a 1.0a3 S7 accel core booted; the ESP32 saw its OSPI link). With `OFL_GW5A_SRAM_FIRST=1` the passthrough read 0xFF (loader: "block protection is set") and the failed attempt wedged the ESP32's USB (replug needed); the same happened again with the psram_test image in flash. **Ed: the S7 work flashed this die for weeks with the plain `tools/flash.sh`** — so the failing variable is the SRAM-preload mode on the 138K (the 08-20 note already said keep-SRAM wedges this die's TAP), not the die. Recovered both times by erasing from inside the fabric with the new `flash_rescue_138b.gprj` (SRAM load, `FR J:EF4017 … E:D`), after which the blank chip flashed first try. **Rule: 138K = plain `GPRJ=… tools/flash.sh a2mega`; 60K blank chip = `OFL_GW5A_SRAM_FIRST=1`** (its plain flash raced the auto-boot scanner twice) |
| 2026-11-28 | 138K SOM, board #1 | `a2mega_psram_test_138b_casc` **cascade CK 90** (`F0` = 5053005A, sha `3460999e…`), SRAM load | 0001930D | `20` = FFFE0000 (clean bins 17-31 = 15 bins, the crystal-direct build had 15: 23-31 + 0-5), `21` = 0071C0C0: tap **C0**, arrival 8/1, cal_ok | 0x10D, 0 errors | 0x0357E6FF (56 M, 15 s) | 0 | 0 | 0 | **PASS**: the fractional-54 reference through a second PLL costs no calibration width at CK 90. The eye scan was not completed: the ESP32's USB-serial endpoint stopped passing bytes mid-session (device still enumerated, FPGA still reporting over the telnet mirror; replug at the Mac = the known recovery, SRAM image lost). Superseded by the next row before a retry |
| 2026-11-28 | 138K SOM, board #1 | **`a2mega_psram_test_138b_refclk` CK 108 / logic 54 from the 135 MHz DP oscillator via the SERDES quad** (`F0` = 5053006C, sha `11c9c573…`), SRAM load | 00019B0D (pre-cal probe-tap misread of MR2 again: 9B for 93; the command layer is fine) | `20` = 07FFFFF0 (**clean bins 4-26 = 23 bins**), `21` = 00717878: tap **78** (120), arrival 8/1, cal_ok, init_done | 0x10D/0x20D/0x30D, 0 errors | 0x391FE370 (958 M words, 308 s) | 0 | 0 | 0 (`1A` 0) | **PASS at CK 108 on an integer clock.** `28` = 00020F57 = **134 999 /ms**: the quad's `FABRIC_CMU_CK_REF_O` is the 135 MHz oscillator, continuously, with only the fabric POR released; `29` = 134 999 /ms (the idle master lane's TX word clock: the QPLL locked on it too); `2A` = 1C (por_n, PLL lock, lane-2 PLL lock). **Eye scan: clean taps 40–184 (152 taps = 19 of 32 steps), error ramp only at the extremes** (32:42, 192:1, 200:7 … 248:544); calibrated tap 120 sits at the centre. For comparison the 60K SOM's CK 108 eye from the crystal PLLA was taps 80–248 (168). Decision of record (Ed, 11-28: no further board turn is possible, and CK must not go below the a2p25's 108): **the 138K core references its HyperRAM PLL from the quad; the fractional 54 is never a reference**. The DP core already instantiates this quad, so the full core gets the clock for free from the IP's unconnected `refclk_o` port |
| 2026-11-28 night | **BOARD #2** (ESP32 MAC 90:da:72:49:ce:08), **138K SOM** (GW5AST-138, idcode 0x1081b, pulled from a 1.0a3 card with its old image still in flash) | fw rev 105 built 21:21:51 (bin sha `e9d82626…`) uploaded over USB first (a blank ESP32-S3: esptool found the chip once the port was left alone — a serial probe of mine held it during the first attempt); then `a2mega_psram_test_138b_refclk` (sha `11c9c573…`) SRAM-loaded | **0001930D** — the probe tap 128 read MR2 correctly on this board | `20` = 01FFFFF8 (**clean bins 3–24 = 22**), `21` = 00716C6C: tap **6C** (108), arrival 8/1, cal_ok, init_done | 0x20D, 0 errors | 0x04270CAD (69 M) before the eye scan; the post-eye soak read was lost: the ESP32's USB side wedged right after the eye scan (device enumerated, no bytes, bridge LIBUSB_ERROR_IO) — the second time today (board #1, same point) → replug; **firmware item: USB CDC/JTAG dies under the eye script's rapid forwarded traffic**. After the replug: **`a2mega_138B_1_0a5_psram` (sha `b5137c5d…`) flashed the plain way, JEDEC EF4017, verify clean; boots: DONE high, OSPI link UP (A2FP), `DDR3: CALIBRATED (retries=0 seq=0x1E)` = HyperRAM up and calibrated, slot power off.** Board #2 is where board #1 stood before its machine test: the IIgs run (picture, ProDOS from the stick, SHR + DOC) is owed | 0 | 0 | 0 | **PASS at CK 108 on the quad reference.** `28` = 00020F59 = 135 001 /ms, `29` = 135 002 /ms (QPLL locked), `2A` = 1C. **Eye: clean taps 24–176 (160 taps; board #1: 40–184 = 152)**, calibrated tap 108 at the centre. Gotcha repeated: `openFPGALoader --detect` through the bridge resets the ESP32, which then misses the Mac and goes USB host (card off the bus) — replug; detect once, then flash without detecting |
| 2026-11-28 late | **BOARD #2** in the TWGS IIgs, Anker hub + stick on the card, `a2mega_138B_1_0a5_psram` (sha `b5137c5d…`) from flash | telnet **192.168.232.198** (board #1 is .5). Board #2 had no WiFi credentials at first (no console while the ESP32 is USB host with the hub attached); Ed set them over the USB serial console (`wifi <ssid> <psk>`) and the card joined the LAN with the machine running. `spireg 0x2F` = **0x8F** (slot power on, clock running), `0x3E` = **0x03** (link + video live), `PD: DP-ACTIVE SRC/DFP`, CC1, HPD 1, MUX 1, census = the Anker hub (VDO 00000C05, pins C/D, HBR2 x2) | — | — | — | — | — | — | — | **RUNS THE IIgs: Total Replay boots from the stick and plays (Ed: "up and running Total Replay")** — the second board reaches the same point as board #1 on the identical bitstream, so the PSRAM spine at CK 108 / logic 54 from the quad reference is good on two SOMs and two boards. `z` with Total Replay running (Disk II tracks being served): **VIDDBG MODE 01 FB 14 OVFL 00 RD 00, C029 WRITES 3, VGC HSYNC 0 STALE 0, SHADOW DROPS 0** — clean. SHR graphics confirmed on board #2 too (Ed, on screen); DOC audio on board #2 not separately listened for |
| 2026-11-29 ~00:30 | **BOARD #2** in the ROM 01 IIgs (the accelerator machine, card in the CPU socket adapter), hub + stick | **`a2mega_138B_1_0a5_psram_accel` = the PSRAM-spine full core WITH the S7 accelerator** (roll 5, sha `98b5933e…`, stamp 20261128195451) flashed the plain way over the spine core with the IIgs off and the card on the Mac (serial 90:DA:72:49:CE:08 checked first; EF4017, verify clean, first attempt), reloaded over telnet `g` | — | — | — | — | — | — | — | **Boots on USB: stamp 20261128195451 read back, HyperRAM calibrated (0x24 = 1E), DDR3 sequencer 0 retries (the DDR3 IP calibrated first shot), socket telemetry hold_samples 0x005A = the accelerator signature with mode 00.** Machine on → the firmware ladder ran by itself for the first time on a FULL core: `ACCEL: WAITING FOR /RES HIGH 2000 MS → COPYING THE ROM (TRY 1) → ROM IMAGE VALID, SUM 7EE8 → CARD MEMORY AT THE MACHINE'S PACE → THE SAME WITH THE COPY OF E0/E1 → FAST`; `gs accel`: mode 8A, rom copies 1 sum 7EE8, verify 0, e0/e1 copy built whole verify 0, **expansion memory: DDR3, ready, 126 banks**, speed rules on and PACED BY THEM NOW (speed register 02 = CYAREG bit 7 clear → rule 1), stalls 0, hold_mismatch 0; HDD1.HDV mounted, slot power 0x8F, link + video 0x03, `z` FB 14 OVFL 00 STALE 0 SHADOW DROPS 0 (video soft switches 02 = HIRES). First time the accelerator, the PSRAM spine, the DDR3 card memory and the DP output all run together on one die. **Ed: booted (Total Replay), Control Panel speed Fast.** The 02 is software: Total Replay is 8-bit software that drops a IIgs to normal speed, and rule 1 then paces the card by design; `gs accel rules off` for ~35 s → **mode 9A (FAST card memory), stalls 0, hold_mismatch 0, telemetry 0x9A5A**, speed register seen flipping 02 → 82 (software toggling CYAREG bit 7, replica tracking it) → `rules on` → back to 8A. Socket cycle rate ~1.2–1.5 M/s either way (far + I/O traffic). The full core runs the accelerator's fast path on hardware. **Then Ed booted BenchmarkV2 (speed bit set by the software): mode 9A with the rules ON, speed register 82, socket cycle rate 2.62 MHz (62 % high) = the far/I-O traffic of the fast core, stalls 0, hold_mismatch 0 throughout.** ⚠ Telnet `spireg 0x5F/0x4F` cannot read the socket window: the firmware ladder's poll rewrites the select register between two telnet commands (reads back 01, data FF) — a steps/s figure needs a `gs accel` field that reads telemetry word 0 under the link lock (firmware item; `gs_accel_word()` already does the atomic read). **🏆 BenchmarkV2 (TML Pascal, one run, 52.5 entered, Ed's screenshot ~01:00): accelerated ticks sieve 20 / sort 56 / float 30 / Gamm 102 / Fibonacci 96 / integer 75 = 379 total; program's Actual MHz 52.13 / 52.20 / 42.85 / 40.32 / 53.06 / 52.61, AVERAGE 48.86 MHz.** **Reference = the accelerator-only card's last run (Ed's screenshot, 5 runs averaged, same base-pass figures 153.40 / 422.60 / 168.20 / 560.40 / 733.40 / 517.20, so the columns compare directly): 19.80 / 55.20 / 27.20 / 89.80 / 96.20 / 74.60, Actual MHz 52.66 / 52.96 / 47.26 / 45.80 / 52.95 / 52.89, average 50.75.** Full core vs that: sieve, sort, Fibonacci, integer within a tick (one run vs five); **floating point 27.2 → 30 (+10 %) and Gamm 89.8 → 102 (+14 %)**, average 50.75 → 48.86 (−3.7 %). Those two tests are the far-memory ones (SANE in ROM, bank 00/01 data): the accelerator-only build held banks 00/01 + the ROM image in block RAM, the full core reads them through the DDR3 queue (FAR_DDR), and the longer far read shows there and nowhere else. Against the AppleSqueezer GS Turbo's published 22/62/27/91/107/82 = 391 ticks: 379 total, ahead on four tests, behind on the two float tests (27 → 30, 91 → 102). **Ten-run average on the full core (Ed's screenshot): 19.90 / 55.50 / 30.10 / 102.00 / 96.10 / 74.50, Actual MHz 52.39 / 52.67 / 42.70 / 40.32 / 53.01 / 52.96, average 49.01** vs the accelerator-only card's 19.80 / 55.20 / 27.20 / 89.80 / 96.20 / 74.60 = 50.75: the four near-memory tests agree to 0.3 tick, the two far-memory tests cost +2.9 and +12.2 ticks. Deterministic, not placement: PnR never changes a cycle count; the far read is the DDR3 round trip through gs_accel_exp instead of the 2-clk block-RAM far memory. Ed's 11-11 goal (exceed 48 MHz by any margin) is met on the full core (49.01 over ten runs); timing not yet durable (+0.5 ns bar). **Follow-up built the same night: `a2mega_138B_1_0a5_psram_accel_rb` = the same core with gs_accel `ROM_BRAM` (commit 05c3fddc: the ROM 01 image back in its 64 block RAMs, banks 00/01 and the rest still on the DDR3; broker `far_x` keeps ROM reads off the expansion queue; the ROM copy writes block RAM; bench 325/325 incl. 41 new hd_/id_ runs). Farm round: 3 rolls / 3 CLEAN (0/0) under Place 2 / Route 1 in ~18 min wall each (PnR CPU 7-8 min — the DDR3-only far path was the slow placer case, not the ROM blocks): roll 1 clk_gs +0.021, roll 2 +0.113, roll 3 +0.261 / clk_pix +0.039 / clk4x +0.155. Build of record = roll 3, seed 20261128225607, sha `11bec917…`, BSRAM 184/340. Gauge = the benchmark's float (30.1) and Gamm (102.0) ticks vs the accelerator-only card's 27.2 / 89.8** |
| 2026-11-29 ~11:00 | **BOARD #2**, ROM 01 IIgs, hub + stick | **`a2mega_138B_1_0a5_psram_accel_rb` (ROM_BRAM, roll 3, sha `11bec917…`, stamp 20261128225607)** flashed the plain way over the roll-5 core (IIgs off, card on the Mac, serial 90:DA:72:49:CE:08 and 0x2F = 88 checked first; write + verify clean, first attempt), telnet `g` | — | — | — | — | — | — | — | Stamp 20261128225607 read back, 0x24 = 1E, 0x23 = 0 retries, hold_samples 90. **IIgs on → ladder unaided to FAST again: rom copies 1 sum 7EE8 verify 0, e0/e1 copy built whole verify 0, DDR3 126 banks, mode 9A under BenchmarkV2, 395 M socket cycles stalls 0 hold_mismatch 0, PHI2 2.589 MHz.** 🏆 **BenchmarkV2 ten runs (Ed's screenshot, same base pass 153.40 / 422.60 / 168.20 / 560.40 / 733.40 / 517.20): 19.80 / 55.40 / 28.30 / 95.20 / 96.10 / 74.60 = 369.4 ticks, Actual MHz 52.66 / 52.77 / 45.42 / 43.20 / 53.01 / 52.89, AVERAGE 49.99 MHz.** vs the DDR3-only core (378.1, 49.01): float 30.1 → 28.3, Gamm 102.0 → 95.2, the four near tests unchanged to 0.1 tick. vs the accelerator-only card (370.8, 50.75): float 27.2 → 28.3 (+1.1), Gamm 89.8 → 95.2 (+5.4) = the bank 00/01 traffic still on the DDR3; the ROM blocks bought back ~60 % of the far-memory loss. Total ticks now BELOW the accelerator-only card's own figure (369.4 vs 370.8) and 21.6 below the GS Turbo's 391 (ahead on five tests, behind only on Gamm 91 vs 95). Next lever if wanted: banks 00/01 back in block RAM too (64 more blocks, BSRAM would be 248/340; the slow placer case of rounds 1-2 was the full 128-block far set, so this needs its own farm round). Durability (+0.5 ns on every clock, 3 rolls) still last, on the final source |
| 2026-11-29 08:45-10:13 | build farm (M1 Ultra), no hardware | **`a2mega_138B_1_0a5_psram_accel_fb` = FAR_BRAM, the benchmax variant** (commit 188dd411: both far memories back in block RAM, 128 blocks, the accelerator-only card's memory map; define `A2MEGA_GS_ACCEL_FAR_BRAM`, no RTL change, bench b105_2t), farm round 5: 3 rolls, Place 2 / Route 1, nothing pinned | — | — | — | — | — | — | — | **Roll 3 CLEAN 0/0** (seed 20261129084456, sha `7dc8ec53…`, every clock above constraint: clk_gs +0.064, clk_pix +0.041, clk_sym +0.144, clk_mem +0.198, clk100 +0.250, clk_logic +1.227; place 9 min / route 17 min CPU), rolls 1 and 2 missed (13 and 50 setup: fast-core and DP-symbol cones, roll 2 the controller and ESP32 link too; routing 23 and 49 min). The 128-block far set that killed rounds 1-2 in routing phase 1 routes under the full core's options; yield 1/3 vs 3/3 for ROM_BRAM. BSRAM 248/340. Build of record installed (`impl/pnr/a2mega_138B_1_0a5_psram_accel_fb.fs`), UNFLASHED; gauge = float and Gamm vs the accelerator-only card's 27.2 / 89.8 (expected: equal, the far set is now identical) |
| 2026-11-29 afternoon | **BOARD #2**, ROM 01 IIgs, hub + stick, `a2mega_138B_1_0a5_psram_accel_rb` (sha `11bec917…`, stamp 20261128225607) | **Desktop dashes investigation** (session eager-austin-96ed49; scratch tools: a HyperRAM shadow dumper over telnet `spireg` + the debug reader regs 0x34-0x3B, SHR byte offset o → word `0x60000 + (o>>3<<2) + 2 + (o&1)`, lane `o[2:1]`; a 640-mode renderer; a telemetry word reader) | — | — | — | — | — | — | — | **Symptom:** after BenchmarkV2 returns to the System 6 Program Launcher, short black dashes on the desktop dither, static, counters clean (SHADOW DROPS 0, STALE 0, HSYNC 0, OVFL 0, stalls 0, hold_mismatch 0). **Shadow dump of the dashed screen = the picture byte for byte; every defect byte is 0x00** (the launcher's screen clear landed, the desktop fill's 0xDD at those bytes did not), 1-3 bytes wide, no lane pattern, banded by time (rows 143-156 and 180-196 one run, 167-195 another), **every one in rows ≥ 103 = bank 01 / E1 `$6000-$9FFF`**; the dialog (drawn later) and rows < 103 never. Composite (the machine's own VGC): no dashes. **Three-way:** accelerator OFF (S6 passthrough, cold boot) → none; FAST + `gs accel slow` (paced) → none; FAST → dashes, worse with `gs accel rules off` (so neither the speed rules nor a mode switch). **Synthetic streams that are clean in fast mode** (0 lost of 32000, shadow dump counted): Monitor byte moves into E1 in text mode and in SHR/linear mode; a 16-bit `STA $E12000,X` loop (two consecutive socket writes per store); main-bank hires fill (8160/8160). **The one path that fails:** `STA $012000,X` 16-bit from bank 00 with `$C035` = `$00` or `$16` (GS/OS's value, telemetry word 9 = shadow 16 cyareg 82 sltromsel E0 state 0D): E1 gets `$2000-$5FFF`, **never `$6000-$9FFF`**, in fast AND paced mode, on the composite too; the card's E0/E1 copy lacks them as well (`E1/6010` = 00); posted-write counter (telemetry word 2) over three runs of a `$016000,X` loop: +19961 in 67 s = background only, vs +65655 in 49 s for the same loop at `$012000,X` (= 46848 posted + background) → **the card does not post 16-bit indexed stores to 01/6000-9FFF, while a Monitor byte store `1/6000:AA` does reach E1/6000 (seen in the slot-captured shadow)**. Verilator bench T29 (added: the same loop, shadow $16, `broker_test.s`) **passes** on the board's configuration (b105_2h, fast/paced/native): the RTL forwards them, the hardware does not. **Afternoon, second half:** the card's own bank 01 holds the loop's bytes (`1/6010`, `1/8000`, `1/3000` = FF; `0/6010`, `0/8000` = 00): the local store is right, only its forwarding is lost. **Passthrough control (accelerator OFF, cold boot to ROM BASIC, `C035:16`, Monitor move `1/6001<1/6000.9CFFM`): composite flat red = the FPI shadows bank 01 $6000-$9CFF under $16; the card captured all of it** (20 rows dumped: 1600/1600 odd bytes FF, the even bytes the HyperRAM's power-up 0xAA with 146 single-bit deviations = never written; the DP picture looked like garbage because the move ran with linearize off, so the card holds it in the non-linear layout and the linear view interleaves it - the same trap voids every Monitor-move-before-`C029:C1` result of the morning, in both directions). **Paced mode, linear on, Monitor byte move `1/6001<1/6000.60FFM`: shadowed and captured** (row 102 bytes 65-95 = FF). So byte stores to 01/6000+ forward in every mode; the 16-bit `STA long,X` to 01/6000+ forwards in none (fast: not posted; paced: not shadowed), while the same instruction to 01/2000-5FFF forwards, and under $16 both halves depend on one decode term. **Hypothesis (narrowed, not proven): timing margin on the accelerator's address path, not logic** - the indexed long store is the core's slowest address computation, the SDC gives core -> step register (`ea_r`) two clks and `ea_r` -> registered decode (`aq_*`) two more, the rb build's clk_gs closes by a few hundredths of a ns (Fmax 105.547 vs 104.998 in the roll-3 report), a path that always misses for the slowest form misses sometimes for QuickDraw's forms = the dashes; zero-delay simulation cannot see it (T29 passes). **Test that decides it:** the same core with clk_gs at 100 MHz (or the roll with the most clk_gs slack), then the three Monitor lines above in SHR/linear mode and the launcher transition: both clean = timing; the loop still black = a logic/synthesis divergence to hunt with the socket trace (the runaway trigger `gs trig` is the only one that does not clobber the request registers 29/31). **~13:30, the decider for the dashes (byte level):** posted-write counter across one benchmark → launcher transition: +~73000 in 34 s = the clear, the desktop fill and the dialog all go through bank 01 with shadowing (posted writes), and the dashes respect the dialog's clip (Ed), so they are born in the desktop-region fill. Third capture: 681 zero bytes, e.g. E1/7809-780B, 7812-7813, 781C-781D (row 140, right of the dialog). Monitor `E1/7800.781F` with E0/E1 reads from the card's copy (mode 9A): DD at every one of them; with reads from the socket (request 0x0B, mode 98): the **motherboard has DD there too**; composite: no dashes (third time). **So for a dashed byte the card forwarded the store (its copy has it), the posted write reached the Mega II, and only the card's slot-side capture of that cycle into the HyperRAM shadow failed: the dashes are a CAPTURE-side defect, separate from the forwarding defect** of the 16-bit `STA long,X` loop (which the card never forwards: copy empty, machine empty, counter flat). Lead for the dashes (Ed): a posted write issued by the PHY has slot-bus timing (address/data/M2B0/M2SEL vs the card's `apple_bus` sampling points) unlike a native CPU write, and in the launcher it is often followed at once by a different socket cycle (E1 read, I/O), which the clean synthetic posted loop never produced; a probe or the trace build decides it. Oddity to look at: the socket read differed from the copy at E1/7800-7803 (machine `00 C1 DD DD`, copy `FC 00 FF C1`) and 781C-781F (machine `DC F0 FF FF`, copy `DD DD DD DD`). Machine left in FAST, copy, rules on. **SHR titles on this card, afternoon (Ed):** Arkanoid clean, but it runs with shadow $1E (every shadow bit set: draws straight into E1, no posted writes for its picture, so it cannot show this defect); **Bugs clean with shadow $16 and the posted-write counter climbing ~45 000/s: posted writes at full game rate are captured without loss**, so the launcher's loss needs an ingredient the game lacks (disk I/O around the fill, or QuickDraw's region-fill cycle sequence); Finder control not available as planned: a fresh GS/OS runs with shadow $1E (SHR shadowing off, the desktop drawn straight into E1, posted counter idle); the $16 at the launcher is left behind by BenchmarkV2, which enables SHR shadowing, and only then does the launcher's redraw go through bank 01 - which is why everyday GS/OS never shows the dashes. Marble Madness runs with $1F (no posted picture); A2Desktop sets CYAREG 02 and runs paced. **Fourth benchmark → launcher transition of the day (after a power cycle and new GS/OS files on the stick): shadow $16, fast, launcher appears with NO dashes** - three dirty transitions, one clean, so the trigger is intermittent even in its best-known form; the posted-write counter moved 5-12 000/s during the launcher's own activity. Conclusion of the session: a marginal slot-side capture of posted-write cycles, to be located with the capture counters (proposed) rather than more unguided bench runs. Side quest spun off: console keyboard injection via the accelerator (branch `claude/accel-keyboard-inject-8e9b76`, commit 5007c001, unflashed) |
| 2026-11-29 evening | **BOARD #2**, ROM 01 IIgs, hub + stick, **`a2mega_138B_1_0a5_psram_accel_rb` slot-capture instrumentation build, roll 3 (seed 20261129154042, sha `1a3b73a5…`, 0/0 violations, clk_sym +0.011 / clk_gs +0.047 ns)** + fw 105 `167db7bf…` flashed by Ed (card on the Mac, IIgs off; verify clean) | **Single-pixel garbage on the card's video, composite clean** (Ed's screencap: BenchmarkV2's SHR 640 menu with off-colour dots sprinkled over the picture, glyph bits chipped); survives a cold power cycle (card USB out). Core answers: stamp 20261129154042, accelerator FAST mode 9A, verify 0, e0/e1 copy whole; `z`: MODE F1 FB 14 OVFL 00 RD 60, HSYNC 0 STALE 0, SHADOW DROPS 0 (reg 0x74 = 0); `slotcap`: SEL 1727818 E1 174882 PUSH 174882 NOSEL 1364015 LATE 0, POSTED 14634 | — | — | — | — | — | — | — | **The dots are IN the HyperRAM shadow, deterministic, on one byte lane and two DQ bits.** SHR lines 0-39 dumped twice 136 s apart (`shadow_dump.py`): 0 differing bytes; the render (`shr_a.png` in the session notes) shows the dots in the dump. Over the 26 rows with a dominant byte: 233 single-bit deviations, **228 cleared** (should be 1, is 0) vs 5 set; **bit 6 = 137, bit 7 = 88**, other bits 8; **byte offset mod 8 = 0 or 1 in 229 of 233** = HyperRAM byte lane 0 of words +2/+3 in the LINEARIZE layout = DQ6/DQ7 of one beat of the burst. A slot-capture data error cannot be lane-selective (the lane is an address bit, the data path one 8-bit flop set), so this is the PSRAM PHY of this roll; E1 == PUSH and LATE 0 say the capture itself lost nothing. **PnR compare with 11bec917's report: `clk_mem_w` (108 MHz HyperRAM clock) on PRIMARY quadrant PBR1 only there, on PBR0 + PBR1 here** (clk_mem_90_w PBR1 alone in both): part of `i_hr_ctrl` landed in PBR0, away from the HyperRAM bank's ODDR/IDDRs, with inter-quadrant clock skew on the DQ ODDR data paths that the analyzer does not flag (no DQ path among the 400 worst; clk_mem worst +0.67). No bench exercise was run on this core; Ed flashes 11bec917 back. Next: a roll of the same source with clk_mem_w on one quadrant and ≥ +0.5 ns on every clock, else a placement constraint keeping `i_hr_ctrl` beside the HyperRAM bank (section 8) |
| 2026-11-28 | 138K SOM, board #1 | **`a2mega_138B_1_0a5_psram` full core on the PSRAM spine** (sha `b5137c5d…`, section 4.3), flashed the plain way over the psram_test SRAM image (erase SRAM, write, verify: first attempt) | USB power only, Apple II off, Mac on the port | — | — | — | — | — | — | — | **Boots on USB:** DONE high, **OSPI link UP (A2FP)**, slot table read (SLOTS 0 0 3 5 2 4 6 1), `status` → `DDR3: CALIBRATED (retries=0 seq=0x1E)` = {hr reset released, HyperRAM PLL locked, init done, **cal_ok 1, rd_err 0**}, read timeouts 0; GS-socket module waiting for the machine clock, Apple /RES released. The whole chain quad POR → `FABRIC_CMU_CK_REF_O` → `i_hr_pll` lock → controller calibration works with no DP link and no machine. Then **in the IIgs (TWGS machine, slot card only) through the Anker hub with the stick: picture, boots from the card's disk images, Total Replay from the stick RUNS** (Ed: "appears to be running fine"); telnet `z` during play: `FB 14 OVFL 00`, `VGC STALE 0`, `SHADOW DROPS 0`, HDD and Disk II serving. Then an **SHR title with DOC audio: picture clean to the eye, audio plays** (Ed). `z` over ~1 min of SHR (`MODE E1`, `C029 LAST C1`): `FB OVFL 00` throughout, `SHADOW DROPS 0`, **`VGC STALE` 0–9 per frame** (nonzero in about half the samples; typical 1–5) — above the a2p25's 0–2 after its DOC-cache fix, well under the 6–32 of the visible-smear case. Most plausible sources: `HS_RETIME` (+1 clk per transaction, off on the a2p25) and the Xccela PROTOCOL 2 timing (first full core on that path; the a2p25 runs PROTOCOL 0 on an Infineon part). Logged as the spine's baseline; levers if it ever shows: FB read burst length (8), VGC preemption of a burst in the arbiter. **All seven ports exercised: the PSRAM spine passes on the 138K.** |
| 2026-11-27 | 138K SOM, board #1 | `a2mega_dp_test_138b_1_0a5` (sha `6bbcf0a2…`, PULL_MODE=NONE, a2p25 ladder settings, SCHED_HEX, EDID give-up), in flash (second rescue erase, then `OFL_GW5A_SRAM_FIRST=1` on the blank chip) | **Anker hub → HDMI → Sceptre** (CC1, VDO 00000C05, pins CD) | — | — | — | — | — | — | — | **Colorbars.** `D:2E`, `HLVC:111x`, `C:0177`, `R:0`, `K:03`, `SE0/SE1 = 8000` (0 errors), `O:14C2`, `U:48` (EDID abandoned via the hub's DEFER budget), ADJUST `A:0022`. First DP picture from the 138K die on a 1.0a5 board |
| 2026-11-27 evening | 138K SOM, board #1, **full core** `a2mega_138B_1_0a5` | **Fangor DIRECT (VDO 00000405, pin C, monitor sources VBUS) — PICTURE.** Ed's datapoint: the Fangor shows nothing when the card attaches first; after a **Mac** has driven it once, re-attaching the card gives a picture (the full core, 1.0a3 ladder settings, no EDID give-up). Telnet: PD `DP-ACTIVE SNK/DFP`, CC2, HPD/MUX up; core DP regs `0x3E = 03`, `0x3F = 24`, caps regs 0 ("no DPCD read this session" = the core does not expose them). So the monitor's AUX behaviour is **state-dependent**: cold / after its own power cycle it answers late and with marginal levels (this afternoon's 9-of-9: header 0x4x, EDID write past the 400 µs window), after a Mac's session it answers cleanly enough for our closed-loop ladder. The Mac leaves the sink in some state our D0 write does not (power/link/EQ configuration that persists until the monitor sleeps or power-cycles). **Ed: the a2p25 behaves the same way** — it would not bring up a cold Fangor either; after the MacBook Pro had driven it, the a2p25 lit it, then the 1.0a5 a2mega did. Two boards, two AUX front ends, one monitor state: this is the sink, not the 1.0a5 AUX network. It probably also explains part of the 1.0a3 census's "blind" class, which was never tested after a Mac session. Next: compare what the Mac sends at attach (an AUX capture, or the sink's DPCD after a Mac session via the bench build's `O:`/`X:` fields) with our ladder's attach sequence; the bench image can then try the missing write(s) |
| 2026-11-27 night | 138K SOM, board #1, full core; **ESP32 fw build 21:37 (CC Ra/Rd fix, commit 8e6a9d80)** | **Anker hub, BOTH plug orientations → picture. Fangor DIRECT, BOTH plug orientations → picture** (Ed, from cold, no Mac session) | — | — | — | — | — | — | — | **The Fangor's 'offset-marginal / state-dependent' story is RETIRED.** Every failing Fangor and hub attempt today was the FUSB302 toggle settling on the cable's Ra pin (§6.1, firmware), which depended on plug orientation — the 'after a Mac session it works' pattern was the plug going back in the other way round. One firmware bug, two sinks, two boards (the a2p25 runs the same usbc_port.c and showed the same symptom; port the fix). Remaining Fangor facts that still stand: I2C EDID NACK (EDID_NACK_GIVEUP) and the late reply drain |
| 2026-11-27 | 138K SOM, board #1 | **`a2mega_138B_1_0a5` full core** (sha `7a3f9551…`), flashed the PLAIN way onto the chip holding the colorbars image: JEDEC EF4017, RDSR 00, write + read-back verify first attempt (the 138K flashing rule confirmed) | USB power only, Apple II off, Mac on the port | — | — | — | — | — | — | — | Boots: DONE high, **OSPI link UP (A2FP), DDR3 CALIBRATED retries=0**, slot table read (SLOTS 0 0 3 5 2 4 6 1), GS-socket module waiting for the machine clock, Apple /RES released (no media). Then **in the IIgs (the TWGS machine, slot card only, no socket cable) through the Anker hub: boots to the IIgs screen, ProDOS from the USB stick, Total Replay running.** Telnet: DISK1/DISK2.DSK and HDD1.HDV mounted RW from the stick, `SLOTS 0 0 3 5 2 4 6 1`, `A2: RESET RELEASED`, Disk II track reads, `C029 WRITES 23` (GS auto-detect), `VIDDBG MODE E3 FB 34 OVFL 00`, PD `DP-ACTIVE SRC/DFP` (card sources VBUS to the hub), MUX/HPD up. Side notes: `GS SOCKET: SLOT RESET HIGH + DELAY - ARMED` — the socket module auto-arms with no cable attached (harmless here; the reason the socket machine comes second and in listen mode); the hub's RTL8153 Ethernet fails `NO HOST CHANNELS` (the ESP32-S3's 8-channel budget, known). **The 1.0a5 slot side — level-shifter rework, interlock, relocated LEDs — passes with the full core** |

## 7. Typing on the IIgs from the console (`gs type`, 2026-11-29)

Bench work on the accelerator (fills of bank E1, machine-language snippets
entered as hex, `CALL -151`) needed many Monitor lines typed on the IIgs
keyboard while everything else was driven over telnet. On the accelerator
cores built from this day on, the console types them:

```
:                         (line mode)
gs type CALL -151\r
gs type 300:A9 00 8D 00 C0 60\r
gs type -p 200 E1/2000<E1/2000.3FFFM\r
gs kbd                    (queue status; `gs kbd flush` empties it)
```

How it works: the ESP32 pushes key bytes into a 16-deep queue in the gateware
(`hdl/twgs/gs_kbd_inject.sv`, OSPI window indices 56 push / 57 status+flush,
the connector's clock). The queue offers one key at a time to the accelerator
(`gs_accel.sv`, its own clock: level + acknowledge toggle). While a key is
offered, a read of `$C000` in a bank where I/O is live (00/01 with I/O
shadowed, E0/E1) hands the core that key with bit 7 set instead of the
socket's byte, and an access of `$C010` (read or write, the strobe clear)
takes it, after which the next key is offered. The socket cycle itself still
runs on every one of those accesses, so the machine's own strobe logic, the
ADB micro and the slot bus see them as before; only the byte the core takes
changes (one mux at the broker's second pad-sample flop, selected by a
register decoded from the registered address a clock after the issue - the
speed rules' pattern, nothing on the request path). With nothing queued every
byte is the socket's, so the real keyboard works as before, and a key the
machine itself has is read and taken as ever. I/O is a socket cycle in every
mode, so it works paced and fast alike; without the accelerator running the
CPU the keys just wait in the queue (`gs type` then times out with the count
and says so). Only `$C010` takes a key, not `$C011-$C01F` (the IIe clears the
real strobe on those too, but the video firmware reads them between
keystrokes, which would eat the next queued key).

Bench: `boards/a2mega/hdl/twgs/sim/kbd/run_gs_kbd_sim.sh` - gs_accel with the
queue against the S2-S6 socket model, native / paced / fast: twelve queued
keys read in order and taken one each, pass-through of the socket's `$C000`
and `$C010` bytes with the queue empty, the machine's own key, a key arriving
while the program polls; every access counted on the socket, verify 0 in
paced mode.

Build of record: `a2mega_138B_1_0a5_psram_accel_rb` stamp 20261129103343, sha256
`b50b56e0…`, Place 2 / Route 1, 0 setup / 0 hold, every clock above its
constraint (clk_gs 106.28 vs 105.00 MHz, clk_logic 54.39 vs 54.00, clk_pix
152.08 vs 148.50, clk_sym 135.18 vs 135.01: thin, as the rb rolls before it;
not the +0.5 ns durability bar). The queue costs 110 LUT / 136 REG on
`clk_logic`; `u_acc` +6 LUT / +14 REG, BSRAM 184/340 unchanged. Firmware
BOARD_REV=105: 1,357,055 B (69 % of the slot), 0 warnings. Owed: the bench
try on board #2 (flash the core, `make BOARD_REV=105 upload` or OTA the
firmware, `gs type CALL -151\r` with the accelerator in fast mode, and watch
the Monitor prompt take it).


## 8. Slot-capture instrumentation and the console's `screen` (2026-11-29 evening)

The desktop-dashes verdict of the afternoon (section 6.2, "Desktop dashes
investigation") left the card's slot capture as the suspect: posted-write
cycles (bank-01 stores the accelerator forwards to the socket and the FPI
shadows into E1) that the card's bank-01 copy and the motherboard's E1 both
held, but the HyperRAM video shadow did not. `apple_bus.sv` samples the
address and /M2SEL at ADDR_COUNT (18 clocks into PHI1), M2B0 at the Q3 fall
in PHI1 and the data at DATA_COUNT (15 clocks into PHI0); `apple_memory.sv`
qualifies the write with `!m2sel_n` and `E1 = aux | m2b0`. Which of those
samples loses the cycle is what this build measures:

- **Gateware**: sticky 24-bit counters of the slot WRITE cycles in
  $2000-$9FFF, and two "last cycle" captures, read through a 24-byte
  sub-window on OSPI window index 58 (write 58 = byte index, write 0x80 =
  clear; read 58 = byte, read 59 = index). The layout is in
  `esp32_ospi_connector.sv` and `ESP32_CONSOLE.md`. In one line: `SEL`
  (M2SEL seen at the address sample) ≥ `E1` (M2B0 or aux) ≥ `PUSH` (into the
  shadow FIFO); `NOSEL` (/M2SEL high at the address sample, the cycle dropped
  before apple_memory) and of those `LATE` (/M2SEL low again at the data
  sample); the last write in $6000-$9FFF seen with M2SEL but not E1 (a posted
  bank-01 write whose M2B0 the Q3-fall sample missed would land here, with
  {M2B0, aux, LINEARIZE, /M2SEL@data, M2B0@data}, data and address); the
  last NOSEL write the same way. Against the accelerator's posted-write count
  (telemetry word 2): every posted write must be one SEL, one E1 and one
  PUSH. A deficit in SEL with NOSEL/LATE growing = the /M2SEL sample; a
  deficit between SEL and E1 = the M2B0 sample; E1 = PUSH = posted with
  nothing missing in the counters = the loss is in the data sample (the
  0xAA fill below shows that as wrong bytes, not missing ones) or behind the
  FIFO in the HyperRAM write. The plain register space 0x00-0x7E is fully
  allocated (0x7F is the XFER opcode), hence the sub-window rather than
  registers beside 0x70-0x78; `accel_only_top.sv` ties the window to zero.
- **Firmware** (BOARD_REV=105): `screen` prints the IIgs text page (40 or
  80 columns, page 1 or 2, screen codes decoded to ASCII) out of the video
  shadow through the debug reader regs 0x34-0x3B, so an agent reads the
  Monitor's answers instead of decoding bytes; `slotcap [clear]` prints the
  window-58 block with the posted-write count on the same line; `z` appends
  the same two lines. `gs type` unchanged from section 7.
- **Bench**: `broker_test.s` T30 = posted bank-01 writes ($C035 = $16)
  followed at once by an E1 read and by an I/O read, 8-bit and 16-bit, and
  three 16-bit stores whose posted pairs straddle an E1 read and an I/O read;
  twelve result bytes ($0370-$037B), `expect_tab` 124 entries. The bench
  compares the socket cycle stream (every posted write on the socket, in
  order, with its data) against the reference machine; it cannot see the
  slot's sampling margins, which only the counters above can. Adding T30
  exposed an end-of-run race in the bench itself: the core keeps stepping
  its loop after the step limit, and the expansion-memory compare fired four
  clocks after a queue drain, so a loop write issued in that gap read as "1
  byte differs" (04/6201, T23's loop variable, one write behind) on three
  b105_2t/b105_2a fast runs at exactly 60000 steps (60050, 60100 and 61000
  steps passed). The compare now waits for eight consecutive idle clocks and
  checks in that clock.
- **HyperRAM calibration readout** (added after the roll-3 verdict below, at
  the parent session's request): `top.sv` now connects `hyperram_ctrl`'s
  `cal_tap`, `cal_map` and `rd_arrival`, and window 58 bytes 24-29 carry
  `{init_done, cal_ok, 0, rd_arrival[4:0]}`, `cal_tap`, `cal_map[31:0]`;
  `slotcap` and `z` print them as `PSRAM CAL … map … N bins lo-hi`. Every
  core's read-eye width and chosen tap are readable on first boot; a narrow
  map or a tap at the edge of the passing run rejects a roll before any
  screen is looked at. (The bench bitstreams of section 1 read the same
  values at their regs `20`/`21`; the full cores had them unconnected.)
- **Two more counters after the first dirty transition on roll 1** (bytes
  30-35): `NOSEL_B1` = NOSEL writes with M2B0 = 1 at the Q3 sample, and
  `NOE1_HI` = M2SEL writes in $6000-$9FFF not qualified E1. The dirty
  transition's four buckets were indistinguishable from the clean one's
  (SEL/E1/PUSH/NOSEL/LATE all alike, E1 == PUSH, LATE 0, +76358 posted),
  and its last NOSEL record was a bank-01 write (`$65A8 = 00`, M2B0 1,
  /M2SEL high at both samples): a bank-01 $2000-$9FFF write with SHR
  shadowing on should always carry M2SEL, so the count of that class over a
  dirty vs a clean transition is the next discriminator.
- **Timeline capture** (bytes 36-87, after the dirty transition): the first
  NOSEL_B1 cycle after a clear is recorded with a 64-sample history of the
  raw /M2SEL, M2B0 and PHI0 pins (one clk_logic per sample, ending at the
  DATA_COUNT clk, 1.18 µs = the whole bus cycle), and the first captured
  bank-01 write the same way as the reference, so the console shows where
  /M2SEL actually asserted relative to the two samples instead of guessing.
  Bench `hdl/bus/sim/tb_slotcap.sv` (apple_bus + apple_memory on synthetic
  slot cycles): the captured write, /M2SEL late-and-short, late-and-held
  (LATE), early-and-short, a missed M2B0 pulse (NOE1_HI), /M2SEL only
  between the two samples (T6 = the T31 of the sticky-OR fix; counts NOSEL
  today), a plain bank-00 write; PASS. It also measured the address sample
  at ~400 ns of raw PHI1 time (ADDR_COUNT 18 clks + the two-clk
  synchroniser), the data sample at ~810 ns.
- **The dirty transition's verdict so far and the instruments it asked for**
  (first dirty transition on roll 1, 20:1x): 11 posted 0xDD writes of 76358
  lost, all single bytes in rows 186-199, both parities, no lane pattern;
  SEL/E1/PUSH/NOSEL/LATE statistically the same as the clean transition's,
  E1 == PUSH, reg 0x74 = 0, and **LATE = 0 over 3.3 M in-range writes: no
  write cycle had /M2SEL high at the address sample and low at the data
  sample, so sampling /M2SEL later would have recovered nothing** (Ed's
  simple hypothesis for /M2SEL is answered by the counters). The lost cycles
  never reached SEL, so they are NOSEL cycles (/M2SEL high at both samples)
  or were not seen as write cycles at all (R/W or the address missed), or
  were captured with stale data (the dump cannot tell a missed 0xDD from a
  captured 0x00). Against the IIgs tech note's Figure 2 (/M2SEL guaranteed
  only while PH0 is high), the capture's address/R/W//M2SEL sample sits
  ~400 ns of raw time into PH1 - in the PH0-low half, where the figure
  draws the /M2SEL fall - and the data sample ~810 ns (both measured by the
  bench; the "419 ns" in the DATA_COUNT comment is the Gaylor figure it was
  tuned from). The build after it carries: `RW_LATE` (a write latched as a
  read), `ADDR_MOVED`, and `slot_capture_check` - the accelerator's socket
  writes (posted bank-00/01, direct E0/E1) queued at their PHI2 fall through
  an async FIFO and matched in order against apple_memory's decoded slot
  writes: MATCH / MISS / MISS_TO / DATA_MISMATCH / BANK_MISMATCH / EXTRA
  with records, the first fault freezing the 128-sample raw-pin timeline
  (R/W added; M2B0 in it) so the lost cycle is named with its pins. NOSEL_B1
  stays a count only (M2B0 is a Mega-II-cycle pulse, so the class is not
  selective). Ed's M2B0 scope shape (a pulse on a low baseline: a true 0 is
  U-shaped, a true 1 one solid pulse; a sample outside the whole pulse reads
  0 for a true 1) gives the hypothesis the symptom fits best: an E1 fill byte
  qualified E0 - and apple_memory then DROPS it, since bank 00 has nothing
  shadowed at $6000-$9FFF (`is_unified_write` needs E1 there), leaving E1's
  00 - which is why the main-bank read Ed proposed cannot be done on roll 1
  (nothing is stored) and why NOE1_HI and BANK_MISMATCH are the counters
  that decide it. Ed recalls this behaviour from years ago and asked whether
  the a2mega sets `M2B0_COUNT` like the a2p25: it does not (top.sv passes
  neither parameter: the raw pin at the Q3 fall, the 19 unused; the legacy
  a2p25 moved to a 2FF + phase-count sample because "we're seeing the
  falling edge of Q3 too late"). So the build makes the sample point a
  console setting (window 60: the Q3 fall as today, or the synchronised pin
  at a 6-bit count into PH1; `slotcap m2b0 q3 | <n>`), keeps the clk of the
  latch as a row of the frozen timeline, splits BANK_MISMATCH into the two
  directions (E1 read as E0 = sampled outside the pulse; E0 read as E1 =
  sampled on a ridge) and holds the first 8 faults with a PH1-rise stamp
  plus the first MATCH's stamp, so one flash sweeps the sample across the
  pulse by measurement and shows whether the 11 misses are a burst at the
  end of the fill (all were in rows 186-199; none in $2000-$5FFF, where a
  mis-qualified E1 write would have left the same hole) or scattered.
  Bench: 21 cases PASS, including the sample before / centre / leading
  ridge / after the pulse with Ed's two pulse shapes. Two farms of this
  instrument missed the gate (21:08: the calibration bits crossing from
  clk_mem unsynchronised, -4.8 ns, plus long push/record paths; 21:44 after
  those fixes: 32/55 violations on the rb core's own thin cones and a
  placer time-out, clk_mem_w on two quadrants), so the instrument was cut
  to what the question needs (timeline rows 128 -> 64 samples, faults 8 ->
  4, the last-record registers dropped, the window 239 -> 139 bytes) to
  keep the placement of the capture path and the HyperRAM controller like
  11bec917's. Ed's other hypothesis,
  that the fault is triggered on our socket side (an address/bank set-up the
  FPI only just accepts, so its /M2SEL and M2B0 for that cycle come out late
  or malformed while the Mega II still completes the write: the dashes are
  fast-mode posted writes only, direct E1 drawing and paced mode were clean),
  gets two things: each fault record carries the class of the socket cycle
  before the lost write (park read / sync read / sync write / posted write)
  and its bank bit 0, with MATCH counts by the same class to normalise; and
  the hardware run sweeps **two axes** with the two BANK_MISMATCH counts as
  the score - the socket address delay (`gs set 2 <n>`: window index 2 =
  out_extra, 0-15 extra clk_gs before the address issue, live) and the card's
  M2B0 sample point (`slotcap m2b0 <n>`). Rate moving with out_extra =
  socket-side set-up disturbing the FPI; flat in out_extra but moving with
  the sample point = card-side sampling; both = the pulse shape depends on
  our set-up and the sample sits at its edge. The frozen timeline answers
  the shape question directly: the failing cycle's M2B0 and /M2SEL against
  a reference cycle's. What the history says (Ed, 21:3x): the dashes
  appeared with one specific build. Between roll 5 (615b475a, sha
  `98b5933e…`, ten BenchmarkV2 runs on 11-28 clean, the ROM image on the
  DDR3) and the rb core where they were first seen (7341b93b, sha
  `11bec917…`) there is exactly one gateware commit, 05c3fddc ROM_BRAM (the
  ROM image back in block RAM: a ROM line miss costs two clks instead of a
  DDR3 round trip, plus the rb SDC's multicycle exceptions and Place 2 /
  Route 1); nothing in the capture, the video path or gs_socket_phy
  changed. That makes ROM code - QuickDraw's fill loops included - faster,
  so consecutive posted writes reach the socket closer together, back to
  back instead of separated by park reads. Three data points of uneven
  quality: the accelerator-only core (ROM and banks 00/01 in block RAM,
  fast) with an a2p25 capturing = clean; the 1.0a5 spine core with the ROM
  on DDR3 = clean over ten runs; the spine core with ROM_BRAM = dashes on
  about half the transitions. Read together: the fault may need BOTH the
  fast-ROM socket pattern and this board's capture margin. So the first
  thing to read on the first run is the faults' predecessor class against
  the MATCH-side class counters: faults all "after another posted write"
  while most matches follow park reads = Ed's socket-side trigger confirmed,
  with the card's sample point the second factor. Candidate for the build
  after, only if the data points there: a console-settable posted-write gap
  in the broker (N idle socket cycles forced after a posted write, default
  0) as both the A/B test and a possible fix; it needs its own bench cases.
- **The scoreboard (2026-12-03, Ed)**: since both ends are in the FPGA,
  the card can derive for every socket write what the slot must show and
  compare the slot cycle as sampled against it, instead of inferring the
  loss from what apple_memory decoded. `slot_capture_check` now queues the
  posted bank-00/01 and direct E0/E1 writes at their PHI2 fall, and the
  first slot write cycle carrying the head's address (the idle echoes of the
  last address come after it, without /M2SEL) is classified from the
  samples alone: SEEN_OK, M2SEL_MISSED (with LATE: low again at the data
  sample), M2B0_WRONG, DATA_WRONG, NOT_SEEN (popped by the next write's
  cycle or by 8 µs, so a write that never reaches the slot cannot
  desynchronise the queue), ECHO. The four fault records hold the samples
  as taken, the stamp and the predecessor class; the timeline freezes on the
  first fault. This names the failing SAMPLE per lost write and makes the
  two sweeps direct (M2B0_WRONG against `slotcap m2b0 <n>`, M2SEL_MISSED
  against `gs set 2 <n>`). It replaces the capture-side matcher (one
  consumer, no capture-event path: smaller). Bench: 21 cases PASS. With
  the pin check (0926b3c8, cherry-picked) every seed of that source still
  split clk_mem_w across PBR0/PBR1 (hr_ck_pin -0.824 on all three), and
  the region-constraint experiment Ed chose (GROUP/GRP_LOC on i_hr_ctrl)
  died in Gowin's constraint reader at the 50-min CPU cap before any
  placement (grammar and verdict in docs/gotchas.md). The instrument was
  then cut further for placement room: no timeline rows, two fault
  records, window 58 = 83 bytes (16e90cf3); one farm under the same gate
  (13:00, three seeds, PnR CPU 36-48 m, 35.7-36.0 K LUT / 30.2 K REG):
  **the pin check failed on every seed again** - hr_ck_pin setup -0.824 ns
  on hr_dq_7 and hr_dq_1 (hold +1.745) on all three, `clk_mem_w` on
  PBR0 + PBR1 on all three (`clk_mem_90_w` PBR1 alone), rolls 1 and 2
  otherwise 9 setup violations, roll 3 56. The identical -0.824 on the same
  two pins across seeds says the figure is the two-quadrant clock skew
  itself, not placement luck: with the HyperRAM controller split across
  PBR0/PBR1 no re-roll of this source size passes, and the cut bought
  nothing (the 23:05 instrument was 36.2 K LUT, this one 35.7 K; 11bec917
  is 33.8 K). Nothing offerable; the board stays on 11bec917 and the
  instrument waits for the PHY-side fix (an IO-only clock net for the
  HyperRAM IOLOGIC, or the controller placed by hand) rather than more
  rolls.
- **Build of record for the instrument run, take 2 (2026-12-04, PHY
  CK_MODE 1)**: the structural fix came from eager-austin (41885ed2,
  cherry-picked as c8e53aab): the PSRAM CK ODDR now runs on clk_mem like
  DQ/RWDS/CS# and is moved to the centre of the byte by a static output
  IODELAY of 164 taps, so the clk_mem tree delay is common to CK and data
  and the two-quadrant spread cancels; the rb SDC's folded hr_ck_pin check
  is replaced by probe output delays plus `tools/hr_pin_check.py`, which
  `build.sh` now runs as part of the gate. Rebuilt here from the committed
  tree with eager-austin's seed (stamp 20261129230546, gw_sh V1.9.12.01,
  PnR CPU 14 m): **0 setup / 0 hold, hr_pin_check PASS** (slow tDS 2.820 /
  tDH 1.791, fast 1.878 / 2.743 against 1.1 ns; CS# with the data), with
  `clk_mem_w` still on PBR0 + PBR1 and `clk_mem_90_w` on PBR1 - the
  placement the check used to reject, now harmless by construction. The
  bitstream body is byte-identical to eager-austin's build of the same
  source and seed (sha of the file differs only in Gowin's header; whole
  file sha256 `1751a01e76e9c753…`, eager-austin's `14f0f871…`), so the
  build is reproduced, not merely re-rolled. Per-clock setup slack thin as
  on every rb roll: clk_sym +0.009, clk_pix +0.022, clk_mem +0.054,
  clk_gs +0.080, clk_logic +0.094, clk100 +0.272. Resources 36 K LUT
  (u_slotcap_check 1172 LUT / 1008 REG). Firmware to go with it: BOARD_REV
  105 build sha256 `06096899d5ca4526…` (1,360,755 B; windows 58/59/60 and
  the scoreboard decode). **Not flashed; Ed decides.** The board gate is
  unchanged (eye readout, then a dot-free SHR dump and clean 40-column
  text before any transition is read): the pin check is a static-timing
  argument and the IODELAY tap step is uncalibrated across PVT.
- **On the board (2026-12-04 ~19:40, Ed's go through eager-austin): the
  PHY gate PASSED, the scoreboard did not.** Flashed per the 138K rules
  (serial 90:DA:72:49:CE:08 on the Mac's USB, IIgs off, firmware by
  arduino-cli upload of the prebuilt image, hash verified, then plain
  `tools/flash.sh` with verify). Stamp 20261129230546 read back; PSRAM
  init_done 1 cal_ok 1, tap 80 then 76 with the machine on, eye 21 then 20
  bins at bins 0-20 / 0-19 (against bin 0: the CK phase moved by design and
  the readout cannot see below tap 0; a CK_DLY calibration should look).
  IIgs on (cable to the hub): 0x2F 8F, link + video 03, accelerator FAST 9A,
  stalls 0. SHR rows 0-39 dumped from the shadow = BenchmarkV2's title bar
  and text, crisp, no stray dots; Ed: 40-column text and SHR clean by eye.
  So CK_MODE 1 holds with `clk_mem_w` on PBR0 + PBR1 on the instrument
  build as well. The scoreboard, cleared with the machine idle at the
  benchmark's menu, ran at ~115 K events/s: NOT_SEEN 62 %, DATA_WRONG 25 %,
  SEEN_OK 13 %, M2B0_WRONG 0, and the event count equalled the slot side's
  SEL count exactly - every write was seen, none could be paired. Cause:
  both socket-event sources fired at the END of the slot cycle (the
  broker's `pw_done` and the PHI2 fall of a direct write), ~170 ns after
  the slot side reports the cycle at its data sample (~810 ns), so each
  event met the NEXT cycle (same address = SEEN_OK or DATA_WRONG, else
  NOT_SEEN by timeout). The bench had fed events before their cycles.
  Fix: the event is taken at the PHY's issue (`phy_a` / `phy_d_out` /
  `phy_we_n` are the issuing cycle's in that clk, as the trace takes them;
  the broker exports `issue_pw_o` = the one-hot it drives the PHY from),
  for writes to banks 00/01/E0/E1 outside $Cxxx; bench T22 reproduces the
  late-event failure (NOT_SEEN by timeout) and the 22 cases PASS.
- **Build of record, take 3 (2026-12-04 21:00, the issue-time scoreboard,
  source 0b02e78b)**: a single build with a fresh stamp had 14 setup
  violations on the usual cones (clk_sym -0.123, clk_pix -0.195, clk_gs
  -0.295), so a farm of three (PnR CPU 20-31 m): roll 1 (seed
  20261204200859, sha `f8c460ad…`) 0/0, clk_sym +0.164, clk_pix +0.017,
  clk_gs +0.101, clk_mem +0.330, clk100 +0.707; roll 3 (seed
  20261204200901) 0/0, clk_sym +0.042, clk_pix +0.033, clk_gs +0.049,
  clk_mem +0.583; roll 2 two violations (clk_sym -0.007, clk_gs -0.101).
  The farm reported the pin check FAILED on the clean rolls only because
  its snapshot lacked `tools/hr_pin_check.py` (now copied with build.sh);
  run on their reports it PASSES both with the same figures as take 2
  (slow tDS 2.820 / tDH 1.791, fast 1.878 / 2.743: the pin numbers do not
  move with placement, as CK_MODE 1 intends). `clk_mem_w` on PBR0 + PBR1 on
  all three. **Roll 1 is the build of record**, 36.1 K LUT / 30.2 K REG,
  with firmware 06096899 unchanged.
- **First armed transition on roll 1 (2026-12-04 21:10, Ed at the
  machine)**: dashes seen on the desktop; the scoreboard over the
  transition NOT_SEEN 876 (0 at the idle prompt), M2B0_WRONG 0, RW_LATE 13.
  So the lost writes never appear at the slot as WRITE cycles carrying
  their address; M2B0 was right every time the address was seen, and for
  the lost writes no cycle was examined at all (Ed's two questions).
- **Ed's reframing (2026-12-04 ~22:00): solve for the SOCKET, not only the
  slot.** The socket may be driving the address and R/W too late for the
  FPI's latch, rather than the slot sampling too early. Datasheet check
  (G65SC816, April 1985, 5 V - the part the IIgs shipped with, run at
  2.8 MHz from the 4 MHz grade): tADS max 75 ns at 4 MHz (100 ns at
  2 MHz), tBAS 90 ns (100), R/W on the same line as A0-A15 in the timing
  diagram (referenced to the PHI2 fall), tAH min 10 ns. The 2024 W65C816S
  sheet's 75 ns column is its 2.5 V / 4 MHz one; at 5 V it gives 30 ns.
  Our chain: fall sampled by clk (0-1 clk) + 2 clks to the fall event + 1
  wait (OUT_DELAY 2) + the issue clk + register out, then U14 (address,
  ALVC164245 ~5 ns) or U16 (R/W, SN74LV1T125, 5-6 ns per Ed) - the
  Sim 1 bench measures tADS 65.5 ns / tBAS 66.5 ns at the socket with
  5 ns shifters, so R/W lands ~1 ns later than the address. Within the
  4 MHz grade on paper, but the FPI's real latch point was never
  measured, and until now the sweep register could only make it LATER.
  Two instruments in the next core: (1) a NOT_SEEN record carries the
  first slot cycle (read or write) the bus reported after the write was
  queued - a READ at our address = R/W latched late, a read at the
  previous cycle's address = the address latched late too; (2) the PHY
  instances take OUT_DELAY 1 and the issue-delay register (gs window 2)
  powers up at 1 (the same issue point as every build before), so
  `gs set 2 0` puts the address, R/W and bank byte on the socket one
  sequencer clock (~9 ns) earlier in fast mode (a native step clamps it
  to 1: it needs ADDR_CLKS = 2 to present its request). Benches: slotcap
  23 cases, socket Sim 1 (tADS 65.5 / tBAS 66.5 / tAH 56.3 / tBH 47.1 /
  tMDS 56.3 / tDHW 56.3) and the broker bench PASS at the unchanged
  issue point. The farm of the 21:30 source (3 rolls at placement 30 %)
  was stopped for this one.
- **Build of record, take 4 (2026-12-04 22:00, source 16a203af, farm of
  three, PnR CPU 13-16 m)**: roll 1 (seed 20261204213525, sha `cfa365c0…`)
  0/0, clk_logic +0.385, clk_mem +0.530, clk1x +0.502, clk100 +0.669,
  clk_sym +0.389, clk_pix +0.831, clk_gs +0.038 (Fmax figure); roll 3
  (seed 20261204213527) 0/0 but thin (clk_logic +0.049, clk_sym +0.005,
  clk_gs +0.010); roll 2 eight violations (clk_sym -0.036, clk_pix
  -0.049, clk_gs -0.072). hr_pin_check PASS on both clean rolls (slow
  tDS 2.820 / tDH 1.791, fast 1.878 / 2.743 as always), `clk_mem_w` on
  PBR0 + PBR1. **Roll 1 is the build of record**; firmware 240ded13
  (1,361,216 B, the bus-cycle decode). Both flashed 2026-12-05 00:00 (serial checked, plain flash.sh, verify OK; firmware hash verified).
- **THE DASHES ARE THE SOCKET'S ISSUE POINT (2026-12-05 00:05-00:40, Ed at
  the machine, four transitions A/B/A/B on roll 1 cfa365c0)**: gate first
  (stamp 20261204213525, link + video, cal 0x1E, eye bins 0-20, SHR rows
  0-39 crisp, 40-col clean by Ed's eye). Same transition each time, the
  counters cleared at the y/n prompt:
  | run | gs window 2 | issue point | NOT_SEEN | RW_LATE | M2B0_WRONG | desktop |
  |---|---|---|---|---|---|---|
  | 1 | 1 (power-up) | as every build before | 345 | 21 | 0 | dashes |
  | 2 | 0 | one sequencer clk (~9 ns) earlier | 0 | 0 | 0 | **clean** |
  | 3 | 1 | as before | 476 | 7 | 0 | dashes (30-40 by Ed's count) |
  | 4 | 0 | ~9 ns earlier | 0 | 0 | 0 | **clean** (SHR rows 100-199 dumped: dither unbroken, zero bytes 595 vs 1022 on the dashed dump of 12-04) |
  So the writes are lost at the socket-to-FPI handoff: with the address,
  R/W and bank byte reaching the socket ~9 ns earlier (tADS ~57 ns instead
  of ~66 ns by the Sim 1 figures, R/W a ns behind through U16) the FPI
  performs every posted bank-01 write and the Mega II shows every one of
  them to the slot. Ed's reframing was right: not the slot sampling early,
  the socket driving late. Note the G65SC816 4 MHz grade allows 75 ns, so
  this FPI (ROM 01) latches earlier than the datasheet grade would permit
  a real 4 MHz part to be - a scope on the socket (AD3: PHI2 fall to RWB /
  A0 valid) would give the real number and the real margin at 0. The
  30-40 dashes against 476 lost writes: a dash is a run of lost bytes (the
  desktop fill writes consecutive bytes), not one write. The records never
  showed a NOT_SEEN this time: the posted $07F8 writes at the prompt
  (M2SEL_MISSED, every ~17 ms) fill both records before the transition -
  window 60 bit 5 (`slotcap rec notseen`, commit c4532ea8) fixes that in
  the next core. Open: whether 0 is the right power-up default (fast mode
  only; a native step clamps to 1), and the ~7 % M2SEL_MISSED at idle,
  which did not change with the issue point.
- **Why the FPI wants it earlier than the datasheet grade, and which side
  the loss is on (2026-12-05 01:00, Krue's FPI notes, 2011)**: the FPI is a
  14M-clocked machine (sequential outputs load on 14M rising edges, ticks
  of ~70 ns); a normal FAST cycle is PH2 low 2 ticks / high 3 (140 / 210 ns)
  and the decision to turn the cycle into a SYNC cycle (shadowed video
  write, I/O, banks E0/E1) is taken at a 14M tick inside that 140 ns low
  phase - about 70 ns after the fall less PH2's own output delay, so a
  50-60 ns window for the address, bank and R/W. Our ~66 ns misses it now
  and then (about one posted write in a thousand); ~57 ns never did in two
  runs. A real 5 V 65C816 is at 30-40 ns and never saw the edge. The
  address and data buffers to the slow bus are always on, fast to slow,
  with no re-timing, so our 9 ns moves the slot-side address and R/W too;
  the scoreboard still separates the two sides: a card sampling R/W early
  on a write the FPI DID perform shows up as RW_LATE (R/W high at the
  address sample, low at the data sample, /M2SEL low) - 21 and 7 of the
  345 and 476 lost writes. The other ~95 % had no cycle at the address
  with /M2SEL at all: the FPI ran them as FAST cycles and the Mega II's
  own RAM never got the byte either (check: the IIgs's own video output
  should show the same dashes at delay 1). The always-on buffers also
  explain the ~7 % M2SEL_MISSED at idle: FAST-cycle addresses passing the
  card's early address sample, rightly not captured. **Decision (Ed,
  01:00): issue delay 0 is the power-up default** (connector reset 0;
  gs_socket_ctl clamps 0 to 1 for the PHI2-clocked S6 core, a native step
  already did); benches PASS unchanged. Owed: a scope of PHI2 fall to RWB
  and A0 at the socket for the real margin at 0 (the fall detector costs
  ~2 clks; a faster one is the next lever if the margin is thin).
- **Build of record, take 5 (2026-12-05 10:20, the delay-0 default, source
  63e4dc2b, farm of three, PnR CPU 13-19 m)**: roll 3 (seed 20261205094829,
  sha `3965dedb…`) 0/0, hr_pin_check PASS (slow tDS 2.820 / tDH 1.791, fast
  1.878 / 2.743), clk_logic +0.186, clk_mem +0.815, clk1x +0.620, clk100
  +0.518, clk_sym +0.020, clk_pix +0.270, clk_gs +0.010 (thin on clk_sym
  and clk_gs, as roll 3 of take 4 was; the figures are beyond the SDCs'
  0.5 ns uncertainty); rolls 1 and 2 27 and 69 violations (clk_gs -0.560
  / -1.705). **Roll 3 is the build of record**; firmware recompiled for
  `slotcap rec`.
- **The fix on the board (2026-12-05 ~11:00, Ed at the machine)**: roll 3
  `3965dedb…` + firmware 26585952 flashed (serial checked, plain
  flash.sh, verify Done; four hashes verified). Power-up on USB: stamp
  20261205094829, `gs` shows out_extra 0 with nothing written, records
  take posted writes. IIgs on: link + video, cal 0x1E (tap 76, bins
  0-19), 40-col clean (Ed), SHR rows 0-39 crisp (the same byte counts as
  take 4's gate), NOT_SEEN 0 over the whole boot (4.1 M writes scored).
  Then the transition with NO register write, records set to
  `slotcap rec notseen`, counters cleared at the prompt: **Launcher up, no
  dashes; NOT_SEEN 0, RW_LATE 0, M2B0_WRONG 0, no record taken**
  (133 K posted writes, 4.1 M writes scored). SHR rows 100-199 dumped:
  dither unbroken (the extra zero bytes against last night's run 4 are a
  disk dialog over the Launcher, Eject / Initialize). **The dashes are
  fixed at power-up.** Still ~7.8 % M2SEL_MISSED (FAST-cycle addresses
  through the always-on buffers, by Krue; harmless), LATE 0.
- **The ~8 % "M2SEL_MISSED" was never a miss (2026-12-05 12:00-13:40, Ed's
  call: "we're in the clear from a compatibility standpoint" has to be
  shown for the disk and sound registers, not inferred from the clean
  desktop)**: the scoreboard (d2439a4d) now KEEPS a queued write across
  sightings of its address with /M2SEL high at the address sample (the
  socket's address through the FPI's always-on slow-bus buffers one PH0
  cycle ahead of its Mega II cycle, by Krue) and counts them as
  M2SEL_EARLY; M2SEL_MISSED is a true miss (sighted unselected, never
  selected: popped by the next write or the 8 µs timeout, record with the
  bus cycle). Bench T11/T12/T23 rewritten, 23 PASS. Farm rolls19 of
  d2439a4d: roll 2 seed 20261205112955 sha `229b481a…` 0/0, hr_pin_check
  PASS, clk_logic +0.615 / clk_sym +0.147 / clk_pix +0.107 / clk_gs
  +0.062 (fatter than 3965dedb on every thin clock; roll 1 clean but
  clk_gs +0.015, roll 3 8 violations) = build of record (b60bcf5e), flashed
  with firmware fae2ea0c (serial checked, plain flash.sh, verify Done, four
  hashes verified). Gate: stamp 20261205112955, 0x8F / 0x03 / 0x1E, tap
  76 bins 0-19, out_extra 0. **At the idle prompt after boot: 9.11 M
  writes scored, SEEN_OK 9,112,517, M2SEL_EARLY 742,367 (8.1 %, kept),
  M2SEL_MISSED 0, NOT_SEEN 0, RW_LATE 0, no record.** Cleared at the
  prompt with `slotcap rec notseen`; the transition to the Launcher (no
  dashes, Ed): **7.60 M writes scored, 1.35 M posted bank-01 pushes,
  M2SEL_EARLY 578,051 kept, M2SEL_MISSED 0, NOT_SEEN 0, RW_LATE 0,
  M2B0_WRONG 0, no record taken.** Every write the socket queued was
  captured on a selected cycle; the early sightings track NOSEL (574 K)
  one for one. Verdict: no single-byte loss on the posted-write path at
  issue delay 0 - disk, sound and I/O registers included, since they ride
  the same SYNC-cycle capture. Owed only if dashes return: the AD3 scope of
  PHI2 fall -> RWB/A0 at the socket.
- **Builds of record**: roll 3 of the first farm (seed 20261129154042, sha
  `1a3b73a5…`, 0/0, clk_sym +0.011 / clk_gs +0.047) = the single-pixel
  garbage on board #2 (section 6.2 row, `clk_mem_w` on two quadrants). Final
  source (with the calibration readout), farm of three (17:08): all 0/0,
  all with `clk_mem_w` and `clk_mem_90_w` on PBR1 alone, clk_mem ≥ +0.97 ns;
  none reaches +0.5 ns on every clock — the thin clocks are the DP and
  accelerator cones every rb roll has had (roll 1: clk_gs +0.031, clk_sym
  +0.085, clk_pix +0.145, clk100 +0.152, clk_logic +1.18; roll 2: clk_gs
  +0.006, clk_sym +0.055, clk_pix +0.041; roll 3: clk_logic +0.033, clk_sym
  +0.035, clk_gs +0.041). **Roll 1 (seed 20261129170753, sha `c2ee9050…`,
  PnR CPU 30 m) is the committed candidate**, to be judged by its own eye
  readout on first boot; the +0.5 ns bar on clk_gs/clk_sym/clk_pix/clk100 is
  structural work on those cones, not a re-roll.
- **Build of record for the instrument run**: farm of 23:05 on the cut
  instrument, roll 1 (seed 20261129230546, sha `96d46f81…`, PnR CPU 10 m):
  0 setup / 0 hold, clk_logic +0.225, clk_mem +0.616, clk_mem_90 +0.455,
  clk_sym +0.177, clk_pix +0.353, clk100 +0.326, clk_gs +0.010 ns; roll 2
  also 0/0 (clk_mem +0.137, clk_gs +0.049), roll 3 12 violations. All three
  place `clk_mem_w` on PBR0 + PBR1 (11bec917 and the 17:08 farm had PBR1
  alone; the first farm's dotted roll had both), so the first-boot eye
  readout and a dot-free dump are the gate before any transition is read.
  Resources 36175 LUT / 30907 REG against 11bec917's 33807 / 28530.
  **On the board (2026-11-30 07:40): gate FAILED by eye.** Ed's screencaps:
  the sprinkled single-pixel noise on every SHR screen as on the afternoon's
  roll 3, and on the 40-column boot text the characters doubled within each
  byte pair ("AAppeeIIgg") with stray inverse blocks - adjacent bytes of a
  DDR pair holding the same value, a PHY-level launch or capture fault worse
  than roll 3's two bits (the ESP32's OSD text is clean, but it is painted
  over the scan-out from block RAM and says nothing about the PSRAM). The
  eye readout at the same moment: init_done 1, cal_ok 1, tap 152 (156
  before the IIgs came on), 21-22 bins (9-29) - a full-width, centred eye
  while the data is this bad: **the calibration pattern is blind to this
  fault and cannot serve as the gate** until it is made to catch it (a
  pattern whose two bytes per DDR pair differ, read back and compared
  byte-wise). Second data point for the quadrant rule: both cores with
  `clk_mem_w` on PBR0 + PBR1 corrupted the PSRAM (roll 3 of the first farm,
  this one), every PBR1-only core was clean. No transition was read; the
  board went back to 11bec917. The instrument run needs a core whose
  HyperRAM controller stays in PBR1, which this source's size does not give
  the placer room for: either the floorplan constraint (needs the quadrant
  coordinates from the IDE's floorplanner) or an instrument small enough.
  Why the eye is blind (from the controller's code, 08:00): the calibration
  writes its 16-word pattern with every byte enabled (`{4'hF, cal_pattern}`)
  and the write byte enables leave the chip on RWDS as the data mask (the
  controller's `p_rwds_r/f` -> the PHY's RWDS ODDR on clk_mem, D0/D1 = the
  mask of the two bytes of the DDR pair). A fault in the mask's path - the
  mask arriving one DDR edge late or early against DQ, which inter-quadrant
  clock skew between a controller placed in PBR0 and the ODDRs in PBR1
  would do - never shows on an all-enabled write, so the calibration passes
  with a full eye, while every masked write (the text page: one byte lane of
  four; SHR: one byte of the pair) hits the neighbouring byte too: the
  doubled characters. The gate that would catch it: a calibration pass of
  masked writes (each pattern word written in two half-masked writes and
  compared byte-wise), or at least a RWDS-path check; and roll 3's DQ6/DQ7
  lane-0 pattern was the same family one path over (the DQ data ODDR's D0).
  (Correction after re-reading `cal_pattern`: its words have differing
  adjacent bytes, so full-word transfers ARE checked by the calibration and
  are sound on this build; what it never exercises is the byte mask. The
  mask's path is the data's at every stage - `c_be0`/`c_w0` registered on
  clk at the request, one 36-bit `{be, word}` entry re-registered on
  clk_mem, `wr_m0/m1` beside `wr_b0/b1`, `p_rwds_r/f` beside `p_dq_r/f`,
  ODDRs on the same clk_mem - and constrained alike; what neither has is a
  constraint at the pins against CK: no generated clock on `hr_ck`, no
  `set_output_delay` on `hr_dq`/`hr_rwds`, so a placement that skews the
  RWDS launch against the DQ launch raises no violation. Next build's gate:
  a masked-write calibration phase (one-hot masks at both byte positions
  over a known background, neighbours required untouched, its own bit
  beside cal_ok) and, with the APS6408L CK-to-DQ/RWDS numbers, output
  delays on DQ and RWDS relative to a generated hr_ck clock.)
- **Scripts**: `tools/bench/console.py` (line-mode driver, importable),
  `tools/bench/slotcap_bench.py` (`fill` = the 2026-11-29 posted-write loop
  with 0xAAAA, `mix` = the loop with an E1 read and an I/O read per pair of
  posted writes, `counters` = the block before/after a transition done by
  hand), each reading the counters before and after and `screen` at the end.
