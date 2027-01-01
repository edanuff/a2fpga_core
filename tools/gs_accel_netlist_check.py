#!/usr/bin/env python3
"""Gate on a GowinSynthesis netlist (.vg) of a build with the S7 accelerator (gs_accel).

The accelerator's core takes a step in two clks, and the timing constraints give the
paths that start at its registers two clks (set_multicycle_path 2).  That is true only
while nothing those paths end on can load in a step's first clk, and while no other
statement of the constraints gives a path of the core more than it should have.  The
source says so; the netlist and the constraints file decide it, and GowinSynthesis is
free to put a hold on a register's D input instead of its clock enable, differently in
every run.  So run this on each build's own netlist (impl/gwsynthesis/<project>.vg),
with the constraints file that build used, before the build is used.  No build script
runs it.

  tools/gs_accel_netlist_check.py <netlist.vg> --core-regs 447 --copies 9 --dd on \
      --index-regs 58,74,65,97,42,24,46,41 --two-clk-regs 228 --not-decided 16 \
      --into-core 6,29 --exceptions N,HEX [--sdc FILE]

(the numbers of the board's build, a2mega_138B.gprj; N,HEX is the set of timing
exceptions that check (j) prints, and the value for the tree's constraints file stands
in the README beside this command; without a number its check reports what it finds and
requires nothing).  It exits 0 when every check below passes, 1 when one fails (one line
"FAIL (x) ..." per failure), and 2, with one line "ERROR ..." and nothing checked, when
the netlist or the constraints file could not be read as expected or the constraints
hold a statement that is refused below.

How the netlist is read.  Every line must be understood, every module defined once, no
parameter of an instance set twice, no net driven twice, every input pin of a cell under
u_acc/ on a net that something drives, and the D, clock, clock-enable, set / reset and
clear / preset pins of every register under u_acc/ connected.  An instance whose type is
neither a module of the file nor a primitive listed here stops the run (exit 2) when it
stands under u_acc/.  Outside u_acc/ the hard blocks named in OPAQUE (--primitive adds
one) and protected IP (a type written ~name) are accepted without being looked into:
they are listed, and a net that only they touch counts as driven.

How the constraints file is read.  Whole, against a closed list: every statement must be
one of the commands below, written in the grammar given for it.  Whatever is not taken
whole is exit 2; nothing is passed over.

  Lines.  A line whose first characters are // or # is a comment.  A backslash as the
  last character of a line continues the statement on the next.  Exit 2: /* or */
  outside the braces of an object list, on a comment line too (a block comment is not
  read; inside braces the two characters belong to a pattern such as u_acc/u_cpu/*); a
  comment line that ends in a backslash or stands inside a continued statement; an empty
  line inside one; a file that ends inside one; a backslash anywhere else; a carriage
  return that is not part of a line end; any other control character but a tab, and a
  Unicode line separator, anywhere; a character that is not printable ASCII outside a
  comment.

  Words.  A statement is a command word followed by words (letters, digits, _ . + -),
  {...} groups and object lists  [get_regs|get_pins|get_ports|get_clocks|get_nets
  {patterns}], each set off from the next by a blank.  A ';', a quote, a '$', any other
  bracket, an object list without braces, nested braces, and two of these run together
  are exit 2.  A pattern is made of the characters of netlist names and * and ?.

  Commands.  Options in any order, each once (-group any number of times); an option, a
  value or an object list that is not shown here is exit 2:
     create_clock -name N -period P [-waveform {a b}] [-add] AT
     create_generated_clock -name N -source AT [-master_clock N] [-divide_by n]
          [-multiply_by n] [-duty_cycle x] [-phase x] [-offset x] [-invert] [-add] AT
     set_clock_groups -asynchronous|-exclusive -group [get_clocks {..}] ...
     set_clock_uncertainty V [-setup|-hold] [-from [get_clocks {..}]] [-to [get_clocks {..}]]
     set_input_delay | set_output_delay -clock N V [get_ports {..}] [-clock_fall]
          [-max|-min] [-rise|-fall] [-add_delay] [-source_latency_included]
     set_false_path [-from L] [-to L]
     set_multicycle_path N -setup|-hold [-start|-end] [-from L] [-to L]
     set_max_delay V [-from L] [-to L]
  AT is one [get_pins|get_ports|get_nets {..}], L one [get_regs|get_pins|get_ports|
  get_clocks {..}].  The value of set_multicycle_path (a whole number) and of
  set_max_delay is the first word after the command, written in digits; the last three
  commands need -from or -to, set_clock_uncertainty too, and its value is not negative.
  The report commands (REPORTS) take words, options and object lists in any order: they
  change nothing that is timed.  So set_min_delay, set_disable_timing,
  set_clock_latency, set_operating_conditions, a -through, -rise_from / -fall_to and
  their like, a second file and every other Tcl are exit 2.

The timing exceptions of the file are its set_multicycle_path, set_max_delay,
set_false_path and set_clock_groups statements: the only commands taken that can remove
a check or loosen one.

What a pattern names.  * is any run of characters and ? any one character, '/' included
(the widest reading; a tool whose * stops at '/' names a part of it).  A bracket is the
character itself, as in a bit select, and as one more reading a set of characters.
Each pattern is matched, whole, against every name the flattened netlist has: its leaf
cells; its module instances (an instance stands for every cell below it); the pins,
written cell/PIN and cell/PIN[i] for every bit; and the nets under every name they have
in the hierarchy, with a bus index and without (a net stands for the cell that drives
it and for its pads).  A pattern that matches no name can still reach into a hard block
or protected IP, whose inside is not in the netlist; it then stands for that block.
Two readings of each list are kept:
   as its kind says   get_regs: the flops, memories and other cells of those names that
                      hold state; get_pins: the cells whose pins are named; get_ports:
                      the pads of the top-level nets named;
   every reading      all of the above together, whatever the kind.
A get_clocks list names clocks that the file defines, by their names (a name it does not
define is exit 2).  Every pattern of an exception must name something as its list's kind
says - a flop, or the inside of a hard block, for get_regs; a pin for get_pins; a port
for get_ports - because a list that names nothing may be dropped by a tool, and the
statement then covers everything.
One case is let through and listed under (j): a get_pins pattern that names nothing
under any reading, in a two-clk statement (or its hold line) that names nothing of the
core, beside a pattern of the same list that has the same pin name and names block-RAM
pins, all that the list names being block RAMs (the alternate spelling of a memory that
synthesis names one way or the other).

The clocks.  Each clock name is defined once.  Which clock is the core's is found from
the netlist, not from a name: exactly one clock of the file must be put on the net that
clocks the core's registers and the step-enable copies (by a pin, a port or a name of
that net).  None, or two, is exit 2; so is a clock whose target names nothing, a clock
put inside a hard block or protected IP that has a pin on that net (which clock the core
gets could then not be told), and a clock, an input delay or an output delay put on a
cell that a path from or into the core's registers or the step enable's starts at,
passes or ends at (it would cut the path in two).  As an end of a statement the core's
clock is its name in a get_clocks list, a get_pins pattern that matches the pin driving
a net it is put on, and a get_ports pattern that matches such a net; where every reading
counts, also any name of such a net and the cell that drives it.  The period that a
maximum delay is compared with is that clock's (a generated clock has none).  Its
period, and the uncertainty the file puts on it, are printed and not judged.

The paths that are protected.  From the netlist: the core's registers and microcode ROM,
the logic their outputs pass within a clk and the cells that logic ends at; the logic in
front of their inputs and the cells it starts at (the clock pins and the asynchronous
clear / preset pins apart); and the same for the step-enable copies, their twins and the
first-clk marker (--marker).  A statement COVERS such a path when its -from names a cell
the path starts at or passes (or there is no -from, or the -from is the core's clock)
and its -to names a cell it passes or ends at (or there is no -to, or it is the core's
clock); a data input pin of the cell at the end, and an output pin of the cell at the
start, count like a cell on the way.  A list of other clocks stands for the cells at
the far end of those paths that are not clocked by the core's clock net alone.

How the exceptions are sorted, in file order.  A set_clock_groups is exit 2 when the
core's clock is in two of its groups, or when it names the core's clock (or has one
group only) while a cell at the far end of a protected path is not on the core's clock
alone; otherwise it cuts no protected path.  Of the other three, two kinds loosen
nothing and are accepted wherever they point:
     set_multicycle_path 1 -hold [-end] ...   with the -from and -to, word for word, of a
                                              two-clk statement of the file (the hold check
                                              of a two-clk path, put back to the edge the
                                              data leaves at)
     set_max_delay <one period of the core's clock or less> ...
(the second only while every protected path runs between rising edges of that one clock,
which is read from the netlist: no cell at an end of one is on another clock net, a
falling-edge flop or a latch.  A maximum delay of a period then gives none of them more
than a clk).  Every other statement gives what it covers more than a clk, or no timing
at all, and is exit 2 when
  1. its -from or its -to names a step-enable copy, a twin of one or the first-clk
     marker, under any reading of its patterns (a list of the core's registers is read
     as registers), or by get_pins names a pin of a logic cell between one of them and
     a register: what leaves those registers, and what they load, has one clk.
  2. it names the core (u_acc/u_cpu in a pattern, or under any reading a cell under
     u_acc/u_cpu/) and is not one of
       set_multicycle_path 2 -setup [-end] -from <core registers only>
            -to <core registers only | get_regs or get_pins naming nothing of the core>
       set_multicycle_path 2 -setup [-end]
            -from <get_regs, get_pins or get_ports naming nothing of the core, and not
                   the core's clock>
            -to <core registers only>
     where "core registers only" is a get_regs list whose every pattern begins with
     u_acc/u_cpu/.  So a false path, a longer maximum delay, another multiplier, -start,
     a hold line without its two-clk statement, a -from or a -to that mixes the core's
     registers with others, a missing -from or -to, and a clock or a port as -to are all
     refused.
  3. it names nothing of the core but covers a protected path all the same.  A two-clk
     statement (2 -setup [-end]) is judged with its lists read as their kinds say, every
     other statement with every reading of its patterns.
  4. it is a set_multicycle_path with a pattern that begins u_acc/ and is not the
     two-clk form or the hold line of one.
What is left and accepted: the two-clk statements of 2; two-clk statements between
other objects (those with a pattern that begins u_acc/ and a get_regs -to are listed
with (h): as further two-clk sources where they end at its registers, as not examined
otherwise); and false paths, longer maximum delays and other multipliers that under no
reading of their patterns cover a protected path.

How a value is decided.  The netlist is flattened to its leaf cells.  A set of register
outputs is given values (the PREMISE), every other net is unknown, and the logic is
evaluated LUT by LUT with the INIT values of the netlist: a LUT's output is 0 or 1 only if
it is that for every value of its unknown inputs.  A net decided this way does not move
while the unknown nets are still settling.  The premises are
   S1   every copy of ce_c, fa_c and fb_c is 0;
   S2   every copy of ce_c and fa_c is 0 and (fb_c, fh_c, fx_c) is one of the seven
        values other than (1, 1, 1), all copies of one signal alike: the seven cases of
        "the core's step enable  ce_c | fa_c | (fb_c & fh_c & fx_c)  is 0".
A register is HELD under a premise when its synchronous set / reset pin evaluates to 0 and
its clock enable evaluates to 0.

Checks
 (a) every register under u_acc/u_cpu/ is held under S1 and under each case of S2.  A
     register that is not held by its clock enable is accepted only in one shape: its D
     pin is driven by ONE LUT that has as direct inputs the register's own output and a
     step-enable net (a copy, or logic behind the copies whose value the premise decides),
     and whose INIT returns the register's output for both its values whatever the
     undecided inputs are.  A D input that returns the output through two cells or more
     is a failure, also where the evaluation finds it equal.  Each accepted register is
     listed (line "D=Q ...", with how far the step-enable net is behind the copies): its
     output-to-D loop is one LUT long but is timed by the constraints as a two-clk path,
     so the build's timing script should report it against one period.  The registers
     are on the copies' clock, on its rising edge.  Their asynchronous clear / preset
     pins are ONE net (a register may have none), and that net is the output of one
     register, or its complement, with nothing else behind it; the register is listed,
     and is neither one of the core's nor a step-enable copy or twin.
 (b) the number of registers under u_acc/u_cpu/ is not zero, and equals --core-regs.
 (c) every cell under u_acc/u_cpu/ is of a type listed here: a latch, a memory other than
     the microcode ROM, or an unlisted primitive fails.  The microcode ROM is block
     memory in one of two forms, told apart by what the netlist holds, all of one form
     and exactly as many as the form has:
       24 pROMX9   clock CLK on the net that clocks the step-enable copies; CE tied high;
                   RESET tied low; READ_MODE 1'b0; BIT_WIDTH 9;
       12 DPX9B    for port A and for port B: its clock on that net; CEA / CEB tied
                   high; RESETA / RESETB tied low; WREA / WREB tied low; the three bits
                   of BLKSELA / BLKSELB tied low and BLK_SEL_0 / BLK_SEL_1 3'b000;
                   READ_MODE0 / READ_MODE1 1'b0; BIT_WIDTH_0 / BIT_WIDTH_1 9.
     That is: each port reads nine bits at every rising edge of the core's clock, is
     always selected, is never reset and (DPX9B) never written, and has no output
     register, so what it reads follows its address by one clk and no more.  A parameter
     that the netlist does not state fails like a wrong one.
 (d) for each of ce_c, fa_c, fb_c, fh_c, fx_c in u_acc/u_brk there are CE_COPIES flops
     (the number is read from the netlist; --copies requires a value) of one type with one
     D net, one clock, the clock enable tied high and one clear, and with distinct output
     nets; the five signals have five different D nets; and each has a twin (ce_r, fa_q,
     fb_q, fh_q, fx_q) on the same D, clock, enable and clear.
 (e) what the step enable IS at each register, not only that it can be 0.  Behind what
     gates a core register at an edge - its clock enable (its D input where the hold is
     there) and a synchronous set / reset that is not tied low - stand the copies of
     exactly ONE index and all FIVE signals of it, no undriven net, and at each of the 25
     values of those five at which  ce | fa | (fb & fh & fx)  is 1 the gating net is one
     and the same logic of the other nets: the five copies enter through that function
     and no other.  The registers behind each index are listed and counted; --index-regs
     requires the counts.  The highest index reaches only the read enables of the near
     memory's block RAMs and the clock enables of the u_acc/g_line.nlo registers.  With
     the deferred decimal (--dd on) the index below it reaches exactly the clock enables
     of the dd_* registers, those enables hang off no other index, and each is exactly
     ce | fa | (fb & fh & fx) of that index and 0 while WAIExec or STPExec is 1, for every
     value of those nets, with nothing else behind it: a dd_* register loads in every
     step the core takes.
 (f) (--dd on) everything that depends on a dd_* register ends at the D or CE pins of
     A_* and the D pins of P bits 7, 6, 1, 0, nowhere else.
 (g) the near memory: EVERY statement of the constraints from the core's registers to
     pins must name the read address (ADB) of block RAMs and no other pin or cell, and
     one block RAM at least.  Each of those block RAMs
       - is read on the net that clocks the step-enable copies: its CLKB is that net
         itself, not an inverter's output and not another clock;
       - has a RESET that evaluates to 0 under S1 and each case of S2;
       - has a read enable (CEB) that is exactly  ce | fa | (fb & fh & fx)  of the
         highest copy index for all 32 values of its five copies, with nothing else
         behind it;
       - has no output register: READ_MODE 1'b0 (READ_MODE1 of a DPB / DPX9B), stated.
 (h) the registers outside the core that the constraints make two-clk destinations of
     the core's registers: every two-clk statement whose -from names the core's registers
     only and whose -to is a get_regs list.  A cell those patterns name that holds state
     and is not a flop (a latch, a RAM16, a block RAM, a multiplier that does not have
     every one of its registers bypassed) fails.  The premises are those
     above with each twin at its copy's value, the --assume values, and the first-clk
     marker (--marker) at 0 when the netlist shows it to be the registered complement of
     the step enable.  Each register gets one verdict:
       held         its synchronous set / reset and its clock enable evaluate to 0;
       not held     it can load, but neither its clock enable nor what it loads depends
                    on a register or memory that the constraints make a two-clk source
                    for it (followed through the logic; an input is dropped where the
                    premise makes the cell's output independent of it);
       FAIL         it can load, and its enable or its data depends on such a source, or
                    on a net that nothing drives;
       NOT DECIDED  as FAIL, for a register named with --use-contract (see below).
     --two-clk-regs requires the number of registers the patterns name, --not-decided the
     number reported NOT DECIDED: a register that moves into a pattern, or into the
     --use-contract names, changes one of them.
 (i) the two-clk statements INTO the core's registers from outside it are listed, each
     with its line, its source patterns and what those name.  They are not examined
     (premise 5 below).  --into-core requires their number and the number of cells that
     their sources name together (a register by a get_regs pattern, any cell by one of
     its pins, a pad by its port), so a statement added, or a pattern that takes in
     more, is a failure.
 (j) the set of timing exceptions.  The exceptions of the file, each written as its
     words with one blank between them, comments gone, in file order, one to a line,
     are counted and hashed (sha256, first 16 hex digits); both are printed.
     --exceptions N,HEX requires that number and that hash: a statement added, taken
     out, moved or reworded is a failure.  What the sorting above lets through is only
     what it can show to cover no protected path; whether an accepted statement is
     wanted, and everything under "does not decide" below, is for a person to read, and
     the option records which set was read.  The clocks, the uncertainties and the
     input and output delays are not part of the set.
 (k) the text of the constraints file.  (a) to (j) read the file by the grammar above,
     and the tool has a reader of its own: where the two differ (what ends a statement,
     what opens a comment, a continued line), text this check passes over can be a live
     statement for the tool.  So the file's bytes are hashed whole (sha256, first 16 hex
     digits), comments and report lines included, with only the numbers of the core
     clock's own create_clock line and of its set_clock_uncertainty line written as #;
     the hash and those two lines are printed.  --sdc-text HEX requires that hash: any
     other change to the file, in any place, is a failure until a person has read the
     file again and changed the option.  Without the option this is a premise.

What rests on an assumption.  A LUT or multiplexer output that the evaluation decides is
taken not to glitch while its undecided inputs move.  Every "held" above, by clock enable
or by D = Q, rests on that; so does the two-clk step itself.  Of the constraints: that
the tool reads a statement of the grammar above as written there; that its * and ? match
no more than any run of characters; that a get_regs list names flops and nothing else
(the microcode ROM's blocks stand under u_acc/u_cpu/ and are read in every clk: named by
the core-to-core statement they would be given two clks for a one-clk path); and that a
maximum delay of one period asks no less of a path than the clock does.

What this does not decide (1 to 5 are printed with the result, as premises, where they
apply; so is 7 when --exceptions is not given):
  1. that the step enable is never 1 in two successive clks.  Every check here shows what
     happens in a clk whose step enable is 0; that a first clk is such a clk is the
     broker's sequencing, which the benches assert in every clk and this does not see.
  2. the --assume values (default u_acc/u_brk/run_c = 1).  With run_c 0 the step
     registers load the core's address in every clk; the core is then in reset, and
     whether a load in the clks around the reset's edges is used is not examined.
  3. the --use-contract registers (default u_acc/u_brk/wd_r, u_acc/u_brk/sreq_data).  By
     the source they load the core's write data in a step's first clk as well: wd_r in
     every clk, sreq_data in a clk the sequencer's state names.  That is right only if
     nothing uses what they then hold, which is a property of the logic that reads them
     over several clks.  They are reported NOT DECIDED and counted in the result line;
     "--use-contract none" turns them into failures.
  4. when the other two-clk sources of these registers change (the constraints also give
     two clks from the near memory, g_line.nlo and some of the broker's own registers
     into them).  The verdicts count those as two-clk sources, so a "held" or "not held"
     register is safe from them in a first clk; that they change at no other time is not
     examined, except what (g) and (h) show for the near memory and g_line.nlo.
  5. the two-clk statements into the core's registers from registers and memories
     outside it (i): that what they name changes only at a step's edge, or is not used
     by the core in a step's first clk.
  6. the two-clk statements between registers outside the core: listed, not examined.
  7. that the set of timing exceptions is one a person has read (j).
  8. that the tool reads the constraints file as this check does (k), when --sdc-text is
     not given; and, always, the core clock's period and setup uncertainty, which are
     printed and not judged.

Not covered at all: that the copies' D nets are the five signals the source names (the
copies, their twins and the function are checked; what is computed into them is the
broker's, and the benches'); whether the netlist is the source's (a register may carry
any name: it is judged by its logic and by the statements that name it); the period and
the uncertainty the constraints ask of the core's clock (printed; the build's timing
report states what was analysed); the hold checks, but for the hold line of a two-clk
statement; paths into the asynchronous clear / preset pins; what the microcode ROM
holds (its ports are checked, its contents are the generator's and its own check's);
block-RAM output timing; the inside of the
hard blocks and protected IP outside u_acc/; a cell outside the core that is neither
plain logic nor a register or block RAM (a multiplier, a distributed RAM, a pad): a cone
followed here ends at it; and anything place and route changes after synthesis.

Python 3 standard library only.  Nothing is written; no cache.
"""
import argparse
import bisect
import collections
import hashlib
import itertools
import os
import re
import sys
import time

