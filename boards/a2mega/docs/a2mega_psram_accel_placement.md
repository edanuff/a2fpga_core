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
| Block RAM | strips R10 / R19 / R28 / R38 / R46 / R56 / R64 / R82 / R100 (340 sites), a site every ~4 columns; a site index holds one block or two (`[A]`/`[B]`), and the pattern differs per strip. Probed with CT1130 (11-28): R64 [18],[19] two; [20],[22]–[26] one. R82 [19],[23] two; [18],[20],[22],[24] one. R46 as R64 at 18–22 (gen_floorplan.py). Seen in reports: R10 20AB 21 22AB 23 24A; R100 26A 27 28AB; R38 even two / odd one below 14 | gen_floorplan.py, LOCs, probes |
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
| r4 (11-28) | r3 + the accel-only near-memory anchors (R46/R64[18–20]: the core between the two rows, middle columns) | **Killed at the 55-minute cap in routing phase 1** (r3 routed in 5.5 min): the anchors pull the accelerator into rows 46–64, the spine's rows (controller, framebuffer, pixel FIFO) — the same collision as r1, now without the far memories. The accelerator must stay where r3 put it (bottom-middle) and the near memory come to it, not the other way round |
| r5 (11-28) | r3 + the near memory one strip pair lower: even words R64[18–19][A/B], odd words R82[19][A/B], [18], [20] (R82[18] is a single site: CT1130 for [18][A]), tag R82[15] | **Killed at the 55-minute cap in routing phase 1.** Two pinned rolls (rows 46/64 and 64/82) both died; the free roll routed in 5.5 min. The common factor is the column: site indices 18–20 are the middle of the die (~columns 75–85), where the DP transceiver logic and the PSRAM PHY already live, and the fast core follows its memory there. The near memory must be pinned to the RIGHT of the core (indices ~22–28) or not at all; the right-hand site names were then probed (§1) |
| r6 (11-28) | r3 + the near memory to the RIGHT of the core: even words R64[23..26], odd words R82[23][A], [23][B], [22], [24], tag R82[25][A] (columns ~94–107: out of the PSRAM balls' columns 66–87 where the HyperRAM PHY must sit, inside the socket's 72–146) | **Routed (32 min, routing 24) but worse: 693 setup.** The near memory went right as pinned (its read registers at columns 117–118) and the fast core and broker went to the **bottom-left corner** (rows 83–108, columns 5–53), dragged by the accelerator's DDR3 side — the queue, the clock-crossing arbiter and the ROM copy all sit near the DDR3's left edge; near memory → core now 60–100 columns, −6.6 ns, clk_gs TNS −1201. The HyperRAM controller was torn vertically (rows 8–69, clk_mem TNS −169). Nine pinned blocks are too weak an anchor against the core's wide buses to the queue. Note: the IOB index is not the column: the PSRAM balls (IOB 66–87) sit at columns ~50–65 (the spine core's controller at 55–58), the socket's span at ~54–110 |
| r7 (11-28) | r6 + the fast core's microcode ROM pinned beside the near memory (12 `qa` blocks R82[26–33], 12 `qb` blocks R100[24–31]) and the arbiter's six clock-crossing FIFO blocks at R100[32–35]: every control path's head and the DDR3 side's own memories held bottom-right, so only the 81 MHz app-clock paths to the DDR3 IP span the die | **Killed at the 55-minute cap in routing phase 1.** Score of the anchor rolls: r4 killed, r5 killed, r6 routed in 32 min with worse timing, r7 killed; r3 with nothing pinned routed in 8 min. **On this core, pinning the accelerator's block RAMs is itself the pathology** (as GROUP/GRP_LOC was for the DP logic, cst note) — not a lever. Next: the one other inherited variable, the accel-only placer/router options (Place 1 / Route 0, where the full core closes with Place 2 / Route 1), then the clock |
| r8 (11-28) | nothing pinned (r3), Place_Option 2 / Route_Option 1 (the full core's own), 105 MHz | **1 setup / 8 hold, every clock at or above its constraint** (clk_gs 105.04 vs 105.00, clk_logic 57.4, clk_mem 117.1, clk100 109.8, clk_sym 135.5, clk_pix 149.4); 25 min (placement 10, routing 15). The one setup miss is −0.065 on the HyperRAM controller's read-timeout CE (clk_mem); the 8 holds, −0.10 to −0.23, are all the controller's clk_mem → clk_logic retime registers (`done_tgl_m → done_tgl_s`, `err_m`, `arr_cyc → arr_c`, `por_done_m`, `rq_wp_m`: same-edge 2:1 crossing, 0.36–0.49 ns of data delay). **The accel-only placer/router options (Place 1 / Route 0) were what could not place this core**; with the full core's own options the placer put the whole accelerator in the bottom-LEFT corner beside the DDR3 (core rows 76–106 / cols 2–39, broker 78–106 / 11–44) and closed it, with the controller above the PSRAM balls (rows 86–107, cols 47–59) and the DP cluster to its right. sha `3caa220c…`, seed 20261128173024. **Anchors off, Place 2 / Route 1 is the configuration of record.** |
| farm round 1 (11-28) | tools/roll_farm.sh (merged from main): 3 rolls of r8's configuration at 105, 3 of the 100 MHz variant, 3 of a Place 2 / Route 0 variant — **nine concurrent** | **Concurrency is not free on this machine:** 5 of the 6 clocked rolls died at the 55-minute WALL cap in routing phase 1; the one 100 MHz roll that finished shows why — CPU 11m43 (routing 4m17) against 39m40 of wall. Nine single-threaded routers run at a third of their speed each, so the wall cap kills seeds that would finish alone. Run three at a time; judge a roll by CPU time. **That 100 MHz roll: 0 setup / 7 hold**, every clock above constraint (clk_gs 102.6 vs 100). The 7 holds are the same controller clk_mem → clk_logic retime registers as r8's 8 |
| hold fix (11-28) | `hyperram_ctrl` HS_RETIME: the clk_mem-domain handshake and arrival registers are re-registered on clk_mem's FALLING edge before the clk capture (hold by construction, 4.6 ns of setup, no latency change since the `_m` registers move only at rising edges); a2p25 controller testbenches pass with and without HS_RETIME | |
| farm round 2 (11-28) | 3 rolls of r8's configuration at 105 with the hold fix, **three concurrent** | roll_3: **2 setup / 0 hold** (the half-cycle stage works), clk_gs +0.120, clk_logic +0.131, clk_sym +0.031, clk_pix +0.046, **clk_mem −0.307** (the HyperRAM controller's own cone, the one the standalone test closed by +0.006); CPU 30m50 (placement 8m19, routing phase 1 22m07) against 42m23 wall — ×1.37 at three concurrent, so three is the farm's default. rolls 1 and 2 killed at the 3300 s wall cap in routing phase 1: the design's own routing variance (routing phase 1 has ranged 5–22 min of CPU across seeds of one source), hence the CPU cap (PR 44). sha `a077e609…`, seed 20261128185840 |
| farm round 3 (11-28) | 6 rolls, three concurrent, CPU cap 2400 s (PR 44's `-c`); rolls 1–3 synthesized the controller before the early match flags (615b475a), rolls 4–6 after (the farm shares `hdl/` by symlink) | **Rolls 4, 5, 6: 0 setup / 0 hold, every clock above constraint — three clean rolls of three on the committed source.** The match flags took clk_mem from −0.547 (roll 2, old controller) to +1.060 / +0.872 / +0.956. Margins (setup, ns): roll 4 clk_logic +0.414, clk100 +0.086, clk_sym +0.229, clk_pix +0.268, clk_gs +0.023; **roll 5** clk_logic +0.860, clk100 +0.361, clk_sym +0.081, clk_pix +0.659, clk_gs +0.128 (CPU 908 s, seed 20261128195451, sha `98b5933e…`); roll 6 clk_logic +1.604, clk100 +0.021, clk_sym +0.048, clk_pix +0.075, clk_gs +0.015 (seed 20261128195452). Rolls 1 and 3 (old controller) killed at the 2400 s CPU cap, roll 2: 4 setup, all clk_mem. **Roll 5 adopted as the build of record** (`impl/pnr/a2mega_138B_1_0a5_psram_accel.fs`). The no-skating durability bar (≥ +0.5 on every clock over three rolls) is not met — clk100, clk_sym, clk_pix and clk_gs sit at hundredths to tenths on the usual 138B knife-edge — but closure is now reproducible rather than a lottery |

## Round 4 (2026-11-28 night): the ROM image back in block RAM (`ROM_BRAM`)

The benchmark on the full core (board #2, ten runs: 19.9 / 55.5 / 30.1 / 102.0 / 96.1 / 74.5,
49.01 MHz) matched the accelerator-only card on the four near-memory tests and lost 10-14 % on
the two SANE tests, whose far reads (ROM, banks 00/01) now cross to the DDR3 (FAR_DDR). With
220 block RAMs free in the full core, gs_accel gained `ROM_BRAM` (commit 05c3fddc): FAR_DDR
with the ROM image kept in its 64 blocks; the broker's `far_x` sends only non-ROM far reads to
the expansion queue; the ROM copy writes block RAM again. Project
`a2mega_138B_1_0a5_psram_accel_rb` (defines `A2MEGA_GS_ACCEL_ROM_BRAM`, SDC = the accel SDC plus
the ROM blocks' multicycle exceptions scoped to `u_acc/`), Place 2 / Route 1, nothing pinned.

| roll | seed | setup/hold | clk_gs | clk_pix | clk4x | cm_life | PnR CPU | sha |
|---|---|---|---|---|---|---|---|---|
| 1 | 20261128225605 | 0/0 | +0.021 | +0.008m | +0.507 | +0.008m | 7 min | 8adeac63 |
| 2 | 20261128225606 | 0/0 | +0.113 | +0.023 | +0.114 | +0.015m | 7 min | 9a7269c2 |
| 3 | 20261128225607 | 0/0 | +0.261 | +0.039 | +0.592 | +0.050 | 7.7 min | **11bec917** (build of record) |

Three of three, and each roll's placer ran in under 8 CPU minutes against 15-20 for the
FAR_DDR-only rolls of round 3: the 64 ROM blocks beside the near memory are not what made the
earlier rounds hard; the 128-block far memories of rounds 1-2 were, and half of them are still
on the DDR3. BSRAM 184/340.

Flashed on board #2 on 11-29 (plain flash over the roll-5 core, stamp 20261128225607 read back,
DDR3 0 retries, HyperRAM cal OK); the ladder ran unaided to FAST (ROM copy 1, sum 7EE8, verify 0,
E0/E1 copy built, 126 banks). BenchmarkV2, ten runs averaged, same base pass:

| test | accel-only card (BSRAM far) | round 3 (all far on DDR3) | round 4 (ROM in BRAM) | recovered |
|---|---|---|---|---|
| sieve | 19.8 | 19.9 | 19.8 | - |
| sort | 55.2 | 55.5 | 55.4 | - |
| floating point | 27.2 | 30.1 | **28.3** | 1.8 of 2.9 ticks |
| Gamm (FPE mix) | 89.8 | 102.0 | **95.2** | 6.8 of 12.2 ticks |
| Fibonacci | 96.2 | 96.1 | 96.1 | - |
| integer | 74.6 | 74.5 | 74.6 | - |
| total ticks | 362.8 (the 370.8 recorded on 11-29 was a summing slip) | 378.1 | **369.4** | |
| program average | 50.75 MHz | 49.01 MHz | **49.99 MHz** | |
| BSRAM used, of 340 | 192 (accelerator alone, no video / PSRAM / DP) | 120 | 184 | +64 for the ROM blocks |
| far memory in block RAM | ROM + banks 00/01 (128 blocks) | none | ROM (64 blocks) | |

The ROM blocks recovered about 60 % of the two SANE tests' loss (float 45.42 MHz, Gamm 43.20);
the rest (1.1 and 5.4 ticks) is the bank 00/01 traffic still on the DDR3. Total ticks are now
below the accelerator-only card's own figure (369.4 vs 370.8) and 21.6 below the GS Turbo's
published 391.

The variants are compile-time: each project's defines file sets `A2MEGA_GS_ACCEL` and, for this
one, `A2MEGA_GS_ACCEL_ROM_BRAM`; top.sv turns that into the `ROM_BRAM` parameter on gs_accel
(FAR_DDR is fixed at 1 in the full core). The spine core without the accelerator is 89 blocks;
the accelerator's near memory and queues add 31; each far memory kept in block RAM adds 64. So
the ladder of full-core variants is 120 (both far memories on the DDR3, 220 blocks free) → 184
(ROM in block RAM, 156 free) → 248 (ROM and banks 00/01, 92 free), buying back the SANE tests'
ticks in roughly 60/40 proportion. A banks-00/01-only variant would need a third parameter; the
broker's `far_x` is the one place that decides which far reads leave the queue.

Between a whole far memory in block RAM and none, there are hybrids (Ed, 11-29), and which one
fits depends on whether the consumer is latency-bound or throughput-bound:

- *Byte interleave* (even bytes block RAM, odd bytes DDR3) halves the DDR3 access count for a
  consumer that issues independent single-byte fetches with its own pipelining: the DOC's 32
  oscillators, if complex music ever starves them on the DDR3. It does not fit the accelerator,
  whose far reads are 16-byte line fills: every line would still wait for its DDR3 half.
- *Line interleave* (an address bit picks the source per 16-byte line) is the latency-bound
  shape: each miss goes wholly to one source, so the ticks recovered scale with the blocks spent
  (the ROM at 32 blocks for about half of the 64-block gain). `far_x` is already an address
  predicate and the ROM copy would write only its lines; any power-of-two fraction is a parameter.
- *A bigger near memory*: the line cache is 16 KB in 9 blocks including tags, and the SANE loss
  is its capacity misses, so 32 KB for 9 more blocks may buy more than 64 blocks of whole-ROM
  placement. The hit/miss telemetry (words 4/5) measures it on the bench; one more tag bit lands
  on the near-memory to core loop, the critical path, so it needs a roll to confirm.

## Round 5 (2026-11-29): both far memories back in block RAM (`FAR_BRAM`)

The benchmax layout: `a2mega_138B_1_0a5_psram_accel_fb` (define `A2MEGA_GS_ACCEL_FAR_BRAM`
→ gs_accel `FAR_DDR 0`, the accelerator-only card's memory map: ROM image and banks 00/01 in
their 128 blocks, expansion banks and the E0/E1 copy on the DDR3; SDC = the ROM_BRAM SDC with
the bank 00/01 blocks in every far-read exception; no RTL change, the bench's b105_2t
configuration). Commit 188dd411. Place 2 / Route 1, nothing pinned, CPU cap 4200 s, three
concurrent. This is the far set that killed rounds 1-2 in routing phase 1 under the
accelerator-only options; under the full core's options every roll routed.

| roll | seed | setup/hold | clk_gs | clk_logic | clk_mem | clk100 | clk_sym | clk_pix | place / route CPU | sha |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 20261129084454 | 13/0 | −0.341 | +1.395 | +0.148 | +0.730 | −0.302 | −0.135 | 9.3 / 23.0 min | 5b4ff6a4 |
| 2 | 20261129084455 | 50/0 | −0.296 | −0.277 | −0.180 | +0.425 | −0.276 | +0.865 | 9 / 49 min | 7aeebaf2 |
| 3 | 20261129084456 | **0/0** | +0.064 | +1.227 | +0.198 | +0.250 | +0.144 | +0.041 | 9.2 / 16.8 min | **7dc8ec53** (build of record) |

One clean roll of three, against three of three for the ROM_BRAM round: the 128 blocks place
(9 min, the same as round 4) but routing is slower and more variable (17-49 min against 7-8),
and the misses are the usual knife-edge cones — roll 1 the microcode ROM and near memory into
the fast core (clk_gs) and the DP symbol encoder (clk_sym); roll 2 those plus the HyperRAM
controller (clk_mem) and the ESP32 link (clk_logic). BSRAM 248/340 (92 free), logic 24 %.
Roll 3's margins are all positive but thin (clk_pix +0.041, clk_gs +0.064), so this build is
the performance measurement, not a durable source; if the FAR_BRAM layout is kept, the
durability pass (≥ +0.5 ns on every clock over three rolls) is owed on it like the others.

## Round 6 (2026-12-05): the dashes' fix merged, and the instrument gated out

The desktop-dashes work (branch `claude/slot-capture-instr-ebd18e`: the socket issue point one
sequencer clock earlier as the power-up default, the HyperRAM PHY CK_MODE 1 with the write-pin
check, the slot-capture scoreboard, `gs type`) merged into the benchmax source as 5fc5c50f; the
fb project took the rb core's two PHY defines and the SDC's pin-probe block. Same options as
round 5 (Place 2 / Route 1, nothing pinned, CPU cap 4200 s, three concurrent).

**Farm 1 (12:58, the bare merge): 0 of 3.** 113 / 123 / 93 setup violations; clk_gs to −2.1,
clk_sym to −0.8, clk_logic to −0.56. The merge had added the slot-capture instrument to every
core unconditionally — `slot_capture_check` 1286 LUT / 1100 REG, the ESP32 window-58 mux +526
LUT, apple_bus +225 / +158, apple_memory +213 / +101: about 2,600 LUT / 1,600 REG over the
round-5 build of record. The near-memory → fast-core cone (`g_line.g_nb.nmem`, ~100 endpoints a
roll, AddrGen / MCode to −1.58) took the displacement first, then the DP SERDES and symbol
encoder landed on the 0.5 ns uncertainty margin. The hard-block rule again: logic that is not
pinned still pushes the cone that closes with hundredths.

**Fix:** `A2MEGA_SLOTCAP` (3e352d42). `top.sv` builds the checker and the window-58 block only
with the define; otherwise the `chk_*` wires are zero, window 58 carries the text switches and the
PSRAM read eye alone, and the counters in apple_bus / apple_memory and gs_accel's socket-write
queue have no load and leave the netlist. The `_rb` instrument core defines it; the benchmax core
does not. (The `gs type` keyboard injection stays in every accelerator core: 110 LUT / 136 REG.)

**Farm 2 (13:30, gated): 3 of 3 clean.**

| roll | seed | setup/hold | clk_gs | clk_logic | clk_mem | clk100 | clk_sym | clk_pix | PnR CPU | sha |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 20261205133049 | **0/0** | +0.016 | +0.831 | ≥+1.33 | +1.089 | +0.095 | +0.270 | 842 s | **5f49ad0d** (build of record) |
| 2 | 20261205133050 | **0/0** | +0.026 | ≥+1.39 | +1.130 | +1.200 | +0.020 | +0.000 | 875 s | af14b833 |
| 3 | 20261205133051 | **0/0** | +0.002 | +1.317 | +0.640 | +0.956 | +0.015 | +0.103 | 949 s | 7b5b2927 |

Every roll passes the PSRAM write-pin check with the rb core's figures (slow tDS 2.820 / tDH
1.791, fast 1.878 / 2.744); `clk_mem_w` sits on PBR1+PBR2 in all three, which CK_MODE 1 makes
harmless (CK and data share the clk_mem tree). Logic 25 %, CLS 44 %, BSRAM 248/340. Three of three
against one of three in round 5 — the merged source is no harder to close than the 11-29 one once
the instrument is out. The margins are the usual hundredths on clk_gs / clk_sym / clk_pix, so the
durability pass (≥ +0.5 ns on every clock over three rolls) is still owed on whichever variant is
final; this round is the benchmark build, carrying the dashes' fix.

