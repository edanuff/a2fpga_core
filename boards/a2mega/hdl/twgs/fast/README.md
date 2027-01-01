# F65C816 — fast variant of the 65C816 core (S7 exploration)

This directory is the **working copy** of `../65C816/` for the S7 accelerator
fast-core exploration ([`boards/a2mega/docs/gs_socket_s7_fast_core_exploration.md`](../../../docs/gs_socket_s7_fast_core_exploration.md)).
Every module carries an `F65C816_` prefix (package `F65C816_pkg`) so the
stock core and this one can be instantiated side by side — the bench in
`../sim/bench/` runs them in lockstep, the stock core being the reference.

Provenance and license are those of `../65C816/README.md` (srg320's
SNES_MiSTer P65C816, GPL-3.0, SystemVerilog conversion and IIgs changes by
Alan Steremberg). Nothing here is in a board build; the stock core stays
the one `a2mega_138B.gprj` uses until a rung is promoted.

Differences from the stock core, by rung (the log in the exploration doc
is authoritative):

- **Rung 1** — `AddSubBCD.sv`: one behavioral 17-bit add plus parallel
  decimal correction instead of `BCDAdder`/`adder4`/`bit_adder` (those
  files are not part of this variant). Bit-exact (`../sim/bench/tb_addsub_eq.sv`).
  `mcode.sv`: `AF_TAB`, the `ALU_TAB` lookup folded into the microcode ROM
  at generation time, registered alongside `MI`.
- **Rung 2a** — `mcode.sv` carries `syn_romstyle = "logic"` at module level:
  the microinstruction register is fabric flops behind LUT ROM, not BSRAM.
- **Rung 2b** — `gen_fast_mcode.py` now generates `mcode.sv` from the stock
  table with the pre-decoded columns `AF_TAB` (ALU control) and `XT_TAB`
  (one-hot `SB_SEL`/`DB_SEL`, `W16_FORCE/M/X`); `F65C816_pkg.sv` extends
  `FMCode_r` with those fields; `F65C816.sv` builds `w16` and the `SB`/`DB`
  operand muxes from them. The struct types are prefixed `F` (`FMCode_r`,
  `FALUCtrl_r`, `FMicroInst_r`) because both cores import their package at
  file scope and share a compilation unit in the bench.

`mcode.sv` here is **generated** — edit `gen_fast_mcode.py` (or the stock
table) and rerun it; do not hand-edit the tables. The generator ends by running
`chk_fast_mcode.py` on the file it has written and exits non-zero on a finding
(see "Gates" below).
- **Rung 2c** — `XT_TAB` gains the `LOAD_P == 001` condition tree
  (`PF_PLB/PLD/TSX/FORCE/M8/X8/M16/X16`); `AddrGen.sv` writes the MVN/MVP
  PC repeat as `PCr + ({16{PCDec}} & 16'hFFFD)` so the ALU carry reaches
  the PC through the data path, not a register enable.
- **Rung 2d** — `AddSubBCD.sv`: one unbroken 17-bit carry chain plus a
  parallel 9-bit low-byte chain for the byte carry, and a flat decimal-carry
  lookahead (a guard-bit-per-nibble chain was tried and regressed: the
  synthesizer splits the chain at each guard; see the exploration log). `ALU.sv`: one-hot `FST`/`SEC` and
  `SEL_ADD` from the microcode (`FALUCtrl_r` is 25 bits) turn every select
  into one AND-OR level; bit-exact against the stock ALU on all 256 control
  words (`../sim/bench/tb_alu_eq.sv`).