X = 2                      # the unknown value of the ternary evaluation
C0, C1 = 0, 1              # net ids of the constants

# ------------------------------------------------------------------ primitives
FLOPS = {}                 # type -> (sync pins, async pins, has CE)
for _n in ("", "N"):
    for _k, _sync, _async in (("", (), ()), ("S", ("SET",), ()), ("R", ("RESET",), ()),
                              ("P", (), ("PRESET",)), ("C", (), ("CLEAR",))):
        for _e in ("", "E"):
            FLOPS["DFF" + _n + _k + _e] = (_sync, _async, _e == "E")
LATCHES = set("DL" + n + k + e for n in ("", "N") for k in ("", "C", "P") for e in ("", "E"))
LUTS = {"LUT1": 1, "LUT2": 2, "LUT3": 3, "LUT4": 4}
MUXES = ("MUX2_LUT5", "MUX2_LUT6", "MUX2_LUT7", "MUX2_LUT8", "MUX2")
BSRAM = ("SDPB", "SDPX9B", "DPB", "DPX9B", "pROM", "pROMX9", "SP", "SPX9")
OUTPUTS = {"ALU": ("SUM", "COUT"), "INV": ("O",), "ROM16": ("DO",), "VCC": ("V",), "GND": ("G",),
           "SDPB": ("DO",), "SDPX9B": ("DO",), "DPB": ("DOA", "DOB"), "DPX9B": ("DOA", "DOB"),
           "pROM": ("DO",), "pROMX9": ("DO",), "SP": ("DO",), "SPX9": ("DO",),
           "RAM16S1": ("DO",), "RAM16S2": ("DO",), "RAM16S4": ("DO",),
           "RAM16SDP1": ("DO",), "RAM16SDP2": ("DO",), "RAM16SDP4": ("DO",),
           "IBUF": ("O",), "OBUF": ("O",), "TBUF": ("O",), "IOBUF": ("O", "IO"),
           "TLVDS_IBUF": ("O",), "TLVDS_OBUF": ("O", "OB"), "TLVDS_IOBUF": ("O", "IO", "IOB"),
           "ELVDS_IBUF": ("O",), "ELVDS_OBUF": ("O", "OB"), "ELVDS_IOBUF": ("O", "IO", "IOB"),
           "ODDR": ("Q0", "Q1"), "IDDR": ("Q0", "Q1"), "IODELAY": ("DO", "DF"), "MULT12X12": ("DOUT",)}
for _t in LUTS: OUTPUTS[_t] = ("F",)
for _t in MUXES: OUTPUTS[_t] = ("O",)
for _t in FLOPS: OUTPUTS[_t] = ("Q",)
for _t in LATCHES: OUTPUTS[_t] = ("Q",)
COMB = set(LUTS) | set(MUXES) | {"ALU", "INV", "ROM16"}     # a signal passes through these within a clk
PADS = ("IOBUF", "TLVDS_IOBUF", "ELVDS_IOBUF")
# hard blocks whose pins this check does not know: accepted outside u_acc/ only, where a net that
# has no other driver is taken as driven by the block (--primitive adds a type)
OPAQUE = {"GSR", "PLL", "PLLA", "GTR12_QUAD", "GTR12_UPAR"}
# cells that hold no state and are not registers: a name of theirs may match a get_regs pattern
# (a multiplier is one of them only with all its registers bypassed: holds_state)
STATELESS = COMB | {"VCC", "GND", "IBUF", "OBUF", "TBUF", "IOBUF", "TLVDS_IBUF", "TLVDS_OBUF", "TLVDS_IOBUF",
                    "ELVDS_IBUF", "ELVDS_OBUF", "ELVDS_IOBUF"}
MULT_REGS = ("AREG_CLK", "BREG_CLK", "OREG_CLK")           # a MULT12X12's registers: "BYPASS" when not in use
# the pin of a pad cell that is the port
PORT_PINS = {"IBUF": ("I",), "OBUF": ("O",), "TBUF": ("O",), "IOBUF": ("IO",),
             "TLVDS_IBUF": ("I", "IB"), "TLVDS_OBUF": ("O", "OB"), "TLVDS_IOBUF": ("IO", "IOB"),
             "ELVDS_IBUF": ("I", "IB"), "ELVDS_OBUF": ("O", "OB"), "ELVDS_IOBUF": ("IO", "IOB")}
CLOCK_PINS = ("CLK", "CLKA", "CLKB")                       # the clock pins of a register and of a block memory
# the read-mode parameter of a block RAM's read port (port B)
READ_PORT = {"SDPB": "READ_MODE", "SDPX9B": "READ_MODE", "DPB": "READ_MODE1", "DPX9B": "READ_MODE1"}
# what may stand under u_acc/u_cpu/ (check c)
CORE_COMB = set(LUTS) | set(MUXES) | {"ALU", "INV", "VCC", "GND"}
# the microcode ROM, in either of two forms: type -> (number of blocks, its read ports, each
# (clock, clock enable, reset, write enable, block select, READ_MODE, BIT_WIDTH and BLK_SEL parameter))
CORE_ROM = {"pROMX9": (24, (("CLK", "CE", "RESET", None, None, "READ_MODE", "BIT_WIDTH", None),)),
            "DPX9B": (12, (("CLKA", "CEA", "RESETA", "WREA", "BLKSELA", "READ_MODE0", "BIT_WIDTH_0", "BLK_SEL_0"),
                           ("CLKB", "CEB", "RESETB", "WREB", "BLKSELB", "READ_MODE1", "BIT_WIDTH_1", "BLK_SEL_1")))}

CORE = "u_acc/u_cpu/"
BRK = "u_acc/u_brk/"
FAMILIES = ("ce_c", "fa_c", "fb_c", "fh_c", "fx_c")
TWINS = {"ce_c": "ce_r", "fa_c": "fa_q", "fb_c": "fb_q", "fh_c": "fh_q", "fx_c": "fx_q"}
DEFAULT_NMEM_PINS = ("*nmem_*_s/ADB*", "*nmem/bram/ADB*")


class ReadError(Exception):
    pass


def holds_state(c):
    """Can a get_regs pattern mean this cell?  Plain logic, constants and pads cannot; a multiplier
    cannot while every one of its registers is bypassed, and that is what its parameters must say."""
    if c.typ == "MULT12X12":
        regs = [k for k in c.params if k.endswith("REG_CLK")]
        return not (all(k in c.params for k in MULT_REGS) and all(c.params[k].strip('"') == "BYPASS" for k in regs))
    return c.typ not in STATELESS


# ------------------------------------------------------------------ netlist text -> modules
class Module:
    __slots__ = ("name", "dirs", "rng", "insts", "params")

    def __init__(self, name):
        self.name = name
        self.dirs = {}       # port -> input / output / inout
        self.rng = {}        # declared name -> (msb, lsb) or None
        self.insts = []      # (type, name, {pin: expression text})
        self.params = {}     # instance -> {parameter: value text}


_ID = r'(?:\\\S+ |[A-Za-z_][A-Za-z0-9_$]*)'
_RE_MODULE = re.compile(r'^module\s+(' + _ID + r')\s*\(')
_RE_DECL = re.compile(r'^(input|output|inout|wire)\s*(?:\[\s*(-?\d+)\s*:\s*(-?\d+)\s*\])?\s*(.*?);\s*$')
_RE_INST = re.compile(r'^\s*(' + _ID + r')\s*(' + _ID + r')\s*\(\s*$')
_RE_PIN = re.compile(r'^\s*\.(' + _ID + r')\s*\((.*)\)\s*,?\s*$')
_RE_DEFP = re.compile(r'^\s*defparam\s+(' + _ID + r')\s*\.\s*(\w+)\s*=\s*(.*?);\s*$')
_RE_NAMES = re.compile(_ID)


def _ident(tok):
    tok = tok.strip()
    return tok[1:] if tok.startswith("\\") else tok


def read_modules(path):
    """-> ({name: Module}, [lines that were not understood])"""
    mods, odd = {}, []
    cur = inst = None
    header = protected = False
    try:
        fh = open(path, errors="replace")
    except OSError as e:
        raise ReadError("cannot open the netlist: %s" % e)
    with fh:
        for lno, raw in enumerate(fh, 1):
            s = raw.rstrip("\n")
            if s.startswith("`pragma protect"):
                if "begin_protected" in s: protected = True
                elif "end_protected" in s: protected = False
                continue
            if protected:
                continue
            t = s.strip()
            if cur is None:
                m = _RE_MODULE.match(s)
                if m:
                    cur = Module(_ident(m.group(1)))
                    if cur.name in mods:
                        raise ReadError("module %s is defined twice (line %d)" % (cur.name, lno))
                    mods[cur.name] = cur
                    header = not t.endswith(");")
                elif t and not t.startswith("//") and not t.startswith("`"):
                    odd.append((lno, "<outside a module>", t[:100]))
                continue
            if header:
                if t == ";" or t.endswith(");"): header = False
                continue
            if inst is not None:
                m = _RE_PIN.match(s)
                if m:
                    pin = _ident(m.group(1))
                    if pin in inst[2]:
                        raise ReadError("pin %s twice on instance %s of %s (line %d)" % (pin, inst[1], cur.name, lno))
                    inst[2][pin] = m.group(2).strip()
                elif t.startswith(");"):
                    cur.insts.append((inst[0], inst[1], inst[2])); inst = None
                elif t:
                    raise ReadError("line %d inside instance %s of %s not understood: %s" % (lno, inst[1], cur.name, t[:100]))
                continue
            if t.startswith("endmodule"):
                cur = None
                continue
            if not t or t.startswith("//"):
                continue
            m = _RE_DECL.match(s)
            if m:
                kind, hi, lo, names = m.groups()
                for nm in _RE_NAMES.findall(names):
                    nm = _ident(nm)
                    if kind != "wire": cur.dirs[nm] = kind
                    if hi is not None: cur.rng[nm] = (int(hi), int(lo))
                    else: cur.rng.setdefault(nm, None)
                continue
            m = _RE_DEFP.match(s)
            if m:
                par = cur.params.setdefault(_ident(m.group(1)), {})
                if m.group(2) in par:
                    raise ReadError("parameter %s of instance %s in %s is set twice (line %d): which value a tool takes is its own choice" % (
                        m.group(2), _ident(m.group(1)), cur.name, lno))
                par[m.group(2)] = m.group(3).strip()
                continue
            m = _RE_INST.match(s)
            if m and m.group(1) not in ("module", "assign", "defparam"):
                inst = [_ident(m.group(1)), _ident(m.group(2)), {}]
                continue
            odd.append((lno, cur.name, t[:100]))
    if cur is not None or inst is not None:
        raise ReadError("the netlist ends inside a module or an instance")
    return mods, odd


_RE_TOK = re.compile(r'\s*(' + _ID + r"|\d+'[bhdo][0-9a-fA-FxzXZ_?]+|\[\s*-?\d+\s*(?::\s*-?\d+\s*)?\]|[{},])")


def _bits(mod, expr):
    """a port expression -> [('n', name, bit or None) | ('c', 0 or 1) | ('x',)], msb first"""
    toks, pos = [], 0
    expr = expr + " "                    # an escaped name ends at white space
    while pos < len(expr):
        m = _RE_TOK.match(expr, pos)
        if not m:
            if expr[pos:].strip() == "": break
            raise ReadError("expression not understood in %s: %s" % (mod.name, expr[:100]))
        toks.append(m.group(1)); pos = m.end()
    out, i = [], 0
    while i < len(toks):
        t = toks[i]; i += 1
        if t in ("{", "}", ","):
            continue
        if t[0].isdigit():
            w, rest = t.split("'"); w = int(w); base = rest[0].lower(); val = rest[1:].replace("_", "")
            if base == "b": bs = val
            elif base == "h": bs = "".join(format(int(c, 16), "04b") if c in "0123456789abcdefABCDEF" else "xxxx" for c in val)
            elif base == "o": bs = "".join(format(int(c, 8), "03b") if c in "01234567" else "xxx" for c in val)
            else: bs = bin(int(val))[2:]
            bs = bs.rjust(w, "0")[-w:]
            out.extend(("c", int(ch)) if ch in "01" else ("x",) for ch in bs)
            continue
        if t[0] == "[":
            raise ReadError("select without a name in %s: %s" % (mod.name, expr[:100]))
        nm = _ident(t)
        if i < len(toks) and toks[i][0] == "[":
            nums = [int(v) for v in re.findall(r'-?\d+', toks[i])]; i += 1
            if len(nums) == 1:
                out.append(("n", nm, nums[0]))
            else:
                h, l = nums
                out.extend(("n", nm, b) for b in range(h, l + (-1 if h >= l else 1), -1 if h >= l else 1))
        else:
            r = mod.rng.get(nm)
            if r is None:
                out.append(("n", nm, None))
            else:
                h, l = r
                out.extend(("n", nm, b) for b in range(h, l + (-1 if h >= l else 1), -1 if h >= l else 1))
    return out


# ------------------------------------------------------------------ modules -> flat cells and nets
class Cell:
    __slots__ = ("name", "typ", "pins", "params", "mod")

    def __init__(self, name, typ, pins, params, mod):
        self.name, self.typ, self.pins, self.params, self.mod = name, typ, pins, params, mod


class Netlist:
    """cells: leaf cells with pins {pin: [net id, msb first]} (None: an unconnected / x bit)
    drv: net -> (cell index, pin) for the output pins of known primitives
    loads: net -> [(cell index, pin)] (input pins of primitives, every pin of an unknown cell)"""

    def name(self, net):
        if net is None: return "<open>"
        if net == C0: return "GND"
        if net == C1: return "VCC"
        return self.names.get(net, "net%d" % net)


