# Z80 SoftCard bench

> Status (2026-12-29): two benches, RTL with a stand-in Z80 and gate level with the real T80.

- `run.sh` — `tb_z80_softcard.sv`: the card (`hdl/softcard/z80_softcard.sv`) as a DMA bus
  master on a modelled Apple II. Requires Verilator. What it checks is listed in the bench
  header and in [docs/peripheral-cards.md](../../docs/peripheral-cards.md#z80-softcard--z80_softcardsv).
- `t80s_pin_model.sv` — a stand-in for the T80 core with the T80s pin timing and a handful of
  opcodes, used by `run.sh` because Verilator does not read VHDL. Never list this file in a
  `.gprj`.
- `run_gate.sh` — the same testbench (`-DGATE`) on the netlist GowinSynthesis produces for the
  card and the real T80. Requires Verilator and a Gowin install; about two minutes. It
  synthesizes `z80_softcard_gate.sv` (the card behind plain ports) into `gate_build/` and
  simulates the `.vg` with `gowin_cells.v`, plus the carry cell taken from the installed Gowin
  simulation library. Run it after any change under `hdl/softcard/` and after a Gowin
  upgrade: it is what caught the T80 being mis-wired by synthesis
  (`hdl/softcard/t80/README`). The gate build has both interrupt switches on and the
  testbench then also checks that the Z80 takes `/IRQ` (reading `$FF` on the acknowledge,
  handler at `$0038`) and `/NMI` (`$0066`); the stand-in Z80 of `run.sh` has no interrupts.
- `z80_softcard_gate.sv`, `gowin_cells.v` — the gate bench's synthesis top and cell models.
  Never list them in a `.gprj`.