**Flashed and benchmarked (12-05 ~14:30, board #2):** plain flash over the instrument core, stamp
20261205133049 read back, DDR3 0 retries, 0x24 = 0x1E, PSRAM eye 20 bins at tap 76; the IIgs on,
the ladder to FAST unaided (ROM sum 7EE8, verify 0, 126 banks), issue delay 0, zero stalls.
BenchmarkV2, ten runs averaged, same base pass:

| test | accel-only card (BSRAM far) | round 4 (ROM in BRAM) | **round 6 (FAR_BRAM, full core)** |
|---|---|---|---|
| sieve | 19.8 | 19.8 | 20.0 |
| sort | 55.2 | 55.4 | 55.1 |
| floating point | 27.2 | 28.3 | **27.6** |
| Gamm (FPE mix) | 89.8 | 95.2 | **91.5** |
| Fibonacci | 96.2 | 96.1 | 96.0 |
| integer | 74.6 | 74.6 | 74.8 |
| total ticks | 362.8 | 369.4 | **365.0** |
| program average | 50.75 MHz | 49.99 MHz | **50.42 MHz** |
| BSRAM used, of 340 | 192 (accelerator alone) | 184 | 248 |

The two SANE tests came back to within 0.4 and 1.7 ticks of the accelerator-only card (the far
set is now identical to that card's; what remains is the full core's spine beside it), 4.4 ticks
and 0.43 MHz under the ROM_BRAM core and 26 ticks under the GS Turbo's published 391. The card's
best full-core number so far: 50.42 MHz average, 185.6 % improvement.
After the benchmark-to-Launcher transition (the dashes' case) SHR rows 100-199 were dumped from the
shadow: no zero byte inside the $DD dither, render unbroken — the issue-delay-0 fix holds on this core.


**The issue-point A/B/A (12-05 16:00-16:45, same session, `gs set 2 <n>` at runtime):** the SANE delta to
the accelerator-only card is the dashes' fix, nothing else. Delay 1 (the issue point of every build
before 12-04), five runs: 19.8 / 55.4 / **27.2 / 89.8** / 96.0 / 74.4 = 362.6 ticks, 50.76 MHz — the card's
27.2 / 89.8 / 50.75 exactly. Delay 0 (the power-up default), five runs: 19.8 / 55.2 / 27.6 / 91.2 / 96.2 /
74.6 = 364.6, 50.52 MHz, the morning's 27.6 / 91.5 reproduced to tenths. A single run at delay 1 before
the two five-run legs gave 363 / 50.54. The spine beside the accelerator costs nothing on the bus; the
0.4 and 1.4 ticks are the cycles the FPI now sees in time and runs at its own speed, the same cycles whose
writes it dropped from the shadow before — and at delay 1 the Launcher transition came up with blotches
over the whole desktop, not the 30-40 dashes of 12-04. The structural comparison before the A/B had found
the accelerator in the full core identical to the card's: the same gs_accel parameters (EXP_DDR, 126
banks, 16-byte lines, NEAR_KW 9, ROM and banks 00/01 in block RAM, the E0/E1 copy), 105 MHz, the 324 /
81 MHz DDR3 clock, a private 2-port arbiter and nothing else on the DDR3 in the PSRAM-spine build. The
remaining 0.6 / 0.2 ticks to the GS Turbo's rounded 27 / 91 are the price of the writes the Mega II must
see; the levers above (a 32 KB near memory, line interleave) address a different cost and stay on the shelf.

**12-06: the fb core on the integrated main (91aec8ed, PR #53, boot-video source df1f4d31) on board #2, five runs:** 20.0 / 55.2 / 27.2 / 91.6 / 96.0 / 74.6 = 364.6 ticks, 50.53 MHz at issue delay 0 — the 12-05 build's 364.6 / 50.52 to the tick. The CE-copy split the rb timing work put into the accelerator (CEX 7, the near-memory read enable on its own copy, f5292df3) and the registered socket mode bits are cycle-neutral on hardware. The rb (ROM_BRAM) core of the same morning gave 373.1 / 49.61 with Fibonacci at 97.9 (every other core 96.0-96.3); that 1.8 is the rb variant's own, and the fb core remains the benchmark core.
