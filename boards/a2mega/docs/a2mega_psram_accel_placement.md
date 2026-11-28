# a2mega 1.0a5, 138K: placing the PSRAM spine and the S7 accelerator on one die

> 2026-11-28. Working document for the `a2mega_138B_1_0a5_psram_accel` build: the
> full core on the PSRAM spine (`A2MEGA_PSRAM_SPINE`) with the S7 accelerator
> (`A2MEGA_GS_ACCEL`) owning the DDR3. The first placed roll routed and missed
> every clock (423 setup violations); Ed's direction: look at placement as a
> whole — hard blocks, what is anchored and where, how many block RAMs, which
> registers — before rolling. Data from the timing reports' node LOCs
> (`scratchpad/placemap.py`, rows/columns per module) and the pin reports.
> Rules of record: [`timing-respect-hard-block-layout`], [`gw5a-dsp-row-placement`],
> `docs/pnr_structural_analysis.md`, `gs_socket_s7_accelerator_scoping.md` §10.

## 1. The die, as the reports show it (GW5AST-138B, PG484)

| Fixed thing | Where | Source |
|---|---|---|
| Fabric | rows 0–99, columns ~0–155 | node LOCs `RnCm` over both builds |
| Block RAM | six horizontal strips, R10 / R28 / R46 / R64 / R82 / R100, 36–38 sites each (340), a site every ~4 columns; some site indices hold two blocks (`[A]`/`[B]`) | gen_floorplan.py, LOCs |
| DSP | two rows, DSP_R19 and DSP_R73 (vgc_gen's multiplier sat in R19, diskii's in R73) | LOCs |
| GTR12 SERDES quad (DP) | top edge, `R0C38`; its reference clock and the 135 MHz TX word clock leave it there | LOCs, SDC pins |
| DDR3 PHY | **left edge**, IOL rows 4–107 (46 balls, SSTL15) | pin report |
| PSRAM (HyperRAM footprint) | **bottom edge**, IOB 66–87 (11 balls) | pin report |
| IIgs socket | **bottom edge** IOB 72–146 (33 balls: address, data, control) and **right edge** IOR 56–73 (5) | pin report |
| ESP32 OSPI link | **right edge**, IOR 15–38 (9); DP HPD IOR38 | pin report |
| Apple II slot bus | right edge IOR 33–107 (39) and bottom IOB 92–102 (6) | pin report |
| 50 MHz crystal | bottom, IOB104; UART right IOR98; LEDs bottom/right | pin report |

So: DDR3 is the whole left edge; the PSRAM and the socket share the bottom
(PSRAM 66–87 sits inside the socket's 72–146 span); the ESP32 and the slot bus
are the right edge; the DP quad is the top at column 38. The crystal, the
PLL_INIT clocks and the DP management clock come from the bottom/right.

## 2. Where the closed spine core settled (`a2mega_138B_1_0a5_psram`, 0/0 first roll)

639 sampled nodes, all inside rows 0–80, columns 28–111 — the placer used the
middle and right of the die and left the DDR3's left edge empty (no DDR3 in
that build).