def flatten(mods, top="top", opaque=OPAQUE):
    if top not in mods:
        raise ReadError("no module '%s' in the netlist" % top)
    parent = [0, 1]
    label = ["GND", "VCC"]
    ids = {}

    def find(a):
        r = a
        while parent[r] != r: r = parent[r]
        while parent[a] != r: parent[a], a = r, parent[a]
        return r

    def union(a, b):
        ra, rb = find(a), find(b)
        if ra == rb: return
        if ra > rb: ra, rb = rb, ra
        if rb <= 1:
            raise ReadError("the netlist ties VCC to GND (%s / %s)" % (label[a], label[b]))
        parent[rb] = ra

    def nid(path, nm, bit):
        k = (path, nm, bit)
        v = ids.get(k)
        if v is None:
            v = len(parent); parent.append(v); ids[k] = v
            label.append(path + nm + ("" if bit is None else "[%d]" % bit))
        return v

    def conn(mod, path, expr):
        r = []
        for b in _bits(mod, expr):
            if b[0] == "c": r.append(b[1])
            elif b[0] == "x": r.append(None)
            else: r.append(nid(path, b[1], b[2]))
        return r

    cells, unknown, width = [], collections.Counter(), []
    stack = [(top, "")]
    while stack:
        mname, path = stack.pop()
        mod = mods[mname]
        for typ, iname, pins in mod.insts:
            if typ in mods:
                sub, sp = mods[typ], path + iname + "/"
                for pin, expr in pins.items():
                    if pin not in sub.dirs:
                        raise ReadError("%s%s: '%s' is not a port of %s" % (path, iname, pin, typ))
                    if expr == "": continue
                    outer = conn(mod, path, expr)
                    r = sub.rng.get(pin)
                    if r is None:
                        inner = [nid(sp, pin, None)]
                    else:
                        h, l = r
                        inner = [nid(sp, pin, b) for b in range(h, l + (-1 if h >= l else 1), -1 if h >= l else 1)]
                    if len(inner) != len(outer): width.append((path + iname, pin, len(inner), len(outer)))
                    for a, b in zip(reversed(inner), reversed(outer)):
                        if b is not None: union(a, b)
                stack.append((typ, sp))
            else:
                if typ not in OUTPUTS:
                    # neither a module of the file nor a primitive whose pins are known: a hard block or
                    # a protected IP (its definition is in a protected part of the file, its name begins
                    # with ~) outside the accelerator, and nothing else
                    if (path + iname).startswith("u_acc/") or not (typ in opaque or typ.startswith("~")):
                        raise ReadError("instance %s%s is a %s: neither a module defined in the netlist nor a primitive this check "
                                        "knows%s" % (path, iname, typ, "" if (path + iname).startswith("u_acc/") else
                                                     " (a module definition missing from the file?  a hard block outside u_acc/ "
                                                     "can be named with --primitive)"))
                    unknown[typ] += 1
                cp = {pin: conn(mod, path, expr) for pin, expr in pins.items() if expr != ""}
                cells.append(Cell(path + iname, typ, cp, mod.params.get(iname, {}), mname))
    # the constants are whatever a VCC / GND cell drives
    for c in cells:
        if c.typ == "VCC":
            for b in c.pins.get("V", []): union(b, C1)
        elif c.typ == "GND":
            for b in c.pins.get("G", []): union(b, C0)
    drv, loads, multi = {}, collections.defaultdict(list), []
    for ci, c in enumerate(cells):
        outs = OUTPUTS.get(c.typ)
        for pin in c.pins:
            c.pins[pin] = bl = [None if b is None else find(b) for b in c.pins[pin]]
            if c.typ in ("VCC", "GND"): continue
            if outs is not None and pin in outs:
                if c.typ in PADS and pin in ("IO", "IOB"): continue
                for b in bl:
                    if b is None: continue
                    if b in drv: multi.append((b, c.name, cells[drv[b][0]].name))
                    else: drv[b] = (ci, pin)
            else:
                for b in bl:
                    if b is not None: loads[b].append((ci, pin))
    # a hard block or protected IP: which of its pins are outputs is not known here, so a net on
    # one of its pins that nothing else drives is taken as driven by it (a leaf of any cone)
    for ci, c in enumerate(cells):
        if c.typ in OUTPUTS: continue
        for pin, bl in c.pins.items():
            for b in bl:
                if b is not None and b > 1 and b not in drv: drv[b] = (ci, pin)
    best = {}
    for i in range(2, len(parent)):
        r = find(i); n = label[i]; k = (n.count("/"), len(n), n)
        if r not in best or k < best[r]: best[r] = k
    nl = Netlist()
    nl.cells, nl.drv, nl.loads = cells, drv, loads
    nl.names = {r: k[2] for r, k in best.items()}
    nl.unknown, nl.width, nl.multi = unknown, width, multi
    nl.alias = collections.defaultdict(set)                 # every name of a net, anywhere in the hierarchy -> the nets of that name
    for i in range(2, len(parent)): nl.alias[label[i]].add(find(i))
    nl.byname = {}
    nl.dupnames = []
    for i, c in enumerate(cells):
        if c.name in nl.byname: nl.dupnames.append(c.name)
        nl.byname[c.name] = i
    return nl


def lut_init(c):
    """-> the INIT value of a LUT as an int (bit i = output for inputs {I3,I2,I1,I0} = i)"""
    k = LUTS[c.typ]
    v = c.params.get("INIT")
    m = re.match(r"^(\d+)'h([0-9A-Fa-f]+)$", v or "")
    if not m or int(m.group(1)) != (1 << k):
        raise ReadError("%s %s: INIT %r is not a %d-bit hex value" % (c.typ, c.name, v, 1 << k))
    return int(m.group(2), 16)


# ------------------------------------------------------------------ ternary evaluation
class Eval:
    """Values of nets under a premise {net: 0 or 1}; every other register output, memory output,
    port, carry cell and unknown cell is X."""

    def __init__(self, nl, premise):
        self.nl = nl
        self.val = dict(premise)
        self.val[C0] = 0
        self.val[C1] = 1

    def __call__(self, net):
        if net is None: return X
        v = self.val.get(net)
        if v is not None: return v
        val = self.val
        val[net] = X                                  # a combinational loop reads X
        d = self.nl.drv.get(net)
        if d is None: return X
        c = self.nl.cells[d[0]]; t = c.typ
        if t in LUTS:
            v = lut_value(lut_init(c), [self(c.pins.get("I%d" % i, [None])[0]) for i in range(LUTS[t])])
        elif t in MUXES:
            s = self(c.pins.get("S0", [None])[0])
            if s == 0: v = self(c.pins.get("I0", [None])[0])
            elif s == 1: v = self(c.pins.get("I1", [None])[0])
            else:
                a0 = self(c.pins.get("I0", [None])[0]); a1 = self(c.pins.get("I1", [None])[0])
                v = a0 if a0 == a1 else X
        elif t == "INV":
            a0 = self(c.pins.get("I", [None])[0]); v = X if a0 == X else 1 - a0
        else:
            v = X
        val[net] = v
        return v


def lut_value(init, iv):
    """ternary output of a LUT with input values iv (I0 first)"""
    xs = [i for i, v in enumerate(iv) if v == X]
    base = sum(v << i for i, v in enumerate(iv) if v != X)
    first = None
    for combo in range(1 << len(xs)):
        idx = base
        for j, i in enumerate(xs):
            if (combo >> j) & 1: idx |= 1 << i
        o = (init >> idx) & 1
        if first is None: first = o
        elif o != first: return X
    return first


def lut_depends(init, iv, pos):
    """does a LUT's output depend on unknown input pos, for some value of its other unknown inputs?"""
    xs = [i for i, v in enumerate(iv) if v == X and i != pos]
    base = sum(v << i for i, v in enumerate(iv) if v != X)
    for combo in range(1 << len(xs)):
        idx = base
        for j, i in enumerate(xs):
            if (combo >> j) & 1: idx |= 1 << i
        if ((init >> idx) & 1) != ((init >> (idx | (1 << pos))) & 1): return True
    return False


# ------------------------------------------------------------------ cones
def inputs_of(c):
    outs = OUTPUTS.get(c.typ, ())
    return [(pin, b) for pin, bl in c.pins.items() if pin not in outs for b in bl]


def forward(nl, nets):
    """-> (set of combinational cells passed, set of (cell index, pin) where the signal ends)"""
    comb, ends = set(), set()
    todo = [n for n in nets if n is not None and n > 1]
    seen = set(todo)
    while todo:
        n = todo.pop()
        for ci, pin in nl.loads.get(n, ()):
            c = nl.cells[ci]
            if c.typ not in COMB:
                ends.add((ci, pin)); continue
            if ci in comb: continue
            comb.add(ci)
            for p in OUTPUTS[c.typ]:
                for b in c.pins.get(p, ()):
                    if b is not None and b > 1 and b not in seen: seen.add(b); todo.append(b)
    return comb, ends


def backward(nl, nets):
    """-> (set of combinational cells, set of leaf cells (registers, memories, anything else), set of undriven nets)"""
    comb, leaves, open_ = set(), set(), set()
    todo = [n for n in nets if n is not None and n > 1]
    seen = set(todo)
    while todo:
        n = todo.pop()
        d = nl.drv.get(n)
        if d is None:
            open_.add(n); continue
        ci = d[0]; c = nl.cells[ci]
        if c.typ not in COMB:
            leaves.add(ci); continue
        if ci in comb: continue
        comb.add(ci)
        for pin, b in inputs_of(c):
            if b is not None and b > 1 and b not in seen: seen.add(b); todo.append(b)
    return comb, leaves, open_


def live_leaves(nl, ev, nets):
    """The leaves a net can still depend on once the premise of ev is applied: inputs that the
    premise makes irrelevant to a LUT or a multiplexer are not followed.
    -> (set of leaf cells, set of undriven nets, number of LUT / multiplexer levels at most)"""
    leaves, open_, depth = set(), set(), {}
    todo = [(n, 0) for n in nets if n is not None and ev(n) == X]
    most = 0
    while todo:
        n, lv = todo.pop()
        if depth.get(n, -1) >= lv: continue
        depth[n] = lv
        d = nl.drv.get(n)
        if d is None:
            open_.add(n); continue
        ci = d[0]; c = nl.cells[ci]; t = c.typ
        if t not in COMB:
            leaves.add(ci); most = max(most, lv); continue
        if t in LUTS:
            ins = [c.pins.get("I%d" % i, [None])[0] for i in range(LUTS[t])]
            iv = [ev(i) for i in ins]
            init = lut_init(c)
            nxt = [ins[i] for i in range(len(ins)) if iv[i] == X and ins[i] is not None and lut_depends(init, iv, i)]
        elif t in MUXES:
            s, a0, a1 = (c.pins.get(p, [None])[0] for p in ("S0", "I0", "I1"))
            sv = ev(s)
            nxt = [a0] if sv == 0 else [a1] if sv == 1 else [s, a0, a1]
        else:
            nxt = [b for _, b in inputs_of(c)]
        for b in nxt:
            if b is not None and ev(b) == X: todo.append((b, lv + 1))
    return leaves, open_, most


# ------------------------------------------------------------------ constraints file
# A pattern of the constraints: * is any run of characters and ? any one character, '/' included.  A bracket
# is the character itself (a bit select); read as a set of characters it is one more reading (classes).
PATTERN_CHARS = re.compile(r"[A-Za-z0-9_./\[\]*?]+\Z")
_RE_BIT = re.compile(r"\[\d+\]\Z")


def glob_re(pat, classes=False):
    """a constraints wildcard -> compiled regular expression, to be used with fullmatch"""
    out, i = [], 0
    while i < len(pat):
        ch = pat[i]; i += 1
        if ch == "*": out.append(".*")
        elif ch == "?": out.append(".")
        elif classes and ch == "[" and pat.find("]", i + 1) > 0:
            j = pat.find("]", i + 1)
            out.append("[" + "".join(re.escape(x) for x in pat[i:j]) + "]"); i = j + 1
        else: out.append(re.escape(ch))
    return re.compile("".join(out), re.S)


def glob_reaches(pat, text):
    """can the wildcard pattern match some longer name that begins with text?"""
    def closure(st):
        todo = list(st)
        while todo:
            i = todo.pop()
            if i < len(pat) and pat[i] == "*" and i + 1 not in st: st.add(i + 1); todo.append(i + 1)
        return st
    st = closure({0})
    for ch in text:
        nx = set()
        for i in st:
            if i >= len(pat): continue
            if pat[i] == "*": nx.add(i)
            elif pat[i] == "?" or pat[i] == ch: nx.add(i + 1)
        st = closure(nx)
        if not st: return False
    return any(i < len(pat) for i in st)


class Names:
    """Every name of the flattened netlist that a pattern of the constraints can be matched against:
         cell   a leaf cell's name
         inst   the path of a module instance (it stands for every leaf cell below it)
         pin    cell/PIN, and cell/PIN[i] for every bit of the pin
         net    every name a net has anywhere in the hierarchy (a port of an instance is one of them), and
                the name of a bus without its index (it stands for every bit)
    A pattern is matched against the whole name."""

    def __init__(self, nl):
        self.nl = nl
        self._tab, self._memo, self._below, self._parents = {}, {}, {}, None
        self.opaque = [ci for ci, c in enumerate(nl.cells) if c.typ not in OUTPUTS]

    def names(self, kind):
        return self._table(kind)[0]

    def _table(self, kind):
        t = self._tab.get(kind)
        if t is not None: return t
        cells = self.nl.cells
        ref = None
        if kind == "cell":
            names = [c.name for c in cells]
        elif kind == "inst":
            seen = set()
            for c in cells:
                p = c.name.rfind("/")
                while p > 0:
                    if c.name[:p] in seen: break
                    seen.add(c.name[:p]); p = c.name.rfind("/", 0, p)
            names = sorted(seen)
        elif kind == "pin":
            names, ref = [], []
            for ci, c in enumerate(cells):
                for p, bl in c.pins.items():
                    base = c.name + "/" + p
                    names.append(base); ref.append((ci, p, None))
                    for i in range(len(bl)):
                        names.append("%s[%d]" % (base, i)); ref.append((ci, p, i))
        else:
            nets = {}
            for a, ns in self.nl.alias.items():
                nets.setdefault(a, set()).update(ns)
                m = _RE_BIT.search(a)
                if m: nets.setdefault(a[:m.start()], set()).update(ns)
            names = list(nets)
            ref = [nets[a] for a in names]
        text = "\n" + "\n".join(names) + "\n"
        starts, pos = [], 1
        for nm in names:
            starts.append(pos); pos += len(nm) + 1
        t = self._tab[kind] = (names, text, starts, ref)
        return t

    def match(self, kind, pat, classes=False):
        """-> the indices (into names(kind)) of the names that the pattern matches"""
        key = (kind, pat, classes)
        hit = self._memo.get(key)
        if hit is not None: return hit
        names, text, starts, _ = self._table(kind)
        rx = glob_re(pat, classes)
        lits = [x for x in re.split(r"\[[^\]]+\]|[*?]" if classes else r"[*?]", pat) if x]
        if not lits:
            hit = [k for k, nm in enumerate(names) if rx.fullmatch(nm)]
        else:
            lit, hit = max(lits, key=len), []
            p = text.find(lit)
            while p >= 0:
                s = text.rfind("\n", 0, p) + 1
                e = text.find("\n", p)
                if rx.fullmatch(text, s, e): hit.append(bisect.bisect_left(starts, s))
                p = text.find(lit, e)
        self._memo[key] = hit
        return hit

    def ref(self, kind, k):
        """pin: (cell index, pin, bit or None) of pin name k; net: the nets of net name k"""
        return self._table(kind)[3][k]

    def below(self, insts):
        """the leaf cells below any of these module instances"""
        if not insts: return frozenset()
        r = self._below.get(insts)
        if r is None:
            if self._parents is None:
                self._parents = []
                for c in self.nl.cells:
                    ps, p = [], c.name.rfind("/")
                    while p > 0:
                        ps.append(c.name[:p]); p = c.name.rfind("/", 0, p)
                    self._parents.append(ps)
            r = self._below[insts] = frozenset(ci for ci, ps in enumerate(self._parents) if any(p in insts for p in ps))
        return r

    def inside(self, pat):
        """the hard blocks and protected IP that the pattern can name something inside of (a pin of theirs
        that the netlist does not connect included): what is in them is not in the netlist"""
        key = ("inside", pat)
        r = self._memo.get(key)
        if r is None:
            r = self._memo[key] = [ci for ci in self.opaque if glob_reaches(pat, self.nl.cells[ci].name + "/")]
        return r


class Objects:
    """the objects of one -from / -to / -group, or of a clock: ('regs' | 'pins' | 'ports' | 'clocks' | 'nets',
    [patterns]); 'any' where a statement has no such end.  Check.resolve sets
         own     the cells the patterns name, read as the list's kind says (per: by pattern)
         wide    the cells they name under every reading: as cells, instances, pins and nets
         din     (pins) the cells named by a data input pin; dout: by an output pin
         dead    the patterns that name nothing under any reading"""

    def __init__(self, kind, pats):
        self.kind, self.pats = kind, pats
        self.own = self.wide = None
        self.per, self.perwide, self.dead, self.isclk = {}, {}, [], False
        self.din = self.dout = self.named = self.netsnamed = frozenset()
        self.refs = []

    def has_reg(self, ci):
        """is this cell named, as a register?"""
        return self.kind == "any" or (self.kind == "regs" and ci in self.own)

    def pin_cell(self, ci):
        """is this cell named, by one of its pins?"""
        return self.kind == "any" or (self.kind == "pins" and ci in self.own)

    def core(self):
        return self.kind == "regs" and bool(self.pats) and all(p.startswith(CORE) for p in self.pats)


# ---- the constraints file's grammar: the commands this check takes, and for each what may follow it.
#   flags    option words without a value
#   val      option -> pattern of the one word that follows it
#   brace    option -> (pattern of each item, number of items) of the {...} that follows it
#   obj      option -> the kinds of the one object list [get_<kind> {patterns}] that follows it
#   lead     pattern of a value that must be the first word after the command
#   value    pattern of a value that stands alone among the options, exactly once
#   target   the kinds of an object list that stands alone, exactly once
#   many     options that may be given more than once
_NUM, _SNUM, _INT, _NAME = r"[0-9]+(\.[0-9]+)?", r"-?[0-9]+(\.[0-9]+)?", r"[0-9]+", r"[A-Za-z_][A-Za-z0-9_]*"
_ENDS = ("regs", "pins", "ports", "clocks")
_AT = ("pins", "ports", "nets")
EXCEPTIONS = ("set_multicycle_path", "set_max_delay", "set_false_path")
EXCEPTIONS_ALL = EXCEPTIONS + ("set_clock_groups",)      # every command taken that removes or loosens a check
CLOCK_DEFS = ("create_clock", "create_generated_clock")
REPORTS = ("report_timing", "report_high_fanout_nets", "report_route_congestion", "report_min_pulse_width",
           "report_max_frequency", "report_exceptions")
GRAMMAR = {
    "create_clock": dict(flags=("-add",), val={"-name": _NAME, "-period": _NUM}, brace={"-waveform": (_NUM, 2)}, target=_AT,
                         need=("-name", "-period")),
    "create_generated_clock": dict(flags=("-add", "-invert"), val={"-name": _NAME, "-master_clock": _NAME, "-divide_by": _INT,
                                   "-multiply_by": _INT, "-duty_cycle": _NUM, "-phase": _SNUM, "-offset": _SNUM},
                                   obj={"-source": _AT}, target=_AT, need=("-name", "-source")),
    "set_clock_groups": dict(flags=("-asynchronous", "-exclusive"), obj={"-group": ("clocks",)}, many=("-group",), need=("-group",)),
    "set_clock_uncertainty": dict(flags=("-setup", "-hold"), obj={"-from": ("clocks",), "-to": ("clocks",)}, value=_NUM),
    "set_input_delay": dict(flags=("-clock_fall", "-max", "-min", "-rise", "-fall", "-add_delay", "-source_latency_included"),
                            val={"-clock": _NAME}, value=_SNUM, target=("ports",), need=("-clock",)),
    "set_false_path": dict(obj={"-from": _ENDS, "-to": _ENDS}),
    "set_multicycle_path": dict(flags=("-setup", "-hold", "-start", "-end"), obj={"-from": _ENDS, "-to": _ENDS}, lead=_INT),
    "set_max_delay": dict(obj={"-from": _ENDS, "-to": _ENDS}, lead=_NUM),
}
GRAMMAR["set_output_delay"] = GRAMMAR["set_input_delay"]
_RE_SDC_TOK = re.compile(r"\s*(?:(\[)\s*([A-Za-z_]+)\s+\{([^{}]*)\}\s*\]|\{([^{}]*)\}|([A-Za-z0-9_.+-]+))")


class Statement:
    """one command of the constraints file, taken whole: its line, its command word, the option words it has
    (flags), the values of its options (val), its object lists (obj: option -> [Objects]; a list that stands
    alone is under ''), its value, and its text with the white space made one way (text)"""


