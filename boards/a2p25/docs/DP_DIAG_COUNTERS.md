# a2p25 DisplayPort diagnostic counters (`A2_INSTR_DP_DIAG`)

A build flag in `boards/a2p25/hdl/a2p25_profile.vh`. At 1 the core keeps
sticky counters that say, after a display fault, which stage saw it. They
are cleared only by an FPGA reload and read with `spireg` over telnet (or
`tools/dp_diag_watch.py <card-ip>`, which logs every change).

**Keep the logic.** A size pass may set the flag to 0 (about 380 LUTs and
340 registers come back); it must not delete what is behind it.

| Reg | Meaning | Moves when |
|---|---|---|
| 0x3C / 0x3D | sink symbol errors, lane 0 / lane 1 (DPCD 0x210-0x213, summed, saturating) | the sink's receiver saw bad symbols: the DP link |
| 0x3E | bit 7 start-up error burst, bits 6:3 link establishes, bit 2 wedge, bit 1 video live, bit 0 link up | establishes above the boot count (2 on the bench hub) = the link retrained |
| 0x3F | pixel CDC FIFO underruns (`dp_transmitter`) | the stream packer starved |
| 0x20 | framebuffer lines not ready at scan-out | the line fetch was late: a stale line was shown |
| 0x7C, 0x7D, 0x21 | last late line: display line, line the bank held, `{0000, not first line of frame, fetch running, held[8], display[8]}` | |
| 0x1C-0x1E | DPCD 0x202-0x204 as last read (0x77 = both lanes locked) | |
| 0x22 | high nibble: lock flags. Low nibble: D-PHY symbol FIFO overflow, underflow (both sticky), PHY active, tx_clk alive. Healthy = F3 | a symbol was dropped or repeated between the encoder and the serializer |

Symbol errors read in the first 2.7 s after an establish only set bit 7 of
0x3E: some sinks report a burst across the training-to-video transition.
The sums assume the sink clears DPCD 0x210 on read.

Reading a fault: if a visible episode moves none of these, the card's link,
pixel stream and readout were clean through it and the fault is past the
sink's DisplayPort receiver (converter, HDMI switch, cable, monitor).

History: written 2026-12-29 for intermittent red lines and resyncs on the
2-lane 1080p output. Baseline on a //e, bench hub: all counters flat for
10 hours.

## Keep what was flashed

`tools/fpga_stream.py` and `tools/flash.sh` copy every bitstream they write
to `~/a2fpga-flash-archive/<sha12>_<name>/` and log the flash in
`flashes.log` there (`tools/flash_archive.py`). When a fault is seen on a
card, read its build stamp (`spireg 0x7E`) and note it with the time, so
the exact file can be found and re-flashed.