| Module | rows (min / median / max) | cols (min / median / max) | Block RAM sites |
|---|---|---|---|
| DP transceiver bank (UPAR arbiter, clk_sym logic) | 0 / 75 / 80 | 38 / 69 / 71 | — |
| DP pixel CDC FIFO | 60 / 65 / 67 | 60 / 62 / 65 | R64[15], R82[12] |
| framebuffer_1080p | 29 / 43 / 47 | 47 / 47 / 63 | R28[9,11,12], R46[12] |
| HyperRAM controller (`i_hr_ctrl`) | 60 / 65 / 70 | 55 / 56 / 58 | — (above the PSRAM balls, IOB 66–87) |
| debug overlay / pixel PLL | 57 / 61 / 66 | 72 / 78 / 91 | R46[18] (OSD) |
| GS socket (S6 `i_gs_socket`) | 52 / 53 / 56 | 100 / 105 / 111 | — (next to the socket's right-edge balls) |
| esp32_ospi | 27 / 27 / 30 | 98 / 101 / 102 | R28[18,19] (next to the OSPI balls, IOR 15–38) |
| diskii | 32 / 32 / 34 | 92 / 92 / 93 | — |

Reading: with nothing forcing it, each client sits beside its own pins and the
spine (controller, framebuffer, DP FIFO) occupies the middle between the quad at
the top and the PSRAM at the bottom. Every clock closed with margin (clk_logic
57.5 vs 54.0).

## 3. Where the accelerator roll went (roll 1, anchored, 423 setup / 8 hold)

2,628 sampled nodes over rows 0–99, columns 2–154: the whole die.

| Module | rows | cols | Block RAM sites |
|---|---|---|---|
| accelerator broker `u_acc/u_brk` | 57 / 81 / 90 | 13 / 34 / 67 | — |
| fast 65C816 `u_acc/u_cpu` | 29 / 69 / 84 | 15 / 55 / 76 | — |
| far memories `u_acc/g_far16` (banks 00/01 RAM + ROM 01, 128 blocks) | 45 / 68 / 99 | 18 / 60 / 106 | R64[2,5,6,8,12,13], R82[3,4,7,10,24], R100[3,4,13,26,27,28] (sampled) |
| near line memory `u_acc/g_line` (anchored) | 58 / 62 / 79 | 41 / 53 / 68 | R46[18,19], R64[18,19,20] (the anchors) |
| socket PHY `u_acc/u_phy` | 81 / 89 / 89 | 26 / 29 / 46 | — (50 columns from its balls at IOB 72–146) |
| ROM copy `u_acc/u_copy` | 68 / 82 / 87 | 15 / 24 / 36 | — |
| accelerator's DDR3 arbiter/CDC `u_acc_ports` | 24 / 29 / 45 | 37 / 42 / 54 | — |
| DDR3 IP `u_ddr3` | 15 / 18 / 49 | 2 / 30 / 59 | IOL 15–49 |
| HyperRAM controller | 87 / 96 / 97 | 53 / 56 / 70 | — (pushed down 30 rows) |
| DP transceiver bank | 0 / 11 / 17 | 38 / 153 / 154 | — (pushed to the top, spread over 116 columns) |
| esp32_ospi | 12 / 22 / 72 | 36 / 50 / 99 | — (spread over 60 rows) |
| sound_glu | 34 / 39 / 48 | 123 / 127 / 144 | — |

Reading: the accelerator was pulled four ways — its arbiter to the DDR3 on
the left, its near memory to the anchors in the middle (column ~88, where the
spine lives), its far memories across three strips, its PHY toward the socket
balls at the bottom — and the fast core and the broker stretched over 55 rows
by 60 columns between those pulls. The spine was displaced (controller down,
DP logic up and sideways, the ESP32 connector smeared), and that is why
clocks with no accelerator content (clk_sym 110 vs 135, clk_pix 121 vs
148.5, clk100 93 vs 100, clk_logic 47.7 vs 54) all missed. The worst
accelerator path, near memory → fast core at 21.2 ns on a two-clk 19.05 ns
relation, is the loop the accel-only build closes by +0.01 to +0.04 on its
own die.

## 4. The block RAM budget (236 of 340 = 72 %)

| Owner | Blocks | Note |
|---|---|---|
| far memories: banks 00/01 RAM | 64 | `g_far16` `mram`, 8 blocks per data bit; two clks each way; the memory of record |
| far memories: ROM 01 image | 64 | `g_far16` `mrom`, loaded by `gs_accel_romcopy` at arm |
| fast core microcode (`F65C816_mrom Rom`, `F65C816_MCODE_ROM`) | 24 | one `block_rom` ROM; the stock core's is 6 blocks |
| near line memory + tags | 9 | 1,024 lines × 16 B |
| DDR3 write/read queue (`g_exp.u_exp`), tags, event log | ~3 | |
| **accelerator total** | **~157** | |
| framebuffer_1080p line banks | 13 | `LINE_BANKS` default 8 (the a2p25 runs 4 = −4) |
| DP pixel CDC FIFO | 13 | `FIFO_LINES` 3 |
| esp32_ospi (disk / HDD RAM) | 11 | |
| Uthernet II buffers | 9 | |
| F18A VRAM / line buffer / sprites | 12 | |
| ROMs, event log, OSD, CSR replay, DOC | ~12 | |
| **spine core total** | **79** | (the closed build) |

The far memories alone are 128 sites: 3.4 full strips. In the accel-only build
they take 32 sites of each of four strips across the whole die width with the
core between R46 and R64 ("strips" layout, gen_floorplan.py), which is only
possible when nothing else needs that middle. In the full core the middle is
the spine.

## 5. Proposals, ranked by leverage

1. **Far memories off the block RAM (−128).** Banks 00/01 and the ROM image
   as line-cached memory on the DDR3, the way banks 02–7F (`EXP_DDR`) and the
   E0/E1 copy (`SLOW_COPY`) already are: every far read a 16-byte line fill
   through the near memory, writes through the ordered queue, the ROM copy
   written into the DDR3 at arm instead of into `mrom`. The accelerator then
   holds ~30 blocks and can be one compact cluster beside its DDR3. Cost: a
   near-memory miss in bank 00/01 or ROM goes to the DDR3 (hundreds of ns)
   instead of two clks; the benchmark showed bank 04 on the DDR3 line cache
   nine times faster than two block-RAM expansion banks, and zero-page/stack
   traffic is exactly what a 16 KB line cache keeps. Halves are possible (ROM
   only, −64; RAM only, −64). Decide with the bench first (`run_cpu_bench.sh`
   with the DDR3 model's latency): this is a gs_accel change, not a build
   change. **Ed's call.**
2. **Microcode ROM in fabric (−24).** Drop `F65C816_MCODE_ROM`: rung 2a of the
   fast-core work measured the logic ROM *faster* (48.4 → 52.1 MHz cone,
   +1.2 k LUT, −7 blocks on the stock core). Cheap experiment; the 24 blocks
   are a BSRAM tC2Q at the head of every control path besides.
3. **A left / middle / right partition, pinned by INS_LOC on block RAMs only**
   (no GROUP/GRP_LOC regions: those sent this placer pathological, cst note).
   Left third (next to the DDR3 PHY): the accelerator — its queue and CDC
   nearest the PHY, the fast core, broker and near memory in R46/R64 sites
   ~4–12, the far memories (while they exist) in the left halves of
   R28/R46/R64/R82. Middle: the spine as it settled in §2 — the HyperRAM
   controller above the PSRAM balls, framebuffer and pixel FIFO in
   R28/R46/R64 sites 9–16, DP logic toward the quad. Right: ESP32 connector,
   slot bus, socket control, sound. The socket PHY's pad flops next to the
   socket balls at the bottom with the registered crossing to the core on
   the left: the socket runs at PHI2 (349 ns) with outputs sampled ≥2 clk_gs
   after the fall (`OUT_DELAY`), so 50 columns of route are inside its
   margin, while the fast core's two-clk loops are not.
4. **Spine trims (−8 to −12):** `LINE_BANKS(4)` as the a2p25 (−4), the pixel
   CDC FIFO at two lines (−4), and the DOC register banks stay in flops (0
   blocks). Small, but they are in the strips the accelerator wants.
5. **Accelerator clock 100 MHz first** (`gowin_acc_pll #(.MDIV(20))`, the
   accel-only `ACC_CLK_100`): the loop needs ~21 ns across a two-clk relation
   that is 19.05 ns at 105 and 20.0 ns at 100; close placement at 100, then
   see whether 105 returns.
6. **Every roll yields a map:** `report_timing -setup -max_paths 400` is now
   in the accelerator SDC, so `placemap.py` sees ~2,500 nodes per roll.

## 6. Rounds

| Round | What | Result |
|---|---|---|
| r1 (11-28) | accel-only placer options (Place 1 / Route 0), the accel-only near-memory anchors R46/R64[18–20], 105 MHz | 423 setup / 8 hold; every clock missed; map §3. `impl/pnr/a2mega_138B_1_0a5_psram_accel_r1_anchored.fs` (sha `d9267c61…`) |
| r2 (11-28) | the same with the anchors off | **killed at the 55-minute cap in routing phase 1** (roll 1 spent 30 min there, the spine core 15): the die-wide far memories, not the anchors, are what the router cannot legalize. No report. |
| r3 (11-28) | **FAR_DDR** (proposal 1 implemented: banks 00/01 and the ROM image on the DDR3 through the expansion queue at their physical addresses, 16 MB window, no block-RAM far memories; bench suite 284/284 incl. 41 FAR_DDR runs), anchors off, 105 MHz | **Routes in 8 minutes** (placement 2, routing 5.5; roll 1 took 39 and rolls 2 and the first attempt were killed): the far memories were what the router could not legalize. Block RAM 120/340 (was 248), logic 23 %. **Timing: 562 setup / 0 hold**, now a placement problem: TNS clk_gs −610 (430 endpoints: near memory → fast core at 22.8 ns on the 19.05 two-clk relation, the near memory having landed 25 columns left of the core), clk_pix −46 (the debug overlay scattered over the left third), clk_logic −28 (ESP32 connector), clk_mem −26 (controller spread 50 columns), clk100 −5, clk_sym −2. Map: accelerator bottom-middle rows 60–101 / cols 49–89 (PHY by the socket balls), controller pushed to rows 77–105 / cols 54–102, framebuffer to the bottom-left corner, overlays to the left edge. sha `0f5204e4…` |
| r4 (11-28) | r3 + the accel-only near-memory anchors (R46/R64[18–20]: the core between the two rows, middle columns) | (running) |