def sdc_lines(path):
    """-> [(line number, text)] of the statements of the constraints file.  A // or # line is a comment and a
    backslash at the very end of a line continues the statement on the next.  Everything a tool could take
    another way than this does is an error: /* or */ outside the braces of an object list (on a comment line
    too), a comment line that ends in a backslash or stands inside a continued statement, a backslash anywhere
    else, a carriage return without a line feed, a control character or a Unicode line separator anywhere, a
    character that is not printable ASCII outside a comment."""
    try:
        fh = open(path, "rb")
    except OSError as e:
        raise ReadError("cannot open the constraints file: %s" % e)
    with fh:
        data = fh.read().decode("latin-1").replace("\r\n", "\n")
    out, cur, first = [], None, 0
    for lno, s in enumerate(data.split("\n"), 1):
        where = "%s:%d" % (path, lno)
        if "\r" in s:
            raise ReadError("%s: a carriage return inside a line" % where)
        if any((ch < " " and ch != "\t") or ch == "\x7f" for ch in s) or any(x in s for x in ("\xc2\x85", "\xe2\x80\xa8", "\xe2\x80\xa9")):
            raise ReadError("%s: a control character or a Unicode line separator: where the line ends is the tool's choice" % where)
        depth = 0
        for i, ch in enumerate(s):
            if ch == "{": depth += 1
            elif ch == "}": depth = max(0, depth - 1)
            elif s[i:i + 2] in ("/*", "*/") and not depth:
                raise ReadError("%s: '%s' outside the braces of an object list: a block comment is not read" % (where, s[i:i + 2]))
        t = s.strip(" \t")
        if t.startswith("//") or t.startswith("#"):
            if t.endswith("\\"):
                raise ReadError("%s: a comment line that ends in a backslash: whether the next line belongs to it is the tool's choice" % where)
            if cur is not None:
                raise ReadError("%s: a comment line inside a statement continued from line %d" % (where, first))
            continue
        bad = [ch for ch in s if not (" " <= ch <= "~" or ch == "\t")]
        if bad:
            raise ReadError("%s: a character that is not printable ASCII (code %d) outside a comment" % (where, ord(bad[0])))
        if not t:
            if cur is not None:
                raise ReadError("%s: an empty line inside a statement continued from line %d" % (where, first))
            continue
        more = s.endswith("\\")
        body = s[:-1] if more else s
        if "\\" in body:
            raise ReadError("%s: a backslash that is not the last character of its line" % where)
        if cur is None: cur, first = [], lno
        cur.append(body)
        if not more:
            out.append((first, " ".join(cur))); cur = None
    if cur is not None:
        raise ReadError("%s:%d: the file ends inside a continued statement" % (path, first))
    return out


def read_sdc(path):
    """-> [Statement] for every statement of the constraints file, in file order.  The file is a list of
    commands out of GRAMMAR and REPORTS, each taken whole: a word, an option, an object list or a character
    that its command's grammar does not have is an error, and nothing is passed over."""
    out = []
    for lno, s in sdc_lines(path):
        where = "%s:%d" % (path, lno)
        toks, pos = [], 0
        while pos < len(s):
            m = _RE_SDC_TOK.match(s, pos)
            if not m:
                if not s[pos:].strip(" \t"): break
                raise ReadError("%s: not read at '%s': a statement is words, options, {numbers} and object lists "
                                "[get_<kind> {patterns}] only" % (where, s[pos:].strip()[:40]))
            if m.group(1):
                kind, pats = m.group(2), m.group(3).split()
                if not kind.startswith("get_") or kind[4:] not in ("regs", "pins", "ports", "clocks", "nets"):
                    raise ReadError("%s: [%s ...]: not an object list this check reads (get_regs, get_pins, get_ports, "
                                    "get_clocks, get_nets)" % (where, kind[:30]))
                if not pats:
                    raise ReadError("%s: [%s {}] names nothing" % (where, kind))
                for p in pats:
                    if not PATTERN_CHARS.match(p):
                        raise ReadError("%s: pattern '%s': a character that no name of a netlist has" % (where, p[:60]))
                toks.append(("o", kind[4:], pats))
            elif m.group(4) is not None:
                toks.append(("b", m.group(4).split()))
            else:
                toks.append(("w", m.group(5)))
            pos = m.end()
            if pos < len(s) and s[pos] not in " \t":
                raise ReadError("%s: '%s' runs into what follows it without a blank: one word to a tool, two to this check" % (
                    where, s[m.start():pos + 12].strip()[-40:]))
        if toks[0][0] != "w":
            raise ReadError("%s: a statement that does not begin with a command" % where)
        cmd = toks[0][1]
        st = Statement()
        st.lno, st.kind, st.flags, st.val, st.obj, st.value = lno, cmd, [], {}, {}, None
        st.text = " ".join(t[1] if t[0] == "w" else "{%s}" % " ".join(t[1]) if t[0] == "b" else
                           "[get_%s {%s}]" % (t[1], " ".join(t[2])) for t in toks)
        out.append(st)
        if cmd in REPORTS:
            # a report changes nothing that is timed: options, values and object lists in any order
            for t in toks[1:]:
                if t[0] == "b": raise ReadError("%s: %s with a {...} outside an object list" % (where, cmd))
            continue
        g = GRAMMAR.get(cmd)
        if g is None:
            raise ReadError("%s: '%s' is not a command this check reads (it reads %s and the report commands %s)" % (
                where, cmd[:40], ", ".join(sorted(GRAMMAR)), ", ".join(REPORTS)))
        i = 1
        if "lead" in g:
            if len(toks) < 2 or toks[1][0] != "w" or not re.fullmatch(g["lead"], toks[1][1]):
                raise ReadError("%s: %s without its value as the first word after the command (a plain number%s)" % (
                    where, cmd, ", whole" if g["lead"] == _INT else ""))
            st.value = float(toks[1][1]); i = 2
        while i < len(toks):
            t = toks[i]; i += 1
            if t[0] == "w" and t[1] in g.get("flags", ()):
                if t[1] in st.flags: raise ReadError("%s: %s with %s twice" % (where, cmd, t[1]))
                st.flags.append(t[1])
            elif t[0] == "w" and (t[1] in g.get("val", {}) or t[1] in g.get("brace", {}) or t[1] in g.get("obj", {})):
                opt = t[1]
                if i >= len(toks): raise ReadError("%s: %s with nothing after %s" % (where, cmd, opt))
                a = toks[i]; i += 1
                if opt in st.val or (opt in st.obj and opt not in g.get("many", ())):
                    raise ReadError("%s: %s with %s twice" % (where, cmd, opt))
                if opt in g.get("val", {}):
                    if a[0] != "w" or not re.fullmatch(g["val"][opt], a[1]):
                        raise ReadError("%s: %s %s is not followed by a value this check reads" % (where, cmd, opt))
                    st.val[opt] = a[1]
                elif opt in g.get("brace", {}):
                    pat, n = g["brace"][opt]
                    if a[0] != "b" or len(a[1]) != n or not all(re.fullmatch(pat, x) for x in a[1]):
                        raise ReadError("%s: %s %s is not followed by {%s}" % (where, cmd, opt, " ".join(["number"] * n)))
                    st.val[opt] = a[1]
                else:
                    if a[0] != "o" or a[1] not in g["obj"][opt]:
                        raise ReadError("%s: %s %s is not followed by one object list [%s {...}]" % (
                            where, cmd, opt, "|".join("get_" + k for k in g["obj"][opt])))
                    st.obj.setdefault(opt, []).append(Objects(a[1], a[2]))
            elif t[0] == "w" and "value" in g and st.value is None and re.fullmatch(g["value"], t[1]):
                st.value = float(t[1])
            elif t[0] == "o" and "target" in g and "" not in st.obj and t[1] in g["target"]:
                st.obj[""] = [Objects(t[1], t[2])]
            else:
                what = t[1] if t[0] == "w" else "{%s}" % " ".join(t[1]) if t[0] == "b" else "[get_%s {%s}]" % (t[1], " ".join(t[2]))
                raise ReadError("%s: %s with '%s': not in what this check reads of that command" % (where, cmd, what[:60]))
        for opt in g.get("need", ()):
            if opt not in st.val and opt not in st.obj: raise ReadError("%s: %s without %s" % (where, cmd, opt))
        if "value" in g and st.value is None: raise ReadError("%s: %s without a value" % (where, cmd))
        if "target" in g and "" not in st.obj: raise ReadError("%s: %s without the object list it is put on" % (where, cmd))
        for a, b in (("-setup", "-hold"), ("-start", "-end"), ("-max", "-min"), ("-rise", "-fall"), ("-asynchronous", "-exclusive")):
            if a in st.flags and b in st.flags: raise ReadError("%s: %s with %s and %s" % (where, cmd, a, b))
        st.frm = st.obj["-from"][0] if "-from" in st.obj else Objects("any", [])
        st.to = st.obj["-to"][0] if "-to" in st.obj else Objects("any", [])
        st.setup, st.hold = "-setup" in st.flags, "-hold" in st.flags
        if cmd in EXCEPTIONS and st.frm.kind == "any" and st.to.kind == "any":
            raise ReadError("%s: %s without -from and without -to" % (where, cmd))
        if cmd == "set_multicycle_path" and not (st.setup or st.hold):
            raise ReadError("%s: set_multicycle_path without -setup or -hold: which side it moves is left to the tool" % where)
        if cmd == "set_clock_groups" and not ("-asynchronous" in st.flags or "-exclusive" in st.flags):
            raise ReadError("%s: set_clock_groups without -asynchronous or -exclusive" % where)
        if cmd == "set_clock_uncertainty" and st.frm.kind == "any" and st.to.kind == "any":
            raise ReadError("%s: set_clock_uncertainty without -from and without -to" % where)
        if cmd in CLOCK_DEFS:
            st.name, st.at = st.val["-name"], st.obj[""][0]
            st.period = float(st.val["-period"]) if "-period" in st.val else None
            if st.period is not None and st.period <= 0: raise ReadError("%s: %s with the period 0" % (where, cmd))
    return out


# ------------------------------------------------------------------ the checks
def stem(name):
    """u_acc/u_cpu/A_3_s0 -> u_acc/u_cpu/A   (the register's name without bit and synthesis suffix)"""
    return re.sub(r'(_\d+)?_s\d+$', '', name)


def short(names, limit=6):
    names = sorted(names)
    return ", ".join(names[:limit]) + (" ... (%d in all)" % len(names) if len(names) > limit else "")