- **Rung 3 (data-late step)** — the core now produces the address of the
  *next* step during the current one (`NA_OUT`), so a synchronous memory can
  register it at the step edge and the step becomes one clock instead of an
  address clock plus data clocks. `A_OUT` is the register of `NA_OUT`, so the
  bus is unchanged and the lockstep bench checks it on every step.
  - `AddrBus.sv` (`F65C816_AddrBus`) is the stock `ADDR_BUS` block moved
    verbatim into a module. The core instantiates it twice: on the registers
    (simulation cross-check only; synthesis sweeps it) and on their next
    values.
  - Next values: `AddrGen.sv` exports `PC_n`/`AA_n`/`AB_n`/`DX_n`; `SP_n`,
    `PBR_n`, `SPW_n` and the emulation-mode stack-tracking flags are split
    into next-value logic plus registers (same expressions, moved).
  - The next step's microcode address fields are registered with the
    microinstruction: `SUCC_TAB` (generated) holds the fields of both
    possible successor rows, and the `NextState` decision (`NS_ZERO`,
    `NS_INC2`) picks one, so there is no ROM lookup behind `NextState`.
    `F65C816_naf` (`NA_TAB`) is the direct lookup, kept as the simulation
    reference. (Used in synthesis, GowinSynthesis shared its decode with the
    main microcode ROM and so put memory data → `NextIR` in front of it.)
    `IR`, `D`, `DBR`, `EF` and the interrupt-class flags are read from their
    registers; that is exact because of table properties the generator
    asserts (every opcode's step 1 addresses `PBR:PC` with no write; `D`,
    `DBR`, `EF` load only where the successor step does not read them).
  - The MVN/MVP repeat decision is `A != 0` from the register instead of the
    ALU carry-out (same value in that step; asserted by the generator and in
    simulation), which removes memory → ALU → carry → PC adder from the
    next-address path.
  - Two later cuts for the integrated build, both exact and checked in
    simulation: `VPA`'s two-cycle term comes from the microinstruction
    (`STATE == 1 & VA == 00 & STATE_CTRL == 010`; the generator asserts that
    this is "last cycle" for those rows), so the bus status is a function of
    registers; and the stack-tracking values that feed the next address are
    computed without the last-cycle term (`*_a`: a last cycle is followed by
    a fetch at `PBR:PC`, which reads none of them).
  - For the broker (S7b, `gs_accel_broker` with `DATA_LATE`), three more, all
    exact and cross-checked in simulation on every step:
    `NST_OUT` is the NEXT step's bus status (`{VPB, WE, internal}`), from the
    registered successor fields and, for a fetch step, a small per-opcode
    table (`F65C816_st1`: step 1's `VA[0]` and the two-cycle flag), so the
    broker can register a step's kind when the core steps and decide the step
    from registers only. The next address is split into `NA_MOVE` (next
    register values, increment forced to zero) and `NA_STAY` (current
    registers, the successor's increment), picked by "increment is zero";
    the generator asserts that a step that loads `AA`/`AB`, `DX`, `SP` or
    `PBR` is never followed by an access through that register with a
    non-zero increment, so the long next-value logic never feeds the
    incrementer. And the step enable has separate copies for the microcode
    registers, the address generator, the register file and the P / DR /
    stack-tracking registers (`EN_m`, `EN_g`, `EN_r`, `EN_p`), each fed by its
    own bit of the `CE_X` port, which the broker drives from preserved
    copies of its clock-enable register (one net from that register to
    every core register was 5 ns; copies made with `syn_keep` or
    `syn_maxfan` inside the core were merged again by GowinSynthesis).
    `CE_X` must equal `{4{CE}}`; simulation checks it.
  - Rung 4a (2026-11-12): the next microinstruction and the next address are
    formed as candidates and the late `NextState` decision only selects.
    `NextState` is 0, `STATE + 1` or `STATE + 2` (1 in the fetch step, with
    the opcode on the bus; asserted on every step in simulation), so
    `F65C816_mcode` takes the registered `IR` / `STATE` plus `NIR`,
    `NS_ZERO`, `NS_INC2` and looks up both successor rows and the fetched
    opcode's first row; `NA_OUT` is evaluated for the fetch candidate and
    both successor rows (`SN`) and selected by the same decision.
  - Rung 5 (2026-11-12), for a core that steps no faster than every second
    clk (the broker's two-clk step). Build with `F65C816_MCODE_ROM` defined:
    `F65C816_mcode_s` replaces `F65C816_mcode`. `IR` and `STATE` are then
    registers a whole clk before the step ends, so both successor rows are
    read from them in block RAM (`F65C816_mrom`, two synchronous reads of the
    packed row table, 24 blocks) in the clk before the step ends; step 1 of
    the fetched opcode is still a lookup from the data bus
    (`F65C816_mst1`, 256 rows), and the decision selects as before. The
    registered row is the same. The microcode was 4,189 of the integrated
    probe's 7,393 LUTs; it is 448. The module stops a simulation if the
    core is ever stepped in two successive clks; the lockstep bench runs
    this build with `+ce2`.
  - The same day, four cuts of logic that was in front of late signals for
    no functional reason, each exact and each asserted where it rests on
    the microcode table (`gen_fast_mcode.py`):
    the next `P` takes the ALU's flags in its last level (the stock case
    statement had them six levels down);
    the adder's carry in is the carry flag alone (no control word shifts
    the operand and then adds, so the operand's shifted-out bit never
    reaches the carry chain; `tb_alu_eq.sv` skips the words that would);
    the ALU has one result for both widths with the adder's sum ORed in
    last, and each decimal digit is formed for both values of its carry in
    (`tb_alu_eq.sv`, `tb_addsub_eq.sv`);
    the address generator forms the high address byte per use (`AAH` +
    index from registers; `DH` + index for both values of the low byte's
    carry), and the stock `AB = D_IN + carry` (`ABSCtrl` 10), which no row
    uses, is gone; the RTL page carry in `AddrBus.sv` is a compare, not a
    sum.
  - `NA_OUT_B` is `NA_OUT[13:0]` again from gates of its own, for a memory
    whose read-address loads are far apart.
  - The XCE force (`X` / `Y` high bytes, `SP` high, `oldXF`) is under the clock
    enable (`EN_r`), as every register load in the core is except the microcode
    ROM's output registers, which are timed at one clk. The stock term has no
    enable and loads in the middle of a step of two clks or more, where the
    accelerator's constraints give paths between core registers two clks. The
    values loaded at the step's edge are the same; `SPW[15:8]`, which nothing
    reads, can differ after an XCE that changes `SP`'s high byte, until the next
    step outside a reset sequence.
  - Memory contract (bench `+datalate`, probe `CPU_PROBE_DATALATE`): read
    port addressed by `NA_OUT`, clock-enabled by `RDY_OUT`; write port at
    `A_OUT`/`D_OUT`/`WE` on the step edge; a one-entry bypass serves a read of
    the byte written at the same edge (the bench returns garbage from the
    memory there, so the bypass is proven necessary and sufficient).

The Fmax probe projects that produced these numbers (`a2mega_cpu_probe_138b_*.gprj`)
were bring-up instruments and are no longer in the tree; they are in the git history.

## Gates

Three properties of this core are not visible in a build that merely works. They
hold in the microcode table, in the core's decimal arithmetic and in the
synthesized netlist, or the core is a different machine in a few steps, or is
timed on a false premise. Each has a check that exits non-zero on a finding.
The bench suite (`../sim/broker/run_gs_broker_sim.sh`) runs the first two before
it builds anything. No script runs the third: run it on the synthesized netlist
of each build (`impl/gwsynthesis/<project>.vg`), with the constraints file that
build used, before the build is used.

### The microcode table

    python3 boards/a2mega/hdl/twgs/fast/chk_fast_mcode.py [mcode.sv]
    python3 boards/a2mega/hdl/twgs/fast/gen_fast_mcode.py --check

`chk_fast_mcode.py` reads the tables as text and evaluates nothing. Comments
are removed (a string literal is passed over whole), and what it then reads must
be written the way the generator writes it: the eight tables and the two
constants `AF_FETCH` and `FETCH_ROW` as `localparam logic [..] NAME.. = ..`, each
given a value exactly once in the whole file and outside any `` `ifdef ``; every
table entry, both constants and the three literals of the fetch row a sized
binary constant (`N'b` with at most N digits of `0 1 x`) or one concatenation of
such constants; no compiler directive other than `` `ifdef `` / `` `ifndef `` /
`` `else `` / `` `elsif `` / `` `endif ``, and no macro. A file that is not
written so (an operator, a hex constant, a name or a replication in an entry, a
second declaration or a `parameter` of one of the ten names, a string that does
not end on its line) is refused before any property is looked at; a fetch-row
literal that is not written so is reported with the findings. It exits 1 in
either case, and 1 unless the properties its header lists hold. The deferred
decimal in `F65C816.sv` rests on them: which rows add (the two rows of each ADC
and SBC opcode and no others, 60), what they load and at what width, that they
end their instruction, that the fetch row loads nothing but PC (every field of
it is pinned, and so are its successor columns). The table exists twice, as the LUT
form's `M_TAB` / `AF_TAB` / `XT_TAB` / `SUCC_TAB` and as the block memory
`ROW_TAB` with step 1 in `ST1ROW_TAB`; the FPGA is built from the second. The
properties are checked on each form's own bits, the two forms must be the same
table (the fetch row and what follows it included), a row is defined in all its
bits or in none, the memory is zero where `M_TAB` defines nothing, and the
tables derived from the rows (`SUCC_TAB`, `NA_TAB`, `ST1_TAB`) must say what the
rows say, with every row that a row can go on to defined.

`gen_fast_mcode.py --check` writes nothing: it exits 1 unless `mcode.sv` is,
byte for byte, the file the generator writes from the stock core's table, and
passes `chk_fast_mcode.py`. (`gen_fast_mcode.py` alone rewrites `mcode.sv` and
runs the check on it; `-o FILE` writes elsewhere. The suite regenerates into its
work directory and compares.)

Not established: `chk_fast_mcode.py` does not show that the table is a 65C816.
A row changed alike in every form, in a field none of its properties names (an
LDA that loads X), passes it. So does a change to the logic around the tables
in `mcode.sv`, which it does not read: which of the file's modules the core
instantiates, how a table is indexed, how a row's columns are taken apart,
whether a module uses these ten names or others. Both differ from the
generator's output and fail `--check`, so `chk_fast_mcode.py` is the whole gate
only on a file that passes `gen_fast_mcode.py --check`. That the generator's
output is the stock machine is what the benches run against the stock core
show, for the opcodes and modes they execute.

### The deferred decimal

    OUT=<work dir> boards/a2mega/hdl/twgs/sim/dd/run_gs_dd_sim.sh

`../sim/dd/tb_gs_dd.sv` runs this core beside the stock core
(`../65C816/P65C816.sv`) on the same pins, and both against a model of decimal
ADC / SBC written in the bench, over programs it makes: a decimal ADC or SBC in
each of the fifteen addressing modes, in emulation mode and native with A 8 and
16 bits wide, both values of the carry, operands with and without invalid BCD
digits, and operands chosen for the longest carry chain (ADC with every pair of
digits adding up to 9, SBC with every digit equal to the operand's, a carry
in: the last term of the decimal carry lookahead); in the step after it an IRQ,
an NMI, ABORT, a reset, a reset pulse narrower than a clk, or the step refused
(the step enable held back, RDY low); then a follower that reads A or the
flags (another decimal instruction, each
conditional branch taken and not taken, PHA, PHP, TAX, TAY, TCD, TCS, XBA, STA,
CMP, BIT, ROL, ROR, REP, SEP, XCE, PLP, RTI, BRK, COP, MVN, MVP) or any other
opcode; ahead of half of the block moves 99 (9999) plus 01, whose decimal result
in C is 0000 or 0001 where the binary sum is neither, so that a block move
counting on a value the decimal result has not reached runs on; a binary ADC /
SBC as soon as one can come (behind the instruction that clears D, and as the
first instruction of an interrupt); and interrupt handlers that add in decimal,
are interrupted after their own decimal instruction, and return. Every clk it
compares the pins, A and P as the program sees them, and the other registers;
raw A and P may
differ from the stock core's only in the one step after a decimal instruction,
which is found from the stock core alone. Each case above is counted from the
stock core's state, and a run in which a required count is zero fails, as does
one in which raw A never differed (nothing was deferred) and one whose log holds
a line of the fast core's own checks (`... MISMATCH @...`: they print and go on,
so the script searches each log for them). Six runs of four million clks: the
board's configuration (rows in block RAM, a step every second
clk, with idle clks, with RDY, with the data bus held) and the LUT form with a
step in every clk. `FAST=<dir>` puts another copy of the core's sources to the
bench; `CLKS` and `JOBS` set the length and the number of processes. It takes
well under a minute.

Not established: the programs are random samples, not every operand value or
every sequence of instructions; where the stock core is wrong this core is
expected to be wrong in the same way (the decimal model is the one check that
does not share that); the core runs alone, on a memory of the bench, so nothing
of the broker, the socket or the near memory is in it; and it says nothing about
timing (whether the second adder's paths fit one step is the build's timing
report).

### The netlist

    python3 tools/gs_accel_netlist_check.py boards/a2mega/impl/gwsynthesis/a2mega_138B.vg \
        --core-regs 447 --copies 9 --dd on --index-regs 58,74,65,97,42,24,46,41 \
        --two-clk-regs 228 --not-decided 16 --into-core 6,29 \
        --exceptions 98,b84b578ab184e683 --sdc-text ac4323c8c4d0805a \
        --sdc boards/a2mega/hdl/a2mega_138b.sdc

(repository root; the numbers are those of `a2mega_138B.gprj` and of the tree's
constraints file; `tools/build120.sh` runs the same check on each 120 MHz
placement with the two values of its own constraints, which it holds. A core without the deferred decimal: `--core-regs 406
--copies 8 --dd off --index-regs 58,74,65,97,42,24,46`, the other numbers as
above.) `--exceptions` is the number of timing exceptions in the constraints
file and a hash of them; when that set changes, a person reads the changed
statements again before the value in this command is changed. `--sdc-text` is
a hash of the whole constraints file, and is changed the same way: only after
a person has read what changed in the file. The constraints
give the paths from the core's registers two clks. That is true while nothing
those paths end on can load in a step's first clk and no other statement of
the constraints gives a path of the core more than it should have, and
GowinSynthesis decides in every run which registers get their hold on the
clock enable and which on the D input. The check reads the netlist of one
build and its constraints file and exits 1 unless:

- every register of the core is held while the step-enable copies are 0, by its
  clock enable or by one LUT that returns its own output (each such register is
  listed: its loop from output to D is a one-clk path, one LUT long, that the
  constraints time at two); the core has `--core-regs` registers and no cell
  type the check does not know; its registers are on the copies' clock net; its
  asynchronous clears are one net, which is the output of one register, or its
  complement, and of nothing else, that register being neither the core's nor a
  step-enable copy or twin;
- the microcode ROM is block memory in one of two forms, which the check tells
  apart by what the netlist holds, all blocks of one form and exactly as many
  as the form has. As 24 `pROMX9`: each block's clock is the copies' clock net,
  its `CE` is tied high, its `RESET` tied low, `READ_MODE` is 0 and `BIT_WIDTH`
  9. As 12 `DPX9B`: the same for each of the two ports of each block (`CLKA` /
  `CLKB`, `CEA` / `CEB`, `RESETA` / `RESETB`, `READ_MODE0` / `READ_MODE1`,
  `BIT_WIDTH_0` / `BIT_WIDTH_1`), and for each port the write enable tied low
  and the three block-select pins tied low with the block-select value
  (`BLK_SEL_0` / `BLK_SEL_1`) 000. For either form that establishes that every
  read port of the ROM reads nine bits at every rising edge of the core's
  clock, is never reset and has no output register, and for the 12-block form
  also that no port is ever written or deselected: what the ROM puts out
  follows its address by one clk and no more, in every clk, in both forms
  alike. It does not establish what the blocks hold or how their ports are
  addressed;
- the copies are true copies (`--copies` of each of the five signals, one D net
  per signal, five different D nets, the clock enable tied high, a twin each);
- behind what gates each register of the core stand the copies of one index,
  all five signals of it, entering through one function at every value with the
  step enable 1; the registers per index are `--index-regs`; the highest index
  reaches only the near memory's read enables and the `g_line.nlo` registers;
  the one below it reaches exactly the `dd_*` registers' clock enables, each of
  which is the step enable itself (0 only while WAI or STP holds the core);
- the `dd_*` registers lead only to `A` and to `P` bits 7, 6, 1, 0;
- every statement of the constraints from the core's registers to pins names
  the read address (`ADB`) of block RAMs and nothing else, and each of those
  block RAMs is read on the very net that clocks the copies (not an inverter's
  output, not another clock), has a read enable that is exactly the step enable
  of the highest index, a reset that is 0 while the copies are 0, and no output
  register (`READ_MODE` 0, stated in the netlist);
- the registers outside the core that the constraints make two-clk destinations
  of the core (`--two-clk-regs` of them) do not load from a two-clk source in a
  step's first clk, none of them is a latch, a memory or a multiplier with a
  register in use, and exactly `--not-decided` of them are left undecided;
- the two-clk statements into the core's registers from outside it are as many,
  and their `-from` patterns name as many cells, as `--into-core` says (6
  statements; 29 cells: the near memory's 9 block RAMs, named by their read
  clock pin, and 20 registers);
- the timing exceptions of the constraints file (its `set_multicycle_path`,
  `set_max_delay`, `set_false_path` and `set_clock_groups` statements, each
  reduced to its words, comments gone, in file order) are as many as
  `--exceptions` says and have its hash (98 in the tree's file). The clocks,
  their periods and uncertainties and the input and output delays are not part
  of the set: a constraints file that differs in those alone has the same
  value. Without the option the count and the hash are printed and the set is
  named among the premises;
- the constraints file's text has the hash `--sdc-text` says. The hash is over
  every byte of the file, comments and report lines included, with only the
  numbers of the accelerator clock's `create_clock` line and of its
  `set_clock_uncertainty` line written as `#`; those two lines are printed and
  their values are not judged. This is what stands behind the reading of the
  file described below: the tool has a reader of its own, and where the two
  differ (what ends a statement, what opens a comment, a continued line) text
  this check takes for a comment or a report can be a live statement for the
  tool. With the option, no such text can enter the file without failing the
  check. Without it the hash is printed and named among the premises.

It exits 2, with one `ERROR` line and no result, when the netlist cannot be
read whole: a line it does not understand, a module missing or defined twice,
two cells of one name, a pin named twice on an instance, a port connected at
another width, a parameter of an instance set twice, a LUT `INIT` that is not a
hex value of its size, a net with two drivers, an instance of a type it does
not know (outside `u_acc/` the hard blocks it lists and protected IP are
accepted and not looked into), an input pin under `u_acc/` on a net that
nothing drives, a register under `u_acc/` with its D, clock, clock-enable,
set / reset or clear / preset pin not connected.

It also exits 2 on a constraints file it does not take whole, or that holds a
statement it refuses. The file is read against a closed list of commands, each
with a fixed grammar. That reading is this check's, not the tool's: it is a
first screen for a statement written in the ordinary way, and `--sdc-text` is
what covers the rest:

- a line is a comment when it begins with `//` or `#`, and a backslash as the
  last character of a line continues the statement on the next. Refused: `/*`
  or `*/` outside the braces of an object list, on a comment line too (a block
  comment is not read); a comment line that ends in a backslash or stands
  inside a continued statement; a backslash anywhere else; a control character
  other than a tab and the carriage return of a CR LF line end; outside
  comments, any character that is not printable ASCII;
- a statement is a command word, option words, numbers, `{...}` groups and
  object lists written `[get_regs|get_pins|get_ports|get_clocks|get_nets
  {...}]`, each set off from the next by a blank. Refused: a `;`, a quote, a
  `$`, any other bracket, an object list without braces, two of these run
  together;
- the commands are `create_clock`, `create_generated_clock`,
  `set_clock_groups`, `set_clock_uncertainty`, `set_input_delay`,
  `set_output_delay`, `set_false_path`, `set_multicycle_path`, `set_max_delay`
  and six `report_` commands, each with the options that the script's header
  lists for it and no others. So `set_min_delay`, `set_disable_timing`,
  `set_clock_latency`, `set_operating_conditions`, a `-through`, `-rise_from`
  / `-fall_to` and their like, a second file and every other Tcl are refused. A
  `set_multicycle_path` must say `-setup` or `-hold`, and it, `set_max_delay`
  and `set_false_path` must have `-from` or `-to`.

A pattern is read at its widest. `*` and `?` match any characters, `/`
included, and the pattern is tried against every name the netlist has: the
cells, the module instances (an instance stands for every cell below it), the
pins written `cell/PIN` and `cell/PIN[i]`, and the nets (a net stands for the
cell that drives it and for its pads); a pattern that matches no name but can
reach into a hard block or protected IP stands for that block. Every pattern
of an exception must also name something of its own list's kind (a flop, or
the inside of a hard block, for `get_regs`; a pin for `get_pins`; a port for
`get_ports`; a clock the file defines for `get_clocks`), because a tool may
drop a list that names nothing and the statement then covers everything. One
case is let through and printed with the result: in a two-clk statement that
names nothing of the core, or in its hold line, a `get_pins` pattern that
names nothing at all beside a pattern with the same pin name that names
block-RAM pins (the constraints spell a memory's name in both ways synthesis
may write it).