class Check:
    def __init__(self, nl, args, out):
        self.nl, self.args, self.out = nl, args, out
        self.fails = []
        self.cells = nl.cells

    def say(self, s=""):
        self.out.append(s)

    def fail(self, cls, msg):
        self.fails.append((cls, msg))
        self.out.append("FAIL (%s) %s" % (cls, msg))

    def pin(self, c, p, default=None):
        b = c.pins.get(p)
        return b[0] if b else default

    # -- (d) the copies
    def copies(self):
        nl, cells = self.nl, self.cells
        fam = {f: {} for f in FAMILIES}
        pat = re.compile("^" + re.escape(BRK) + r"(ce_c|fa_c|fb_c|fh_c|fx_c)_(\d+)_s\d+$")
        for ci, c in enumerate(cells):
            m = pat.match(c.name)
            if not m: continue
            f, i = m.group(1), int(m.group(2))
            if c.typ not in FLOPS:
                if c.typ in LATCHES or c.typ not in OUTPUTS or c.typ in BSRAM:
                    self.fail("d", "%s is a %s, not a flop" % (c.name, c.typ))
                continue                                   # a LUT that took the name of the net it drives
            if i in fam[f]:
                self.fail("d", "two flops for %s[%d]: %s and %s" % (f, i, cells[fam[f][i]].name, c.name))
            fam[f][i] = ci
        counts = {f: len(fam[f]) for f in FAMILIES}
        n = counts["ce_c"]
        self.ncopies = n
        self.say("(d) step-enable copies in %s: %s" % (BRK, "  ".join("%s %d" % (f, counts[f]) for f in FAMILIES)))
        if len(set(counts.values())) != 1:
            self.fail("d", "the five signals do not have the same number of copies: %s" % counts)
        if n == 0:
            self.fail("d", "no step-enable copy found (%sce_c_<i>_s<n>)" % BRK)
        if self.args.copies is not None and any(v != self.args.copies for v in counts.values()):
            self.fail("d", "copies per signal %s, required %d" % (counts, self.args.copies))
        self.clk = None
        self.twin = {}
        ctl = ("D", "CLK", "CE", "CLEAR", "PRESET", "SET", "RESET")
        for f in FAMILIES:
            if not fam[f]: continue
            idx = sorted(fam[f])
            if idx != list(range(len(idx))):
                self.fail("d", "%s: copy indices %s are not 0..%d" % (f, idx, len(idx) - 1))
            cs = [cells[fam[f][i]] for i in idx]
            types = sorted(set(c.typ for c in cs))
            if len(types) != 1:
                self.fail("d", "%s: copies of different types %s" % (f, types))
            if any(t.startswith("DFFN") for t in types):
                self.fail("d", "%s: a copy is clocked on the falling edge (%s)" % (f, types))
            for p in ctl:
                nets = set(self.pin(c, p, C1 if p == "CE" else "absent") for c in cs)
                if len(nets) != 1:
                    self.fail("d", "%s: the copies do not share one %s net: %s" % (
                        f, p, short("%s=%s" % (c.name.rsplit("/", 1)[1], nl.name(self.pin(c, p)) if p in c.pins else "-") for c in cs)))
            ces = set(self.pin(c, "CE", C1) for c in cs) - {C1}
            if ces:
                self.fail("d", "%s: the copies' clock enable is %s, not tied high: a copy takes its D in every clk" % (
                    f, short(nl.name(x) for x in ces)))
            qs = [self.pin(c, "Q") for c in cs]
            if None in qs or len(set(qs)) != len(qs) or any(q in (C0, C1) for q in qs):
                self.fail("d", "%s: the copies' outputs are not %d distinct nets" % (f, len(cs)))
            if self.clk is None: self.clk = self.pin(cs[0], "CLK")
            elif self.clk != self.pin(cs[0], "CLK"):
                self.fail("d", "%s is on another clock net (%s) than ce_c (%s)" % (f, nl.name(self.pin(cs[0], "CLK")), nl.name(self.clk)))
            # the twin
            tw = [c for c in cells if c.typ in FLOPS and re.match("^" + re.escape(BRK + TWINS[f]) + r"_s\d+$", c.name)]
            if len(tw) != 1:
                self.fail("d", "%s: %d flops named %s%s_s<n> (the twin of %s), 1 expected" % (f, len(tw), BRK, TWINS[f], f))
            else:
                t = tw[0]; self.twin[f] = t
                diff = [p for p in ctl if self.pin(t, p, C1 if p == "CE" else "absent") != self.pin(cs[0], p, C1 if p == "CE" else "absent")]
                if t.typ != cs[0].typ: diff.append("type")
                if diff:
                    self.fail("d", "%s is not a twin of %s: differs in %s" % (t.name, f, ", ".join(diff)))
        self.fam = fam
        self.copyq = {ci: (f, i) for f in FAMILIES for i, ci in fam[f].items()}
        dnets = collections.defaultdict(list)
        for f in FAMILIES:
            for ci in fam[f].values(): dnets[self.pin(cells[ci], "D")].append(f)
        for net, fs in sorted(dnets.items(), key=lambda kv: str(kv[0])):
            if len(set(fs)) > 1:
                self.fail("d", "the copies of %s load one and the same net (%s): the five signals must have five D nets" % (
                    " and ".join(sorted(set(fs))), nl.name(net)))
        if not any(cls == "d" for cls, _ in self.fails):
            c0 = cells[fam["ce_c"][0]]
            self.say("    %d copies each (CE_COPIES %d), type %s, per signal one D, one clock (%s), the clock enable tied high, one clear; "
                     "outputs distinct; five D nets; twins ce_r fa_q fb_q fh_q fx_q on the same pins: ok" % (n, n, c0.typ, nl.name(self.clk)))

    def premises(self):
        """[(label, {net: value})]: S1 and the seven cases of S2, on the copies and on their twins"""
        def mk(vals):
            a = {}
            for f, v in vals.items():
                for ci in self.fam[f].values():
                    q = self.pin(self.cells[ci], "Q")
                    if q is not None and q > 1: a[q] = v
                t = self.twin.get(f)
                if t is not None:
                    q = self.pin(t, "Q")
                    if q is not None and q > 1: a[q] = v
            return a
        ps = [("S1", mk({"ce_c": 0, "fa_c": 0, "fb_c": 0}))]
        for fb, fh, fx in itertools.product((0, 1), repeat=3):
            if (fb, fh, fx) != (1, 1, 1):
                ps.append(("S2 fb,fh,fx=%d%d%d" % (fb, fh, fx), mk({"ce_c": 0, "fa_c": 0, "fb_c": fb, "fh_c": fh, "fx_c": fx})))
        return ps

    # -- (b) (c) the core's cells
    def core_cells(self):
        cells = self.cells
        types = collections.Counter()
        self.regs = []
        roms = []
        for ci, c in enumerate(cells):
            if not c.name.startswith(CORE): continue
            types[c.typ] += 1
            if c.typ in FLOPS:
                self.regs.append(ci)
                if c.typ.startswith("DFFN"):
                    self.fail("c", "%s is a %s: a flop on the falling clock edge" % (c.name, c.typ))
            elif c.typ in CORE_ROM: roms.append(c)
            elif c.typ in LATCHES: self.fail("c", "%s is a latch (%s)" % (c.name, c.typ))
            elif c.typ not in CORE_COMB:
                self.fail("c", "%s is a %s: not a cell type this check knows in the core" % (c.name, c.typ))
        n = len(self.regs)
        want = self.args.core_regs
        self.say("(b) registers under %s: %d%s" % (CORE, n, "" if want is None else " (required %d)" % want))
        if n == 0: self.fail("b", "no register found under %s" % CORE)
        elif want is not None and n != want: self.fail("b", "%d registers under %s, %d required" % (n, CORE, want))
        if want is None: self.say("    (no --core-regs given: the count is not checked)")
        self.say("(c) cell types under %s: %s" % (CORE, "  ".join("%s %d" % kv for kv in sorted(types.items()))))
        self.microcode_rom(roms)

    def microcode_rom(self, roms):
        """The microcode ROM is block memories in one of the forms of CORE_ROM, all of them of that form and as
        many as the form has.  Each read port must be one that reads in every clk of the core's clock and
        does nothing else: its clock the net of the step-enable copies, its clock enable tied high, its reset
        tied low, no output register, nine bits wide; of a dual-port block also the write enable tied low
        and the block select tied low with a block-select value of 0, so that the port is never written
        and always selected."""
        nl = self.nl
        found = collections.Counter(c.typ for c in roms)
        form = [t for t, (k, _) in CORE_ROM.items() if found == {t: k}]
        if not form:
            self.fail("c", "the microcode ROM is %s: %s required" % (
                ", ".join("%d %s" % (v, k) for k, v in sorted(found.items())) or "not block memory under %s" % CORE,
                " or ".join("%d %s" % (k, t) for t, (k, _) in CORE_ROM.items())))
            return
        ports = CORE_ROM[form[0]][1]
        for c in sorted(roms, key=lambda c: c.name):
            for clk, ce, rst, wre, blk, mode, width, sel in ports:
                wrong = []
                if self.clk is None or c.pins.get(clk) != [self.clk]:
                    wrong.append("its clock %s is %s, not the net that clocks the step-enable copies (%s)" % (
                        clk, nl.name(self.pin(c, clk)), "-" if self.clk is None else nl.name(self.clk)))
                for pin, val, what in ((ce, C1, "clock enable"), (rst, C0, "reset"), (wre, C0, "write enable")):
                    if pin is not None and c.pins.get(pin) != [val]:
                        wrong.append("its %s %s is %s, not tied %s" % (what, pin, nl.name(self.pin(c, pin)), "high" if val else "low"))
                if blk is not None and c.pins.get(blk) != [C0, C0, C0]:
                    wrong.append("its block select %s is %s, not three bits tied low" % (blk, ",".join(nl.name(b) for b in c.pins.get(blk, [])) or "absent"))
                for par, val, what in ((mode, "1'b0", "an output register, or not stated"), (width, "9", "not the nine-bit width"),
                                       (sel, "3'b000", "not the block-select value 0")):
                    if par is not None and c.params.get(par) != val:
                        wrong.append("%s is %s (%s), not %s" % (par, c.params.get(par), what, val))
                for w in wrong:
                    self.fail("c", "%s (%s) is not a ROM read in every clk of the core's clock: %s" % (c.name, c.typ, w))
        pins = [p for port in ports for p in port[:4] if p is not None]
        kinds = collections.Counter(" ".join("%s=%s" % (p, nl.name(self.pin(c, p))) for p in pins) for c in roms)
        self.say("    microcode ROM: %s; read in every clk, outside the hold rule" % "; ".join(
            "%d %s %s" % (v, form[0], k) for k, v in sorted(kinds.items())))

    # -- (a) hold
    def behind_copies(self, net):
        """the most LUT / multiplexer levels between a step-enable copy (or twin) and a net; None if no copy is behind it"""
        memo = self.__dict__.setdefault("_behind", {})
        if not memo:
            for f in FAMILIES:
                for ci in self.fam[f].values(): memo[self.pin(self.cells[ci], "Q")] = 0
                if f in self.twin: memo[self.pin(self.twin[f], "Q")] = 0
        if net in memo: return memo[net]
        memo[net] = None                                # a loop, or not yet known
        d = self.nl.drv.get(net)
        best = None
        if d is not None and self.cells[d[0]].typ in COMB:
            for _, b in inputs_of(self.cells[d[0]]):
                if b is None or b <= 1: continue
                lv = self.behind_copies(b)
                if lv is not None and (best is None or lv + 1 > best): best = lv + 1
        memo[net] = best
        return best

    def hold_one(self, c, ev):
        """-> (held, how, detail) under one premise"""
        nl = self.nl
        for sp in FLOPS[c.typ][0]:
            v = ev(self.pin(c, sp))
            if v != 0: return False, "", "synchronous %s is %s" % (sp, "1" if v == 1 else "not decided")
        cev = ev(self.pin(c, "CE", C1))
        if cev == 0: return True, "CE", ""
        q, d = self.pin(c, "Q"), self.pin(c, "D")
        why = "clock enable %s is %s" % (nl.name(self.pin(c, "CE", C1)), "1" if cev == 1 else "not decided")
        dd = nl.drv.get(d)
        if dd is None or nl.cells[dd[0]].typ not in LUTS:
            return False, "", why + "; D is driven by %s, not by one LUT" % ("nothing" if dd is None else nl.cells[dd[0]].typ + " " + nl.cells[dd[0]].name)
        lc = nl.cells[dd[0]]
        ins = [self.pin(lc, "I%d" % i) for i in range(LUTS[lc.typ])]
        if q is None or q not in ins:
            return False, "", why + "; D is %s %s, which does not have the register's own output as an input" % (lc.typ, lc.name)
        init = lut_init(lc)
        en = [i for i in ins if i is not None and i != q and i > 1 and ev(i) != X]
        if not en:
            return False, "", why + "; D is %s %s INIT %s, no input of which is a step-enable net" % (lc.typ, lc.name, lc.params.get("INIT"))
        for qv in (0, 1):
            iv = [qv if i == q else X if i is None else ev(i) for i in ins]
            if lut_value(init, iv) != qv:
                return False, "", why + "; D is %s %s INIT %s, which does not return the register's output %d" % (lc.typ, lc.name, lc.params.get("INIT"), qv)
        pins = ["I%d=%s(%d, %s)" % (k, nl.name(i), ev(i), (lambda lv: "not behind a copy" if lv is None else "a copy itself" if lv == 0 else
                                                          "%d cell level%s behind the copies" % (lv, "" if lv == 1 else "s"))(self.behind_copies(i)))
                for k, i in enumerate(ins) if i in en]
        return True, "D=Q", "%s %s INIT %s, output on I%d, step-enable net%s %s" % (
            lc.typ, lc.name, lc.params.get("INIT"), ins.index(q), "s" if len(pins) > 1 else "", " ".join(pins))

    def hold(self):
        nl, cells = self.nl, self.cells
        prem = self.prem
        how = collections.Counter()
        dq = []
        bad = far = 0
        clocks = collections.Counter()
        for ci in self.regs:
            c = cells[ci]
            clocks[self.pin(c, "CLK")] += 1
            res = [(lab,) + self.hold_one(c, ev) for lab, ev in prem]
            notheld = [r for r in res if not r[1]]
            if notheld:
                bad += 1
                labs = [r[0] for r in notheld]
                # for the report: does D return the output all the same, through more than one cell?
                q, d = self.pin(c, "Q"), self.pin(c, "D")
                deep = q is not None and q > 1 and all(
                    all(ev(sp_) == 0 for sp_ in (self.pin(c, sp) for sp in FLOPS[c.typ][0]))
                    and all(Eval(nl, {**p, q: qv})(d) == qv for qv in (0, 1))
                    for (lab, p), (_, ev) in zip(self.premise_sets, prem) if lab in labs)
                if deep: far += 1
                self.fail("a", "%s %s not held under %s: %s%s" % (
                    c.name, c.typ, "every premise" if len(labs) == len(res) else ", ".join(labs), notheld[0][3],
                    " (D does return the output, but through more than one cell: not an accepted hold)" if deep else ""))
                continue
            kinds = set(r[2] for r in res)
            if kinds == {"CE"}: how["CE"] += 1
            else:
                how["D=Q"] += 1
                dq.append((c, sorted(set(r[3] for r in res if r[2] == "D=Q")), [r[0] for r in res if r[2] == "CE"]))
        n = len(self.regs)
        self.say("(a) hold under S1 and the seven cases of S2: %d of %d registers held: %d by the clock enable, %d by D = Q through one LUT%s" % (
            n - bad, n, how["CE"], how["D=Q"],
            "" if not bad else "; %d not held (%d of them return their output through more than one cell)" % (bad, far)))
        for c, det, byce in dq:
            self.say("    D=Q %s %s CE=%s: %s%s" % (c.name, c.typ, nl.name(self.pin(c, "CE", C1)), " | ".join(det),
                                                "" if not byce else " (held by the clock enable under %s)" % ", ".join(byce)))
        if dq:
            self.say("    (the output-to-D loop of each D=Q register is one LUT; the constraints time it as a two-clk path: report it against one period)")
        for net, k in clocks.items():
            if net != self.clk:
                self.fail("a", "%d registers of the core are clocked by %s, the step-enable copies by %s" % (k, nl.name(net), nl.name(self.clk)))
        # asynchronous pins: listed, and they must not hang off the core itself
        asy = collections.Counter()
        for ci in self.regs:
            c = cells[ci]
            for p in FLOPS[c.typ][1]: asy[self.pin(c, p)] += 1
        for net, k in sorted(asy.items(), key=lambda kv: -kv[1]):
            _, leaves, open_ = backward(nl, [net])
            names = sorted(set(stem(cells[l].name) + ":" + cells[l].typ for l in leaves))
            self.say("    asynchronous clear / preset net %s on %d registers, from %s" % (nl.name(net), k, short(names) or "a constant or a port"))
            inside = [cells[l].name for l in leaves if cells[l].name.startswith(CORE)]
            if inside:
                self.fail("a", "the asynchronous net %s of %d core registers depends on the core's own cells: %s" % (nl.name(net), k, short(inside)))
            if open_:
                self.fail("a", "the asynchronous net %s of %d core registers hangs off a net that nothing drives: %s" % (
                    nl.name(net), k, short(nl.name(n) for n in open_)))
            copies = set(ci for f in FAMILIES for ci in self.fam[f].values()) | set(id(t) for t in self.twin.values())
            hot = [cells[l].name for l in leaves if l in copies or id(cells[l]) in copies]
            if hot or net in (C0, C1):
                self.fail("a", "the asynchronous net %s of %d core registers %s" % (
                    nl.name(net), k, "is a constant" if not hot else "depends on a step-enable copy: %s" % short(hot)))
            elif not inside and not open_:
                # one register, or its complement: nothing else clears or presets the core
                one = len(leaves) == 1 and cells[min(leaves)].typ in FLOPS
                if one:
                    q = self.pin(cells[min(leaves)], "Q")
                    v = [Eval(nl, {q: x})(net) for x in (0, 1)]
                    one = X not in v and v[0] != v[1]
                if not one:
                    self.fail("a", "the asynchronous net %s of %d core registers is not the output of one register or its complement: "
                              "it hangs off %s" % (nl.name(net), k, short(names)))
        if len(asy) > 1:
            self.fail("a", "the core's registers have %d asynchronous clear / preset nets (%s): one net required" % (
                len(asy), short("%s on %d" % (nl.name(n), k) for n, k in asy.items())))

    # -- (e) which copy drives what, and through what function
    def copy_cone(self, i):
        qs = [self.pin(self.cells[self.fam[f][i]], "Q") for f in FAMILIES if i in self.fam[f]]
        return forward(self.nl, qs)

    def is_nlo(self, c):
        return c.typ in FLOPS and re.match(r"^u_acc/g_line\.nlo(_\d+)?_s\d+$", c.name) is not None

    def _intern(self, key):
        t = self._sigtab
        v = t.get(key)
        if v is None: v = t[key] = len(t) + 2
        return v

    def _reduce(self, init, ins):
        """a LUT with the table init on inputs whose forms are ins (0, 1, or an id) -> the form of its output"""
        k = len(ins)
        forms = []
        for f in ins:
            if f > 1 and f not in forms: forms.append(f)
        n = len(forms)
        pos = [forms.index(f) if f > 1 else -1 for f in ins]
        tbl = 0
        for combo in range(1 << n):
            idx = 0
            for i in range(k):
                if ins[i] == 1 or (pos[i] >= 0 and (combo >> pos[i]) & 1): idx |= 1 << i
            if (init >> idx) & 1: tbl |= 1 << combo
        keep = [j for j in range(n) if any(((tbl >> c) & 1) != ((tbl >> (c ^ (1 << j))) & 1) for c in range(1 << n))]
        keep.sort(key=lambda j: forms[j])
        if keep != list(range(n)):
            t2 = 0
            for c2 in range(1 << len(keep)):
                combo = sum(((c2 >> a) & 1) << j for a, j in enumerate(keep))
                if (tbl >> combo) & 1: t2 |= 1 << c2
            tbl, forms, n = t2, [forms[j] for j in keep], len(keep)
        if n == 0: return tbl & 1
        if n == 1 and tbl == 2: return forms[0]
        return self._intern(("L", tbl, tuple(forms)))

    def sig(self, net, prem, memo):
        """The form of a net's logic once the nets of prem have their values: 0, 1, or an id that two
        nets (or one net under two premises) share only when they are the same logic of the same other
        nets.  Inputs that a LUT or a multiplexer no longer depends on are dropped; equal ids mean
        equal functions, unequal ids need not mean unequal functions."""
        if net is None: return self._intern(("open",))
        if net <= 1: return net
        v = prem.get(net)
        if v is not None: return v
        v = memo.get(net)
        if v is not None: return v
        memo[net] = r = self._intern(("n", net))                # a loop reads the net itself
        d = self.nl.drv.get(net)
        if d is None: return r
        c = self.cells[d[0]]; t = c.typ
        if t in LUTS:
            r = self._reduce(lut_init(c), [self.sig(c.pins.get("I%d" % i, [None])[0], prem, memo) for i in range(LUTS[t])])
        elif t in MUXES:                                        # S0 ? I1 : I0
            r = self._reduce(0xCA, [self.sig(c.pins.get(x, [None])[0], prem, memo) for x in ("I0", "I1", "S0")])
        elif t == "INV":
            r = self._reduce(0x1, [self.sig(c.pins.get("I", [None])[0], prem, memo)])
        elif t in COMB:
            r = self._intern(("C", d[0], d[1], c.pins[d[1]].index(net), tuple(self.sig(x, prem, memo) for _, x in inputs_of(c))))
        memo[net] = r
        return r

    def enable_forms(self, net, i):
        """{form of the net: one value of (ce, fa, fb, fh, fx)} over the 25 values of copy index i at
        which the step enable is 1"""
        qn = [self.pin(self.cells[self.fam[f][i]], "Q") for f in FAMILIES]
        forms = {}
        for v in itertools.product((0, 1), repeat=5):
            if not (v[0] | v[1] | (v[2] & v[3] & v[4])): continue
            forms.setdefault(self.sig(net, dict(zip(qn, v)), self._sigmemo.setdefault((i, v), {})), v)
        return forms

    def exact_enable(self, net, i, also=()):
        """None when the net is exactly the step enable of copy index i, ce | fa | (fb & fh & fx), and
        0 whenever a register named in `also` is 1, for every value of those nets and with nothing
        else behind it; else what is wrong, as text."""
        nl, cells = self.nl, self.cells
        _, leaves, open_ = backward(nl, [net])
        if open_: return "hangs off a net that nothing drives (%s)" % short(nl.name(x) for x in open_)
        qn, neg, other = {}, [], []
        for l in sorted(leaves):
            if l in self.copyq:
                if self.copyq[l][1] != i: other.append("%s[%d]" % self.copyq[l])
                else: qn[self.copyq[l][0]] = self.pin(cells[l], "Q")
            elif cells[l].typ in FLOPS and stem(cells[l].name) in also: neg.append(self.pin(cells[l], "Q"))
            else: other.append(stem(cells[l].name))
        if other: return "depends on %s besides the copies of index %d" % (short(set(other)), i)
        if set(qn) != set(FAMILIES): return "hangs off %s only, of copy index %d" % (sorted(qn) or "no copy", i)
        for v in itertools.product((0, 1), repeat=5):
            for w in itertools.product((0, 1), repeat=len(neg)):
                prem = dict(zip((qn[f] for f in FAMILIES), v))
                prem.update(zip(neg, w))
                want = (v[0] | v[1] | (v[2] & v[3] & v[4])) & (0 if any(w) else 1)
                if Eval(nl, prem)(net) != want:
                    return "is not the step enable: with ce,fa,fb,fh,fx = %d%d%d%d%d%s it is not %d" % (
                        v + (("" if not neg else " and %s = %s" % (", ".join(sorted(x.rsplit("/", 1)[1] for x in also)), "".join(map(str, w)))), want))
        return None

    def index_use(self):
        nl, cells, n = self.nl, self.cells, self.ncopies
        if n == 0 or any(len(self.fam[f]) != n for f in FAMILIES): return
        self._sigtab, self._sigmemo = {}, {}
        copyq = self.copyq
        # what gates a core register at an edge: its clock enable (where the hold is on the D input,
        # that input) and a synchronous set / reset that is not tied low.  Behind each: the copies of
        # one index, all five signals, and one and the same logic of the other nets at each of the 25
        # values of those copies with the step enable 1.
        tab = collections.defaultdict(collections.Counter)
        per = collections.Counter()
        self.ce_idx = {}
        bad = 0
        for ci in self.regs:
            c = cells[ci]
            ce = self.pin(c, "CE", C1)
            gate = [("clock enable", ce)] if ce is not None and ce > 1 else [("D input (its hold)", self.pin(c, "D"))]
            gate += [("synchronous %s" % sp, self.pin(c, sp)) for sp in FLOPS[c.typ][0] if self.pin(c, sp) is not None and self.pin(c, sp) > 1]
            _, leaves, open_ = backward(nl, [g for _, g in gate])
            idx = tuple(sorted(set(copyq[l][1] for l in leaves if l in copyq)))
            fams = set(copyq[l][0] for l in leaves if l in copyq)
            self.ce_idx[ci] = (idx, fams)
            tab[idx][stem(c.name)[len(CORE):]] += 1
            if open_:
                bad += 1
                self.fail("e", "%s: its %s hangs off a net that nothing drives: %s" % (c.name, gate[0][0], short(nl.name(x) for x in open_)))
            if len(idx) != 1 or fams != set(FAMILIES):
                bad += 1
                self.fail("e", "%s: its %s hangs off copy index %s, signals %s: one index and all five signals required" % (
                    c.name, " / ".join(w for w, _ in gate), list(idx), sorted(fams)))
                continue
            per[idx[0]] += 1
            for what, g in gate:
                fo = self.enable_forms(g, idx[0])
                if len(fo) != 1:
                    bad += 1
                    v1, v2 = list(fo.values())[:2]
                    self.fail("e", "%s: its %s (%s) is not one function of the other nets while the step enable of copy index %d is 1: "
                              "it differs between ce,fa,fb,fh,fx = %d%d%d%d%d and %d%d%d%d%d" % ((c.name, what, nl.name(g), idx[0]) + v1 + v2))
        self.say("(e) copy index behind the clock enable (or the hold on D) of the core's registers:")
        for idx in sorted(tab):
            self.say("    index %-6s %3d registers: %s" % ("none" if not idx else ",".join(map(str, idx)), sum(tab[idx].values()),
                                                         " ".join("%s(%d)" % kv for kv in sorted(tab[idx].items()))))
        if not bad:
            self.say("    each of the %d: one index, all five signals, and one function of the other nets at the 25 values with the step enable 1" % len(self.regs))
        got = [per[i] for i in range(n)]
        want = self.args.index_regs
        if want is None:
            self.say("    (no --index-regs given: the number of registers per index is not checked; here %s)" % ",".join(map(str, got)))
        elif got != want + [0] * (n - len(want)) or len(want) > n:
            self.fail("e", "registers per copy index %s, required %s (--index-regs)" % (",".join(map(str, got)), ",".join(map(str, want))))
        # the highest index: the near memory's alone
        _, ends = self.copy_cone(n - 1)
        okpins = collections.Counter()
        for ci, pin in sorted(ends):
            c = cells[ci]
            if ci in self.nmem and pin == "CEB": okpins["near-memory block RAM CEB"] += 1
            elif self.is_nlo(c) and pin == "CE": okpins["g_line.nlo CE"] += 1
            else: self.fail("e", "copy index %d (the highest) reaches %s pin %s (%s): not a near-memory read enable" % (n - 1, c.name, pin, c.typ))
        self.say("    index %d (the highest) reaches %s" % (n - 1, ", ".join("%d x %s" % (v, k) for k, v in sorted(okpins.items())) or "nothing"))
        if not okpins["near-memory block RAM CEB"]:
            self.fail("e", "copy index %d (the highest) reaches no near-memory block RAM read enable" % (n - 1))
        if not self.args.dd:
            dd = [cells[ci].name for ci in self.regs if cells[ci].name.startswith(CORE + "dd_")]
            if dd: self.fail("e", "%d dd_* registers found but the dd checks are off (--dd off): %s" % (len(dd), short(dd)))
            else: self.say("    (--dd off: no dd_* register, the index below the highest is not examined)")
            return
        dd = [ci for ci in self.regs if cells[ci].name.startswith(CORE + "dd_")]
        if not dd:
            self.fail("e", "no dd_* register under %s (--dd on)" % CORE); return
        if n < 2:
            self.fail("e", "fewer than two copies: no index for the dd_* registers"); return
        _, ends = self.copy_cone(n - 2)
        want = set((ci, "CE") for ci in dd)
        for ci, pin in sorted(ends - want):
            self.fail("e", "copy index %d reaches %s pin %s (%s): not the clock enable of a dd_* register" % (n - 2, cells[ci].name, pin, cells[ci].typ))
        for ci, pin in sorted(want - ends):
            self.fail("e", "copy index %d does not reach the clock enable of %s" % (n - 2, cells[ci].name))
        for ci in dd:
            idx, fams = self.ce_idx[ci]
            if idx != (n - 2,) or fams != set(FAMILIES):
                self.fail("e", "%s: its clock enable hangs off copy index %s, signals %s; index %d of all five required" % (
                    cells[ci].name, list(idx), sorted(fams), n - 2))
        # they load in every step the core takes: their clock enable is the core's step enable itself
        bynet = collections.defaultdict(list)
        for ci in dd: bynet[self.pin(cells[ci], "CE", C1)].append(ci)
        stops = (CORE + "WAIExec", CORE + "STPExec")
        exact = True
        for net, lst in sorted(bynet.items(), key=lambda kv: str(kv[0])):
            why = self.exact_enable(net, n - 2, stops)
            if why:
                exact = False
                self.fail("e", "the clock enable %s of %d dd_* registers (%s) %s: a dd_* register must load in every step" % (
                    nl.name(net), len(lst), short(cells[ci].name for ci in lst), why))
        grp = collections.Counter(stem(cells[ci].name)[len(CORE):] for ci in dd)
        self.say("    index %d reaches %d pins: the clock enables of the %d dd_* registers (%s)%s" % (
            n - 2, len(ends), len(dd), " ".join("%s(%d)" % kv for kv in sorted(grp.items())),
            "; that enable is ce | fa | (fb & fh & fx), and 0 while WAIExec or STPExec is 1, for every value of those nets" if exact else ""))
        self.ddregs = dd

    # -- (f) where the deferred decimal's registers lead
    def dd_cone(self):
        if not self.args.dd or not getattr(self, "ddregs", None): return
        nl, cells = self.nl, self.cells
        comb, ends = forward(nl, [self.pin(cells[ci], "Q") for ci in self.ddregs])
        a_re = re.compile("^" + re.escape(CORE) + r"A_\d+_s\d+$")
        p_re = re.compile("^" + re.escape(CORE) + r"P_[0167]_s\d+$")
        ok = collections.Counter()
        for ci, pin in sorted(ends):
            c = cells[ci]
            if c.typ in FLOPS and a_re.match(c.name) and pin in ("D", "CE"): ok["A." + pin] += 1
            elif c.typ in FLOPS and p_re.match(c.name) and pin == "D": ok["P[7,6,1,0].D"] += 1
            else: self.fail("f", "a dd_* register reaches %s pin %s (%s): only the D / CE pins of A and the D pins of P bits 7, 6, 1, 0 are allowed" % (c.name, pin, c.typ))
        self.say("(f) everything that depends on a dd_* register: %d cells, ending at %s" % (
            len(comb), ", ".join("%d x %s" % (v, k) for k, v in sorted(ok.items())) or "nothing"))
        if not ok: self.fail("f", "the dd_* registers reach no pin at all")

    # -- (g) the near memory
    def find_nmem(self):
        """every cell that a statement from the core's registers to pins names: each is a block RAM, and
        each such statement names one at least"""
        cells = self.cells
        self.nmem = set()
        for lno, o in self.nmem_stmts:
            hit = 0
            odd = sorted(set("%s/%s" % (cells[ci].name, pin) for ci, pin, _ in self.resolve(o).refs if pin != "ADB"))
            if odd:
                # (g) examines the port the core reads: a statement that names another pin gives two clks to a path it does not look at
                self.fail("g", "the pins that the constraints give two clks from the core's registers%s name %s: only the read address ADB "
                          "of a block RAM is examined" % ("" if lno is None else " (line %d)" % lno, short(odd)))
            for ci in sorted(o.own):
                c = cells[ci]
                if c.typ in BSRAM:
                    self.nmem.add(ci); hit += 1
                else:
                    # a cell the constraints name by a pin but that is no block RAM would be a pattern gone astray
                    self.fail("g", "%s (%s) is named by the pins that the constraints give two clks from the core's registers%s "
                              "but is not a block RAM" % (c.name, c.typ, "" if lno is None else " (line %d)" % lno))
            if not hit and lno is not None:
                self.fail("g", "line %d: the statement from the core's registers to pins %s names no block RAM" % (lno, " ".join(o.pats)))

    def near_memory(self):
        nl, cells = self.nl, self.cells
        self.say("(g) near-memory block RAMs (cells with a pin matching %s): %d" % (" ".join(p for o in self.nmem_objs for p in o.pats), len(self.nmem)))
        if not self.nmem:
            self.fail("g", "no near-memory block RAM found"); return
        copyq = {}
        for f in FAMILIES:
            for i, ci in self.fam[f].items(): copyq[ci] = i
        kinds = collections.Counter()
        for ci in sorted(self.nmem, key=lambda i: cells[i].name):
            c = cells[ci]
            if "CEB" not in c.pins or "ADB" not in c.pins:
                self.fail("g", "%s (%s) has no CEB / ADB pin" % (c.name, c.typ)); continue
            badp = []
            # read on the rising edge of the core's clock: the net itself, not an inverter's output or another clock
            ckb = self.pin(c, "CLKB")
            if ckb is None or ckb != self.clk:
                badp.append("its read clock CLKB is %s, not the net that clocks the step-enable copies (%s)" % (nl.name(ckb), nl.name(self.clk)))
            for pin in ("CEB", "RESET", "RESETB"):
                if pin not in c.pins: continue
                vals = [(lab, ev(self.pin(c, pin))) for lab, ev in self.prem]
                no = [lab for lab, v in vals if v != 0]
                if no: badp.append("%s (%s) is not 0 under %s" % (pin, nl.name(self.pin(c, pin)), "every premise" if len(no) == len(vals) else ", ".join(no)))
            if badp:
                self.fail("g", "%s: %s" % (c.name, "; ".join(badp)))
            _, leaves, _ = backward(nl, [self.pin(c, "CEB")])
            idx = sorted(set(copyq[l] for l in leaves if l in copyq))
            other = sorted(set(stem(cells[l].name) for l in leaves if l not in copyq))
            why = None
            full = self.ncopies and all(len(self.fam[f]) == self.ncopies for f in FAMILIES)
            if full:
                why = self.exact_enable(self.pin(c, "CEB"), self.ncopies - 1)
                if why: self.fail("g", "%s: its read enable %s %s: the highest index's step enable and nothing else required" % (
                    c.name, nl.name(self.pin(c, "CEB")), why))
            # no output register: what is read leaves the memory at the step's edge and at no other
            mode = READ_PORT.get(c.typ, "READ_MODE")
            rm = c.params.get(mode)
            if rm != "1'b0":
                self.fail("g", "%s: %s is %s (an output register, or not stated), not 1'b0: what the core reads can move in a "
                          "step's first clk" % (c.name, mode, rm))
            kinds[(c.typ, tuple(idx), tuple(other), rm, why is None, nl.name(ckb))] += 1
        for (typ, idx, other, rm, exact, ckn), k in sorted(kinds.items(), key=str):
            self.say("    %d x %s READ_MODE %s, CLKB %s: read enable from copy index %s%s%s" % (
                k, typ, rm, ckn, list(idx), "" if not other else " and " + ", ".join(other),
                ": exactly ce | fa | (fb & fh & fx) of that index, for all 32 values" if exact else ""))

    # -- (h) the two-clk destinations outside the core
    def named(self, reg):
        """the flops named <reg>_s<n>"""
        r = re.compile("^" + re.escape(reg) + r"_s\d+$")
        return [c for c in self.cells if c.typ in FLOPS and r.match(c.name)]

    def assumed(self):
        """--assume REGISTER=VALUE -> [(register, value, net)]; the register is named without its _s<n> suffix"""
        names = []
        for item in self.args.assume:
            if item.lower() == "none": continue
            m = re.match(r"^(.+)=([01])$", item)
            if not m: raise ReadError("--assume %s: REGISTER=0 or REGISTER=1 expected" % item)
            hits = self.named(m.group(1))
            if len(hits) != 1:
                self.fail("h", "--assume %s: %d registers named %s_s<n>, 1 expected" % (item, len(hits), m.group(1)))
                continue
            names.append((m.group(1), int(m.group(2)), self.pin(hits[0], "Q")))
        return names

    def first_clk_marker(self):
        """A register that is the registered complement of the step enable is 0 in the clk after a clk
        with the step enable, and only there.  -> its output net when the netlist shows exactly that."""
        reg = self.args.marker
        if reg.lower() == "none": return None
        hits = self.named(reg)
        if len(hits) != 1:
            self.say("    first-clk marker %s: %d registers of that name, not used" % (reg, len(hits))); return None
        c = hits[0]
        why = None
        if FLOPS[c.typ][0]: why = "it has a synchronous %s" % FLOPS[c.typ][0][0]
        elif self.pin(c, "CE", C1) != C1: why = "its clock enable is not tied high"
        elif self.pin(c, "CLK") != self.clk: why = "it is on another clock"
        elif c.typ.startswith("DFFN"): why = "it is clocked on the falling edge"
        elif len(self.twin) != len(FAMILIES): why = "the twins of the copies were not all found"
        else:
            for ce, fa, fb, fh, fx in itertools.product((0, 1), repeat=5):
                prem = {}
                for f, v in (("ce_c", ce), ("fa_c", fa), ("fb_c", fb), ("fh_c", fh), ("fx_c", fx)):
                    prem[self.pin(self.twin[f], "Q")] = v
                    for ci in self.fam[f].values(): prem[self.pin(self.cells[ci], "Q")] = v
                if Eval(self.nl, prem)(self.pin(c, "D")) != 1 - (ce | fa | (fb & fh & fx)):
                    why = "its D is not the complement of the step enable (ce,fa,fb,fh,fx = %d%d%d%d%d)" % (ce, fa, fb, fh, fx)
                    break
        if why:
            self.say("    first-clk marker %s: %s; not used" % (c.name, why)); return None
        self.say("    first-clk marker %s: D = not (ce | fa | (fb & fh & fx)) for all 32 values, clock enable tied high: "
                 "it is 0 in the clk after a clk with the step enable; taken as 0" % c.name)
        return self.pin(c, "Q")

    def two_clk(self):
        nl, cells = self.nl, self.cells
        if self.sdc is None:
            self.fail("h", "no constraints file read: the two-clk destinations outside the core are not examined")
            return
        dest = [(lno, to) for lno, mult, frm, to in self.sdc if frm.core() and to.kind == "regs" and not to.core()]
        self.say("(h) registers outside the core that the constraints make two-clk destinations of the core's registers (%s line%s %s):" % (
            os.path.basename(self.args.sdc), "s" if len(dest) > 1 else "", ", ".join(str(l) for l, _ in dest) or "-"))
        if not dest:
            self.fail("h", "the constraints file has no set_multicycle_path from the core's registers to other registers"); return
        named = sorted(set(ci for _, to in dest for ci in to.own if not cells[ci].name.startswith(CORE)))
        regs = [ci for ci in named if cells[ci].typ in FLOPS]
        notflop = ["%s (%s)" % (cells[ci].name, cells[ci].typ) for ci in named if cells[ci].typ not in FLOPS]
        if notflop: self.fail("h", "named by the destination patterns, holding state, and not a flop: %s" % short(notflop))
        for lno, to in dest:
            for pt in to.pats:
                if not any(ci in to.per[pt] for ci in regs):
                    self.fail("h", "destination pattern %s (line %d) matches no register" % (pt, lno))
        if not regs: return
        anames = self.assumed()
        assume = {q: v for _, v, q in anames}
        mk = self.first_clk_marker()
        if mk is not None: assume[mk] = 0
        prem = [(lab, Eval(nl, {**p, **assume})) for lab, p in self.premise_sets]
        # the case each --assume leaves out, for the report
        outside = [(nm, v, [(lab, Eval(nl, {**p, **assume, q: 1 - v})) for lab, p in self.premise_sets]) for nm, v, q in anames]
        waived = [w for w in self.args.use_contract if w.lower() != "none"]
        srccache = {}

        def is_src(ci, key, objs):
            k = (ci, key)
            if k not in srccache:
                c = cells[ci]
                srccache[k] = any((o.has_reg(ci) and c.typ in FLOPS) or o.pin_cell(ci) for o in objs)
            return srccache[k]

        def judge(c, evs, key, objs):
            """-> (verdict, detail): 'held' | 'clear' | 'loads'"""
            worst, det = "held", ""
            sync = [self.pin(c, sp) for sp in FLOPS[c.typ][0]]
            cen = self.pin(c, "CE", C1)
            for lab, ev in evs:
                if all(ev(x) == 0 for x in sync) and ev(cen) == 0: continue
                leaves, open_, depth = live_leaves(nl, ev, sync + [cen, self.pin(c, "D")])
                if open_:
                    return "open", "under %s its clock enable is not 0 and what it loads hangs off a net that nothing drives (%s)" % (
                        lab, short(nl.name(x) for x in open_))
                src = sorted(set(stem(cells[l].name) for l in leaves if is_src(l, key, objs)))
                cl, _, _ = live_leaves(nl, ev, sync + [cen])
                on = short(set(stem(cells[l].name) for l in cl), 8) or "nothing: it is 1"
                if src:
                    return "loads", "under %s its clock enable is not 0 (it hangs off %s) and what it loads depends, through %d cell level%s at most, on %s" % (
                        lab, on, depth, "" if depth == 1 else "s", short(src, 5))
                if worst == "held":
                    worst = "clear"
                    dv = ev(self.pin(c, "D"))
                    det = "it loads %s" % ("the constant %d" % dv if dv != X else "from registers that are not two-clk sources")
                    if self.args.verbose: det += "; e.g. under %s its clock enable hangs off %s" % (lab, on)
            return worst, det

        objcache = {}
        res = collections.defaultdict(list)             # (stem, verdict) -> [(cell, detail)]
        out_n = collections.Counter()
        out_det = {}
        for ci in sorted(regs, key=lambda i: cells[i].name):
            c = cells[ci]
            key = tuple(i for i, (lno, mult, frm, to) in enumerate(self.sdc) if to.has_reg(ci))
            objs = objcache.setdefault(key, [self.sdc[i][2] for i in key])
            v, det = judge(c, prem, key, objs)
            res[(stem(c.name), v)].append((c, det))
            if v in ("loads", "open"): continue
            for nm, val, evs in outside:
                v2, det2 = judge(c, evs, key, objs)
                if v2 == "loads":
                    out_n[(nm, val)] += 1
                    out_det.setdefault((nm, val, stem(c.name)), [0, det2])[0] += 1
        tally = collections.Counter()
        undecided = []
        for (st, v), lst in sorted(res.items()):
            n = len(lst)
            what = "%s (%d)" % (st, n)
            if v == "held":
                tally["held"] += n
                self.say("    held         %s" % what)
            elif v == "clear":
                tally["clear"] += n
                self.say("    not held     %s: %s" % (what, lst[0][1]))
            elif v == "open":
                tally["fail"] += n
                for c, det in lst:
                    self.fail("h", "%s %s: no verdict: %s" % (c.name, c.typ, det))
            elif st in waived:
                tally["undecided"] += n
                undecided.append(st)
                self.say("    NOT DECIDED  %s: %s" % (what, lst[0][1]))
            else:
                tally["fail"] += n
                for c, det in lst:
                    self.fail("h", "%s %s can load from a two-clk source in a step's first clk: %s" % (c.name, c.typ, det))
            if self.args.verbose:
                for c, det in lst: self.say("                 %s %s" % (c.name, c.typ))
        self.say("    %d registers: %d held; %d not held, but what they can load in a first clk depends on no two-clk source; %d not decided; %d failing" % (
            len(regs), tally["held"], tally["clear"], tally["undecided"], tally["fail"]))
        self.undecided = tally["undecided"]
        for got, want, opt, what in ((len(regs), self.args.two_clk_regs, "--two-clk-regs", "registers named by the destination patterns"),
                                     (tally["undecided"], self.args.not_decided, "--not-decided", "registers not decided")):
            if want is None: self.say("    (no %s given: the number of %s, %d, is not checked)" % (opt, what, got))
            elif got != want: self.fail("h", "%d %s, %d required (%s)" % (got, what, want, opt))
        self.premise_lines = ["the step enable is 0 in the clk after a clk in which it was 1 (a step takes two clks): the premise of every check here"]
        for w in waived:
            if w not in undecided:
                self.say("    (--use-contract %s: no register of that name loads from a two-clk source in a first clk)" % w)
        if undecided:
            self.premise_lines.append("nothing uses what %s load%s in a step's first clk (they load from the core's registers while the step enable is 0; "
                                      "--use-contract)" % (", ".join(undecided), "s" if len(undecided) == 1 else ""))
        for nm, val, q in anames:
            k = out_n[(nm, val)]
            self.premise_lines.append("%s is %d in every first clk of a step (--assume)%s" % (
                nm, val, "" if not k else ": with %d, %d of the registers above load from a two-clk source" % (1 - val, k)))
            for (nm2, val2, st), (n, det) in sorted(out_det.items()):
                if (nm2, val2) == (nm, val):
                    self.say("    with %s = %d (outside the check): %s (%d): %s" % (nm, 1 - val, st, n, det))
            # is the core in asynchronous reset in that case?
            hit = self.named(nm)[0]
            sig = lambda c: (c.typ,) + tuple(self.pin(c, x, C1 if x == "CE" else None) for x in ("D", "CLK", "CE", "CLEAR", "PRESET", "SET", "RESET"))
            tw = [c for c in cells if c.typ == hit.typ and c.name.startswith("u_acc/") and sig(c) == sig(hit)]
            ev = Eval(nl, {self.pin(c, "Q"): 1 - val for c in tw})
            asy = set(self.pin(cells[ci], x) for ci in self.regs for x in FLOPS[cells[ci].typ][1])
            noasy = sum(1 for ci in self.regs if not FLOPS[cells[ci].typ][1])
            if asy and all(ev(n) == 1 for n in asy):
                self.say("    with %s = %d the asynchronous clear / preset of the core's registers is asserted (through %s)%s" % (
                    nm, 1 - val, short(c.name for c in tw if c is not hit) or hit.name,
                    "" if not noasy else "; %d registers of the core have none" % noasy))
        into, others = [], []
        for lno, mult, frm, to in self.sdc:
            if frm.core() or to.core() or to.kind != "regs": continue
            if not (any(p.startswith("u_acc/") for p in to.pats) or any(p.startswith("u_acc/") for p in frm.pats)): continue
            (into if any(to.has_reg(ci) for ci in regs) else others).append(lno)
        if into:
            self.say("    two clks into these registers from sources outside the core as well (lines %s): counted as two-clk sources above; "
                     "when those sources change is not examined" % ", ".join(map(str, into)))
        if others:
            self.say("    not examined: the %d two-clk statements between other registers of u_acc/ (lines %s)" % (
                len(others), ", ".join(map(str, others))))
        if into: self.premise_lines.append("the two-clk sources outside the core (constraints lines %s) change only when the step enable is 1" % ", ".join(map(str, into)))

    def core_inputs(self):
        """the statements that give a path INTO the core's registers more than a clk: listed, and named as a premise"""
        if not hasattr(self, "premise_lines"):
            self.premise_lines = ["the step enable is 0 in the clk after a clk in which it was 1 (a step takes two clks): the premise of every check here"]
        if self.sdc is None: return
        lines = ", ".join(str(l) for l, _, _ in self.into_core) or "-"
        nobj = len(set().union(*[s for _, _, s in self.into_core])) if self.into_core else 0
        self.say("(i) two clks INTO the core's registers from outside it: %d statement%s (constraints line%s %s) naming %d cells: "
                 "not examined" % (len(self.into_core), "" if len(self.into_core) == 1 else "s",
                                   "" if len(self.into_core) == 1 else "s", lines, nobj))
        for lno, what, src in self.into_core:
            kinds = collections.Counter(self.cells[ci].typ for ci in src)
            self.say("    line %d: from %s (%s)" % (lno, what, ", ".join("%d %s" % (v, k) for k, v in sorted(kinds.items())) or "names nothing"))
        want = self.args.into_core
        if want is None:
            self.say("    (no --into-core given: the number of these statements and of the cells they name, %d,%d, is not checked)" % (len(self.into_core), nobj))
        elif (len(self.into_core), nobj) != want:
            self.fail("i", "%d statements into the core's registers naming %d cells; %d naming %d required (--into-core)" % (
                len(self.into_core), nobj, want[0], want[1]))
        if self.into_core:
            self.premise_lines.append("what the constraints give two clks into the core's registers from outside it (lines %s: from %s) "
                                      "changes only at a step's edge, or is not used by the core in a step's first clk" % (
                                          lines, "; ".join(w for _, w, _ in self.into_core)))

    # -- the constraints file
    def resolve(self, o):
        """What the patterns of one object list name in the netlist.  Each pattern is matched against the cell
        names, the instance paths, the pin names (cell/PIN and cell/PIN[i]) and the net names, * and ? taking
        any character, '/' included; a bracket is read as itself and, as one more reading, as a set of
        characters.  A pattern that matches no name of the netlist names the hard blocks and protected IP it
        can reach into; one that reaches into none is dead."""
        if o.own is not None or o.kind in ("any", "clocks"): return o
        if self.names is None: self.index()
        nl, cells, nm = self.nl, self.cells, self.names
        own, wide, named, netsnamed, din, dout = set(), set(), set(), set(), set(), set()
        for p in o.pats:
            by_cell, insts, refs, nets, top = set(), set(), [], set(), set()
            for v in ((False, True) if "[" in p else (False,)):
                by_cell.update(nm.match("cell", p, v))
                insts.update(nm.names("inst")[k] for k in nm.match("inst", p, v))
                refs.extend(nm.ref("pin", k) for k in nm.match("pin", p, v))
                for k in nm.match("net", p, v):
                    nets |= nm.ref("net", k)
                    if "/" not in nm.names("net")[k]: top |= nm.ref("net", k)
            nets -= {C0, C1}; top -= {C0, C1}
            by_inst = nm.below(frozenset(insts))
            by_pin = set(ci for ci, _, _ in refs)
            by_net = set()
            for n in nets:
                d = nl.drv.get(n)
                if d is not None: by_net.add(d[0])
                by_net.update(self.pads.get(n, ()))
            if by_cell or insts or refs or nets:
                inside = set(ci for ci in self.hot_ip if glob_reaches(p, cells[ci].name + "/"))
                mine = set()
            else:
                inside = mine = set(nm.inside(p))
            if o.kind == "regs": mine = mine | set(ci for ci in by_cell if holds_state(cells[ci]))
            elif o.kind == "pins": mine = mine | by_pin
            elif o.kind == "ports": mine = mine | set(ci for n in top for ci in self.pads.get(n, ()))
            w = by_cell | by_inst | by_pin | by_net | inside
            if not w and not nets: o.dead.append(p)
            o.per[p] = mine
            o.perwide[p] = w | mine
            own |= mine; wide |= w | mine
            named |= by_cell | by_inst
            netsnamed |= nets
            o.refs.extend(refs)
            if o.kind == "pins":
                for ci, pin, _ in refs:
                    outs = OUTPUTS.get(cells[ci].typ)
                    if outs is None: din.add(ci); dout.add(ci)
                    elif pin in outs: dout.add(ci)
                    elif pin not in CLOCK_PINS: din.add(ci)
        o.own, o.wide, o.named, o.netsnamed = frozenset(own), frozenset(wide), frozenset(named), frozenset(netsnamed)
        o.din, o.dout = frozenset(din), frozenset(dout)
        return o

    def index(self):
        """the names of the netlist, and the pads by the net of their port"""
        self.names = Names(self.nl)
        self.pads = collections.defaultdict(list)
        for ci, c in enumerate(self.cells):
            for pp in PORT_PINS.get(c.typ, ()):
                for b in c.pins.get(pp, ()):
                    if b is not None and b > 1: self.pads[b].append(ci)
        self.hot_ip = []

    def pin_nets(self, o):
        """the nets on the pins that the patterns name, and the nets they name"""
        nets = set(o.netsnamed)
        for ci, pin, bit in o.refs:
            bl = self.cells[ci].pins[pin]
            nets.update(b for b in (bl if bit is None else [bl[len(bl) - 1 - bit]]) if b is not None and b > 1)
        return nets

    def constraints(self):
        """Reads the constraints file whole and sorts its timing exceptions.  Sets
             self.sdc         [(line, multiplier, from, to)] of the two-clk statements (2 -setup [-end])
             self.nmem_stmts  [(line, to)] of the statements from the core's registers to pins
             self.into_core   [(line, text, {cells named})] two clks into the core's registers from outside it
             self.exc         (number, sha256 prefix) of the file's timing exceptions
        A statement that gives anything else to a path from, into or inside the core, or to a path from or into
        a step-enable copy, a twin or the first-clk marker, is an error (exit 2)."""
        nl, cells, args = self.nl, self.cells, self.args
        sts = read_sdc(args.sdc)
        corecells = set(ci for ci, c in enumerate(cells) if c.name.startswith(CORE))
        # the cells of the core that paths start and end at: its registers and its microcode ROM
        kcore = [ci for ci in sorted(corecells) if cells[ci].typ not in CORE_COMB]
        corename = CORE.rstrip("/")

        # ---- the step enable's own registers: the copies, their twins, the first-clk marker
        gre = re.compile("^" + re.escape(BRK) + r"(?:(?:%s)_\d+|(?:%s))_s\d+$" % ("|".join(FAMILIES), "|".join(TWINS.values())))
        mre = None if args.marker.lower() == "none" else re.compile("^" + re.escape(args.marker) + r"_s\d+$")
        guard = [ci for ci, c in enumerate(cells) if c.typ in FLOPS and (
            (c.name.startswith(BRK) and gre.match(c.name)) or (mre is not None and mre.match(c.name)))]
        gset = set(guard)

        # ---- the net that clocks them, and every cell a path from or into them passes or ends at
        clknets = set(self.pin(cells[ci], "CLK") for ci in kcore + guard if cells[ci].typ in FLOPS)
        clknets.discard(None)

        def reach(ks):
            """K: the cells themselves; fc, ends: the logic cells their outputs pass within a clk and the cells
            those paths end at; bc, leaves: the logic cells in front of their inputs (the clock and an
            asynchronous clear or preset apart) and the cells those paths start at"""
            r = argparse.Namespace()
            r.K = set(ks)
            r.fc, ends = forward(nl, [b for ci in ks for p in OUTPUTS.get(cells[ci].typ, ()) for b in cells[ci].pins.get(p, ())])
            r.ends = set(ci for ci, _ in ends)
            r.bc, r.leaves, _ = backward(nl, [b for ci in ks for pin, b in inputs_of(cells[ci])
                                              if pin not in CLOCK_PINS and pin not in FLOPS.get(cells[ci].typ, ((), ()))[1]])
            r.logic = r.fc | r.bc
            return r
        rc, rg = reach(kcore), reach(guard)

        def on_core_clock(ci):
            nets = [b for p in CLOCK_PINS for b in cells[ci].pins.get(p, ())]
            return bool(nets) and all(b in clknets for b in nets)
        # the cells at the other end of those paths that are not clocked by that net alone (a pad, a hard
        # block, a latch, a cell on another clock): only with one of these can a statement between clocks
        # cover a path of the core or of the step enable
        off = frozenset(ci for ci in rc.K | rc.ends | rc.leaves | rg.K | rg.ends | rg.leaves if not on_core_clock(ci))
        # ... and those clocked on a falling edge or by a level (a DFFN flop, a latch): a path to or from one has less
        # than a period, so a maximum delay of a period would give it more
        odd = frozenset(ci for ci in rc.K | rc.ends | rc.leaves | rg.K | rg.ends | rg.leaves
                        if cells[ci].typ.startswith("DFFN") or cells[ci].typ in LATCHES)
        one_edge = not off and not odd
        self.index()
        self.hot_ip = [ci for ci in self.names.opaque if cells[ci].typ.startswith("~") and (
            ci in rc.ends or ci in rc.leaves or ci in rg.ends or ci in rg.leaves or
            any(b in clknets for bl in cells[ci].pins.values() for b in bl))]

        # ---- the clocks: each name once; exactly one of them is put on the net of the core's registers; none,
        # and no input or output delay, is put on a cell that a path of the core or of the step enable starts
        # at, passes or ends at (there it would cut the path in two)
        onpath = rc.K | rc.logic | rc.ends | rc.leaves | rg.K | rg.logic | rg.ends | rg.leaves
        clocks = {}
        oncore = []
        for ck in sts:
            if ck.kind in ("set_input_delay", "set_output_delay"):
                hit = self.resolve(ck.obj[""][0]).wide & onpath
                if hit: raise ReadError("%s:%d: %s on %s: a cell that a path from or into the core's registers or the step enable's "
                                        "starts at, passes or ends at" % (args.sdc, ck.lno, ck.kind, short(cells[ci].name for ci in hit)))
            if ck.kind not in CLOCK_DEFS: continue
            where = "%s:%d" % (args.sdc, ck.lno)
            if ck.name in clocks:
                raise ReadError("%s: a second clock named %s (the first: line %d)" % (where, ck.name, clocks[ck.name].lno))
            clocks[ck.name] = ck
            self.resolve(ck.at)
            if ck.at.dead:
                raise ReadError("%s: clock %s is put on %s, which names nothing in the netlist" % (where, ck.name, " ".join(ck.at.dead)))
            hit = ck.at.wide & onpath
            if hit: raise ReadError("%s: clock %s is put on %s: a cell that a path from or into the core's registers or the step enable's "
                                    "starts at, passes or ends at" % (where, ck.name, short(cells[ci].name for ci in hit)))
            ck.nets = self.pin_nets(ck.at)
            if ck.nets & clknets: oncore.append(ck)
            elif any(b in clknets for ci in ck.at.wide if cells[ci].typ not in OUTPUTS for bl in cells[ci].pins.values() for b in bl):
                raise ReadError("%s: clock %s is put inside a hard block or protected IP that has a pin on the net clocking the core's "
                                "registers (%s): which clock they get cannot be told" % (where, ck.name, short(nl.name(n) for n in clknets)))
        if len(oncore) != 1:
            raise ReadError("%s: %s on the net that clocks the core's registers and the step-enable copies (%s): exactly one required" % (
                args.sdc, "no clock of the file is put" if not oncore else "%d clocks of the file are put (%s)" % (
                    len(oncore), ", ".join("%s line %d" % (ck.name, ck.lno) for ck in oncore)), short(nl.name(n) for n in clknets) or "-"))
        coreck = oncore[0]
        period = coreck.period
        srcnets = clknets | coreck.nets                         # the nets the core's clock is put on
        srcdrv = set(nl.drv[n] for n in srcnets if n in nl.drv)
        srccells = set(ci for ci, _ in srcdrv)
        self.say("    the clock of the core's registers, net %s: in the constraints %s (line %d, %s)%s" % (
            short(nl.name(n) for n in clknets) or "-", coreck.name, coreck.lno, "no period" if period is None else "%g ns" % period,
            "" if not off else "; %d cells at the other end of a path from or into the core's registers or the step enable's are "
            "not on that net alone (%s)" % (len(off), short(cells[ci].name for ci in off))))
        if odd: self.say("    %d cells at an end of such a path are falling-edge flops or latches (%s)" % (len(odd), short(cells[ci].name for ci in odd)))

        def ends_of(st):
            """the -from and -to of an exception, resolved; a get_clocks list names clocks of the file, and as
            cells those at the other end of a path of the core that are not on the core's clock"""
            for o in (st.frm, st.to) + tuple(st.obj.get("-group", ())):
                if o.kind == "clocks":
                    if o.own is not None: continue
                    hit = set()
                    for p in o.pats:
                        r = glob_re(p)
                        one = [n for n in clocks if r.fullmatch(n)]
                        if not one: raise ReadError("%s:%d: [get_clocks {%s}]: the file defines no clock of that name" % (args.sdc, st.lno, p))
                        hit.update(one)
                    o.clocks = hit
                    o.isclk = o.isclk_any = coreck.name in hit
                    o.own = o.wide = off if hit - {coreck.name} else frozenset()
                elif o.kind != "any":
                    self.resolve(o)
                    # the core's clock by the pin that drives its net or by a port that is the net; under every
                    # reading also by the cell of that pin and by any name of the net
                    o.isclk = (o.kind == "pins" and any((ci, pin) in srcdrv for ci, pin, _ in o.refs)) or (
                        o.kind == "ports" and any(ci in o.own for n in srcnets for ci in self.pads.get(n, ())))
                    o.isclk_any = (o.isclk or bool(o.netsnamed & srcnets) or bool(o.named & srccells) or
                                   any((ci, pin) in srcdrv for ci, pin, _ in o.refs))
                else:
                    o.own = o.wide = frozenset()
                    o.isclk_any = False

        # the uncertainty that the file puts on the core's clock: shown, not judged
        unc = []
        for st in sts:
            if st.kind != "set_clock_uncertainty": continue
            ends_of(st)
            if st.frm.isclk or st.to.isclk: unc.append("%g %s(line %d)" % (st.value, "".join(x + " " for x in st.flags), st.lno))
        self.say("    clock uncertainty that the constraints put on it: %s" % (", ".join(unc) or "none"))

        def touch(o):
            """does this end name something of the core, under any reading?"""
            return o.kind in ("regs", "pins", "ports") and (any(corename in p for p in o.pats) or bool(o.wide & corecells))

        def wide(o, any_reading=False):
            return o.kind == "any" or o.isclk or (any_reading and o.isclk_any)

        def wide_text(o):
            return "anything" if o.kind == "any" else "the core's clock (%s)" % " ".join(o.pats)

        def covers(f, t, any_reading):
            """-> why the statement covers a path from, into or inside the core's cells or the step enable's, or
            None.  A named logic cell stands for every path through it; so does a data input pin of the cell a
            path ends at, and an output pin of the cell it starts at."""
            F, T = (f.wide, t.wide) if any_reading else (f.own, t.own)
            fw, tw = wide(f, any_reading), wide(t, any_reading)
            for what, R in (("the core's registers", rc), ("the step-enable copies, their twins or the first-clk marker", rg)):
                a = F & (R.K | R.fc) or f.din & R.ends
                b = T & (R.ends | R.fc | R.K)
                if (fw or a) and (tw or b):
                    return "it covers paths from %s%s%s" % (what, "" if not a else ", from or through " + short((cells[ci].name for ci in a), 3),
                                                            "" if not b else ", to or through " + short((cells[ci].name for ci in b), 3))
                a = F & (R.leaves | R.bc | R.K)
                b = T & (R.K | R.bc) or t.dout & R.leaves
                if (fw or a) and (tw or b):
                    return "it covers paths into %s%s%s" % (what, "" if not a else ", from or through " + short((cells[ci].name for ci in a), 3),
                                                            "" if not b else ", to or through " + short((cells[ci].name for ci in b), 3))
            return None

        def bad(st, why):
            raise ReadError("%s:%d: %s %s: not a statement this check reads (it reads: two clks, set_multicycle_path 2 -setup [-end], "
                            "from the core's registers to registers or to block-RAM pins, and into the core's registers from named "
                            "objects; the '1 -hold' beside a two-clk statement of the same ends; a set_max_delay of one period of "
                            "the core's clock or less; and a statement that under no reading of its patterns covers a path from, "
                            "into or inside the core or names a step-enable copy, a twin or the first-clk marker)" % (
                                args.sdc, st.lno, st.kind, why))

        def shape(st):
            if st.kind == "set_max_delay":
                return " (value %g, %s)" % (
                    st.value, "no period of the core's clock to compare it with" if period is None
                    else "the period of the core's clock is %g" % period if st.value > period + 1e-9
                    else "a period or less, but %d cells at an end of a path from or into the core's registers or the step enable's are "
                         "not clocked on the rising edge of the core's clock alone: %s" % (
                             len(off | odd), short(cells[ci].name for ci in off | odd)))
            if st.kind != "set_multicycle_path": return ""
            if st.hold: return " with %g -hold and no two-clk statement of the same ends beside it" % st.value
            if st.value != 2: return " with the multiplier %g" % st.value
            return " with -start" if "-start" in st.flags else ""

        def key(st):
            return (st.frm.kind, tuple(st.frm.pats), st.to.kind, tuple(st.to.pats))
        twoclk = set(key(st) for st in sts if st.kind == "set_multicycle_path" and st.setup and st.value == 2 and "-start" not in st.flags)

        self.sdc = []
        self.excused = []
        exc = [st for st in sts if st.kind in EXCEPTIONS_ALL]
        self.exc = (len(exc), hashlib.sha256("".join(st.text + "\n" for st in exc).encode("ascii")).hexdigest()[:16])
        for st in exc:
            ends_of(st)
            if st.kind == "set_clock_groups":
                groups = st.obj["-group"]
                n = sum(1 for g in groups if g.isclk)
                if n > 1: bad(st, "with the core's clock (%s) in %d groups" % (coreck.name, n))
                if off and (n or len(groups) == 1):
                    bad(st, "that cuts the core's clock (%s) from other clocks while %d cells at the other end of a path from or into the "
                            "core's registers or the step enable's are not on the core's clock alone (%s)" % (
                                coreck.name, len(off), short(cells[ci].name for ci in off)))
                continue
            f, t = st.frm, st.to
            mc = st.kind == "set_multicycle_path"
            two = mc and st.setup and st.value == 2 and "-start" not in st.flags
            hold1 = mc and st.hold and st.value == 1 and "-start" not in st.flags and key(st) in twoclk
            tf, tt = touch(f), touch(t)
            # ---- every pattern names something as its list's kind says: a list that names nothing there may be
            # dropped by a tool, and the statement then covers everything
            for o in (f, t):
                if o.kind in ("any", "clocks"): continue
                for p in o.pats:
                    if o.kind != "regs": ok = bool(o.per[p])
                    else: ok = any(cells[ci].typ in FLOPS or cells[ci].typ not in OUTPUTS for ci in o.per[p])
                    if ok: continue
                    last = p.rsplit("/", 1)[-1]
                    if (p in o.dead and (two or hold1) and not tf and not tt and o.kind == "pins" and o.own
                            and all(cells[ci].typ in BSRAM for ci in o.own) and any(q.rsplit("/", 1)[-1] == last and o.per[q] for q in o.pats)):
                        self.excused.append((st.lno, p)); continue
                    raise ReadError("%s:%d: %s: the pattern %s names %s" % (
                        args.sdc, st.lno, st.kind, p, "nothing in the netlist: no cell, instance, pin or net, and nothing inside a hard block"
                        if p in o.dead else "no %s (read another way it names %s)" % (
                            {"regs": "register", "pins": "pin", "ports": "port"}[o.kind],
                            short((cells[ci].name for ci in o.perwide[p]), 3) or "a net")))
            if hold1:
                continue                               # the hold check of a two-clk path, put back to the edge the data leaves at
            if st.kind == "set_max_delay" and period is not None and st.value <= period + 1e-9 and one_edge:
                continue                               # a clk or less, stated: it gives no path of the core more than a clk
            # ---- from here on the statement gives what it covers more than a clk, or no timing at all
            for o, end in ((f, "-from"), (t, "-to")):
                # (a list of the core's registers is read as registers: its patterns also match the nets of the
                # core's ports, which the step-enable copies drive)
                hit = ((o.own if o.core() else o.wide) & gset) | (o.own & rg.logic if o.kind == "pins" else frozenset())
                if hit: bad(st, "whose %s names %s%s: what leaves the step-enable copies, their twins and the first-clk marker, and what "
                            "they load, has one clk" % (end, short(cells[ci].name for ci in hit), shape(st)))
            if tf:
                # ---- from the core's registers
                if not f.core(): bad(st, "whose -from names cells of the core and is not a get_regs list of patterns that begin %s" % CORE)
                if not two: bad(st, "from the core's registers" + shape(st))
                if t.core(): pass
                elif t.kind == "regs" and not tt: pass
                elif t.kind == "pins" and not tt: self.nmem_stmts.append((st.lno, t))
                else: bad(st, "from the core's registers %s" % ("without -to" if t.kind == "any" else "to objects it does not sort"))
                self.sdc.append((st.lno, 2, f, t))
                continue
            if tt:
                # ---- into the core's registers, from objects outside it
                if not t.core(): bad(st, "whose -to names cells of the core and is not a get_regs list of patterns that begin %s" % CORE)
                if wide(f): bad(st, "into the core's registers from %s" % wide_text(f))
                if f.kind == "clocks": bad(st, "into the core's registers from a clock (%s)" % " ".join(f.pats))
                if not two: bad(st, "into the core's registers" + shape(st))
                self.sdc.append((st.lno, 2, f, t))
                self.into_core.append((st.lno, " ".join(f.pats), set(f.own)))
                continue
            # ---- names nothing of the core: does it cover a path of the core, or of the step enable, all the same?
            # A two-clk statement is read as its lists' kinds say; any other under every reading of its patterns.
            why = covers(f, t, not two)
            if why: bad(st, "between %s and %s%s: %s" % (wide_text(f) if wide(f, not two) else " ".join(f.pats)[:60],
                                                       wide_text(t) if wide(t, not two) else " ".join(t.pats)[:60], shape(st), why))
            if two: self.sdc.append((st.lno, 2, f, t))
            elif mc and any(p.startswith("u_acc/") for p in f.pats + t.pats):
                bad(st, "between objects of u_acc/" + shape(st))
        pins = [ln for ln, _ in self.nmem_stmts if ln is not None]
        if pins: self.nmem_stmts = [x for x in self.nmem_stmts if x[0] is not None]
        else: self.fail("g", "%s has no set_multicycle_path from the core's registers to pins (the near memory's address)" % args.sdc)
        self.nmem_objs = [o for _, o in self.nmem_stmts]

    # -- (j) the set of timing exceptions
    def exceptions(self):
        if self.sdc is None: return
        n, h = self.exc
        self.say("(j) timing exceptions of the constraints file (%s): %d statements, sha256 %s" % (", ".join(EXCEPTIONS_ALL), n, h))
        by = collections.defaultdict(list)
        for lno, p in self.excused: by[p].append(lno)
        for p, lnos in sorted(by.items()):
            self.say("    %s (line%s %s) names nothing in this netlist; the other patterns of its list name block RAMs" % (
                p, "" if len(lnos) == 1 else "s", ", ".join(map(str, lnos))))
        want = self.args.exceptions
        if want is None:
            self.say("    (no --exceptions given: the set is not compared with one that was read; this one is --exceptions %d,%s)" % (n, h))
            self.premise_lines.append("the timing exceptions of the constraints file are a set that a person has read "
                                      "(%d statements, sha256 %s; no --exceptions given)" % (n, h))
        elif want != (n, h):
            self.fail("j", "the constraints file has %d timing exceptions, sha256 %s; --exceptions requires %d with %s: the set has "
                           "changed and is to be read again before the option is" % (n, h, want[0], want[1]))
        else:
            self.say("    the set that --exceptions requires")

    # -- (k) the text of the constraints file
    def sdc_text(self):
        if self.sdc is None: return
        try: raw = open(self.args.sdc, "rb").read()
        except OSError as e: raise ReadError("%s: %s" % (self.args.sdc, e))
        num = re.compile(rb"(?<![A-Za-z_0-9.])\d+(?:\.\d+)?(?![A-Za-z_0-9.])")
        out, own = [], []
        for ln in raw.split(b"\n"):
            t = ln.strip()
            if (re.match(rb"create_clock\s+-name\s+clk_gs\s", t)
                    or (re.match(rb"set_clock_uncertainty\s", t) and re.search(rb"\{\s*clk_gs\s*\}", t))):
                own.append(t.decode("ascii", "replace"))
                ln = num.sub(b"#", ln)
            out.append(ln)
        h = hashlib.sha256(b"\n".join(out)).hexdigest()[:16]
        self.say("(k) text of the constraints file: %d bytes, sha256 %s with the numbers of these %d lines written as #" % (len(raw), h, len(own)))
        for t in own: self.say("    %s" % t)
        want = self.args.sdc_text
        if want is None:
            self.say("    (no --sdc-text given: the file is not compared with one that was read; this one is --sdc-text %s)" % h)
            self.premise_lines.append("the tool reads the constraints file as this check does (sha256 %s; no --sdc-text given)" % h)
        elif want != h:
            self.fail("k", "the constraints file's text has sha256 %s; --sdc-text requires %s: the file has changed and is to be "
                           "read again before the option is" % (h, want))
        else:
            self.say("    the text that --sdc-text requires")

    def run(self):
        nl, args = self.nl, self.args
        self.sdc = self.names = None
        self.nmem_stmts = [(None, Objects("pins", list(DEFAULT_NMEM_PINS)))]
        self.nmem_objs = [o for _, o in self.nmem_stmts]
        self.into_core = []
        if args.sdc: self.constraints()
        self.copies()
        self.premise_sets = self.premises()
        self.prem = [(lab, Eval(nl, p)) for lab, p in self.premise_sets]
        self.find_nmem()
        self.core_cells()
        self.hold()
        self.index_use()
        self.dd_cone()
        self.near_memory()
        self.two_clk()
        self.core_inputs()
        self.exceptions()
        self.sdc_text()


def main(argv=None):
    ap = argparse.ArgumentParser(description="Gate on a GowinSynthesis netlist of a build with the S7 accelerator: "
                                 "nothing a two-clk path of the core ends on may load in a step's first clk.",
                                 epilog="Exit status: 0 every check passed, 1 a check failed, 2 the netlist or the constraints file could not "
                                 "be read whole, or the constraints hold a statement this check refuses.")
    ap.add_argument("netlist", help="impl/gwsynthesis/<project>.vg of the build")
    ap.add_argument("--core-regs", type=int, metavar="N", help="required number of registers under u_acc/u_cpu/ "
                    "(447 with the deferred decimal, 406 without)")
    ap.add_argument("--copies", type=int, metavar="N", help="required CE_COPIES (default: whatever the netlist has, reported)")
    ap.add_argument("--dd", choices=("on", "off"), default="on", help="the deferred decimal's checks, (e) second half and (f): "
                    "on (default) for a core with dd_* registers, off for one without")
    ap.add_argument("--sdc", metavar="FILE", help="the constraints file the two-clk destinations are read from "
                    "(default: boards/a2mega/hdl/a2mega_138b.sdc beside this script's tools/ directory)")
    ap.add_argument("--assume", action="append", metavar="REG=V", help="for (h): take register REG (its name without the _s<n> suffix) "
                    "as V in every first clk; may be repeated; 'none' for no premise (default: u_acc/u_brk/run_c=1)")
    ap.add_argument("--use-contract", action="append", metavar="REG", help="for (h): a register (its name without bit and _s<n> suffix) "
                    "that by the source loads from the core in every clk and is used later; reported as not decided instead of failed; "
                    "may be repeated; 'none' for an empty list (default: u_acc/u_brk/wd_r and u_acc/u_brk/sreq_data)")
    ap.add_argument("--index-regs", metavar="N0,N1,..", help="required number of core registers behind each copy index, from index 0 "
                    "(58,74,65,97,42,24,46,41 with the deferred decimal and 9 copies; default: reported, not checked)")
    ap.add_argument("--two-clk-regs", type=int, metavar="N", help="for (h): required number of registers that the destination patterns "
                    "name (228; default: reported, not checked)")
    ap.add_argument("--not-decided", type=int, metavar="N", help="for (h): required number of registers reported NOT DECIDED "
                    "(16: wd_r 8, sreq_data 8; default: reported, not checked)")
    ap.add_argument("--into-core", metavar="S,N", help="for (i): required number S of two-clk statements into the core's registers from "
                    "outside it, and number N of cells their -from patterns name together (6,29: 9 block RAMs by their read clock pin "
                    "and 20 registers; default: reported, not checked)")
    ap.add_argument("--exceptions", metavar="N,HEX", help="for (j): required number N of timing exceptions in the constraints file "
                    "(set_false_path, set_multicycle_path, set_max_delay, set_clock_groups) and the first 16 hex digits HEX of the sha256 "
                    "of their text, as the result prints them (default: reported, not checked, and named as a premise)")
    ap.add_argument("--sdc-text", metavar="HEX", help="for (k): required first 16 hex digits of the sha256 of the constraints file's "
                    "text, as the result prints it (default: reported, not checked, and named as a premise)")
    ap.add_argument("--primitive", action="append", metavar="TYPE", default=[], help="a hard block outside u_acc/ that is neither a module "
                    "of the netlist nor a primitive this check knows; may be repeated (known: %s, and protected IP, ~name)" % " ".join(sorted(OPAQUE)))
    ap.add_argument("--marker", metavar="REG", default="u_acc/u_brk/dec_ok", help="for (h): the register that is 0 in a step's first clk; "
                    "used only when the netlist shows it is the registered complement of the step enable; 'none' to do without "
                    "(default: u_acc/u_brk/dec_ok)")
    ap.add_argument("--top", default="top", help="top module (default: top)")
    ap.add_argument("-v", "--verbose", action="store_true", help="list every register of (h), not only the groups")
    args = ap.parse_args(argv)
    args.dd = args.dd == "on"
    if args.index_regs is not None:
        try: args.index_regs = [int(v) for v in args.index_regs.split(",")]
        except ValueError: ap.error("--index-regs: a comma-separated list of numbers expected")
    if args.into_core is not None:
        try: args.into_core = tuple(int(v) for v in args.into_core.split(","))
        except ValueError: args.into_core = ()
        if len(args.into_core) != 2: ap.error("--into-core: two numbers expected, statements,objects")
    if args.exceptions is not None:
        m = re.fullmatch(r"(\d+),([0-9a-f]{16})", args.exceptions)
        if not m: ap.error("--exceptions: a number and 16 hex digits expected, N,HEX")
        args.exceptions = (int(m.group(1)), m.group(2))
    if args.sdc_text is not None and not re.fullmatch(r"[0-9a-f]{16}", args.sdc_text):
        ap.error("--sdc-text: 16 hex digits expected")
    if args.assume is None: args.assume = ["u_acc/u_brk/run_c=1"]
    if args.use_contract is None: args.use_contract = ["u_acc/u_brk/wd_r", "u_acc/u_brk/sreq_data"]
    if args.sdc is None:
        args.sdc = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "boards", "a2mega", "hdl", "a2mega_138b.sdc")
    sys.setrecursionlimit(100000)
    t0 = time.time()
    out = []
    print("gs_accel_netlist_check %s" % args.netlist)
    try:
        mods, odd = read_modules(args.netlist)
        if odd:
            raise ReadError("%d lines of the netlist were not understood, first: line %d in %s: %s" % ((len(odd),) + odd[0]))
        nl = flatten(mods, args.top, OPAQUE | set(args.primitive))
        if nl.width: raise ReadError("port width differs from its connection at %s pin %s (%d / %d)" % nl.width[0])
        if nl.multi: raise ReadError("net %s has two drivers: %s and %s" % (nl.name(nl.multi[0][0]), nl.multi[0][1], nl.multi[0][2]))
        if nl.dupnames: raise ReadError("two cells named %s" % nl.dupnames[0])
        undriven = [(c.name, pin, nl.name(b)) for c in nl.cells if c.name.startswith("u_acc/")
                    for pin, bits in c.pins.items() if pin not in OUTPUTS.get(c.typ, ())
                    for b in bits if b is not None and b > 1 and b not in nl.drv]
        if undriven:
            raise ReadError("%d input pins of cells under u_acc/ are on a net that nothing drives, first: %s pin %s (net %s)" % (
                (len(undriven),) + undriven[0]))
        # a register's D, clock, clock enable, set / reset, clear / preset: each connected (an open pin is read
        # by one tool as a constant and by another as nothing)
        openpins = [(c.name, c.typ, p) for c in nl.cells if c.typ in FLOPS and c.name.startswith("u_acc/")
                    for p in ("D", "CLK") + (("CE",) if FLOPS[c.typ][2] else ()) + FLOPS[c.typ][0] + FLOPS[c.typ][1]
                    if not c.pins.get(p) or c.pins[p][0] is None]
        if openpins:
            raise ReadError("%d pins of registers under u_acc/ are not connected, first: %s (%s) pin %s" % ((len(openpins),) + openpins[0]))
        print("    %d modules, %d leaf cells, %d of them under u_acc/; constraints %s" % (
            len(mods), len(nl.cells), sum(1 for c in nl.cells if c.name.startswith("u_acc/")), args.sdc))
        if nl.unknown:
            print("    hard blocks and protected IP outside u_acc/, not looked into: %s" % "  ".join("%s %d" % kv for kv in sorted(nl.unknown.items())))
        chk = Check(nl, args, out)
        chk.run()
    except ReadError as e:
        for line in out: print(line)
        print("ERROR %s" % e)
        print("RESULT: NOT CHECKED (%.1f s)" % (time.time() - t0))
        return 2
    for line in out: print(line)
    prem = getattr(chk, "premise_lines", ["the step enable is 0 in the clk after a clk in which it was 1 (a step takes two clks)"])
    print("PREMISES, taken as given and not checked here:")
    for i, line in enumerate(prem, 1): print("    %d. %s" % (i, line))
    nf = len(chk.fails)
    und = getattr(chk, "undecided", 0)
    tail = "%d registers of (h) not decided, %d premises not checked" % (und, len(prem))
    if nf:
        by = collections.Counter(cls for cls, _ in chk.fails)
        print("RESULT: FAIL, %d failure%s (%s); %s (%.1f s)" % (nf, "" if nf == 1 else "s", " ".join("%s:%d" % kv for kv in sorted(by.items())), tail, time.time() - t0))
        return 1
    print("RESULT: PASS; %s (%.1f s)" % (tail, time.time() - t0))
    return 0


if __name__ == "__main__":
    sys.exit(main())