The core's clock is found from the netlist, whatever its name: exactly one
clock of the file must be put on the net that clocks the core's registers and
the copies. No such clock, two of them, a second clock of one name, a clock
put inside a hard block that has a pin on that net, and a clock or an input or
output delay put on a cell of a path from or into the core's registers or the
step enable's are refused.

The paths the check protects are those from, into and inside the core's
registers and microcode ROM and those from and into the step-enable copies,
their twins (`ce_r fa_q fb_q fh_q fx_q`) and the first-clk marker (`dec_ok`),
followed through the netlist's logic for one clk in each direction (clock pins
and asynchronous clear / preset pins apart). A statement covers such a path
when its `-from` names a cell the path starts at or passes, or is absent, or
is the core's clock, and its `-to` names a cell the path passes or ends at, or
is absent, or is the core's clock.

Accepted wherever they point, because they give no path more than a clk: a
`set_multicycle_path 1 -hold [-end]` with the `-from` and `-to`, word for
word, of a two-clk statement of the file (the hold check of that statement's
paths, put back to the edge the data leaves at), and a `set_max_delay` of one
period of the core's clock or less (that one only while every protected path
runs between rising edges of the core's clock, which the check reads from the
netlist: no end of one on another clock net, a falling-edge flop or a latch).
A `set_clock_groups` is refused when the core's clock is in two of its groups,
or when it names the core's clock, or has a single group, while a protected
path has an end that is not on that clock alone. Every other
`set_multicycle_path`, `set_max_delay` and `set_false_path` is refused (exit
2) when

1. its `-from` or its `-to` names a step-enable copy, a twin or the marker
   under any reading of its patterns, or by `get_pins` a pin of a LUT between
   one of them and a register;
2. it names the core (`u_acc/u_cpu` in a pattern, or under any reading a cell
   of the core) and is not `set_multicycle_path 2 -setup [-end]` either from
   the core's registers only (a `get_regs` list whose every pattern begins
   `u_acc/u_cpu/`) to the core's registers only or to a `get_regs` or
   `get_pins` list that names nothing of the core, or into the core's registers
   only from a `get_regs`, `get_pins` or `get_ports` list that names nothing of
   the core and is not the core's clock;
3. it names nothing of the core and covers a protected path all the same (a
   two-clk statement is judged with its lists read as their kinds say, every
   other statement under every reading of its patterns);
4. it is a `set_multicycle_path` with a pattern beginning `u_acc/` that is
   neither `2 -setup [-end]` nor the hold line of such a statement.

What is then left, and accepted: the two-clk statements of 2, which the checks
above examine (from the core) or list and count (into it); two-clk statements
between other objects (those with a pattern beginning `u_acc/` that end at
registers are listed with the result: as further two-clk sources where they
end at the destination registers above, as not examined otherwise); and false
paths, longer maximum delays and other multipliers that under no reading of
their patterns cover a protected path. Every one of them is in the set that
`--exceptions` pins, so a new statement of an accepted kind still fails the
check until it has been read.

Not established, and printed with every result as the premises taken as given:
that a step is never enabled in two successive clks (the benches assert it in
every clk; the netlist check shows only what happens in a clk whose step enable
is 0); that nothing uses what `wd_r` and `sreq_data` load in a step's first clk
(the 16 registers counted as not decided); the reset (`run_c` = 0); when the
two-clk sources outside the core change; and the two-clk statements INTO the
core's registers from outside it, which are listed with their lines, counted
against `--into-core` and not examined. Nor does it show that the netlist is
the source's (a register is judged by its logic and by the statements that name
it, whatever it is called), what the hard blocks and protected IP outside
`u_acc/` contain, the hold checks other than the hold line of a two-clk
statement, paths into asynchronous clear / preset pins, the period and the
uncertainty the constraints ask of the core's clock (both are printed; the
build's timing report states what was analysed), or anything place and route
does after synthesis. It takes the tool to read a statement of this grammar as
it is written here: a `get_regs` list as flops and nothing else (the microcode
ROM's blocks stand under `u_acc/u_cpu/` and are read in every clk; named by
the core-to-core statement they would be given two clks for a one-clk path),
`*` and `?` as matching no more than any run of characters, and a maximum
delay of one period as asking no less of a path than the clock does. Outside
the core a multiplier, a distributed RAM and a pad end every cone the check
follows: it does not look through them. It is a check of one netlist: run it
on the netlist of every build that is to be used.
