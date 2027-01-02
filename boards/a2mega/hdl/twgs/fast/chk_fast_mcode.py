#!/usr/bin/env python3
"""Check fast/mcode.sv for what the deferred decimal in F65C816.sv rests on.

The step's ALU adds in binary; a decimal ADC / SBC step loads A and the flags with
the binary result and a second ALU delivers the decimal result at the edge of the
next step (F65C816.sv, "the deferred decimal").  That is the same machine only while
the microcode has these properties, which nothing else in the build checks:

  the rows that can add in decimal (the adder's sum selected, second operation ADC
  011 or SBC 111; "adder rows" below)
    A1  load A (regAXY 101), take the flags from the ALU (loadP 001), do not load T
        (loadT 00)
    A2  end their instruction when they load: stateCtrl 010 (never a branch row), or
        100 with nothing loaded in the step that goes on to the high byte
        (byteSel[1] 0, PF_FORCE / PF_X8 / PF_M16 / PF_X16 0)
    A3  pass their operand through the first operation (fstOp 100), and an SBC row
        has fc 1: the second ALU's control word is built from that, and its
        overflow comes from the adder, not from the V flag
    A4  are the two rows - the low byte's (stateCtrl 100), then the last (010) - of
        each ADC and SBC opcode (61 63 65 67 69 6D 6F 71 72 73 75 77 79 7D 7F and the
        same at E1..FF) and no others: 60 rows
    A5  load what the core's "a decimal result is owed" is made from, and nothing
        else: the low byte's row byteSel 01 and PF_M8 (the low byte and the flags
        with an 8-bit A), the last row byteSel 10 and PF_M16 (the whole of a 16-bit
        A and its flags); no other PF_* bit; and the operand width from the M flag
        alone (W16_M, not W16_FORCE or W16_X), as in the fetch row: the second ALU
        adds at the width its step had
  the rows that load X or Y have no second operation (secOp 100, the sum not
  selected), and no row that loads T from the ALU selects the sum: those three
  registers take the ALU's result ahead of the adder
    B1  X / Y        B2  T
  the fetch row - the step after every row that ends an instruction - loads nothing
  but PC, puts nothing on the bus and passes through the ALU
    C1  in both forms of the table (F65C816_mcode, F65C816_mcode_s): every field of
        the row has the value listed in FETCH below
    C2  and so have its successor columns: 0 (step 1's address is PBR:PC), in
        FETCH_ROW and in the SN that F65C816_mcode loads beside each fetch row
  the decoded ALU columns say what the fields say
    D1  AF_TAB, and the same columns of ROW_TAB / ST1ROW_TAB

The table exists twice.  F65C816_mcode looks its rows up in M_TAB / AF_TAB / XT_TAB /
SUCC_TAB, where a row no opcode reaches is written as x.  F65C816_mcode_s - the form
the FPGA is built from - reads them from ROW_TAB (a block memory, the same four
tables side by side with every x stored as 0) and takes step 1 from ST1ROW_TAB.  So
A1 - A4, B1, B2 and D1 are checked three times, on each table's own bits: on the
rows M_TAB defines, on every row of ROW_TAB, and on every row of ST1ROW_TAB.  A row
of the memory is never excused by what the other form says about it.  And the two
forms must be the same table:
    X1  a row of M_TAB is defined in all its bits or in none (a row with some x is
        neither a row to check nor a row to skip), and AF_TAB / XT_TAB are x in
        exactly the rows where M_TAB is
    X2  ROW_TAB holds no x, and is all zero where M_TAB is not defined
    D2  where M_TAB is defined, ROW_TAB holds M_TAB / AF_TAB / XT_TAB / SUCC_TAB (x
        as 0); ST1ROW_TAB holds step 1 of every opcode, defined in all its bits but
        the successor columns, which are SUCC_TAB's
And the tables derived from the rows must say what the rows say (the core forms the
next step's address and bus status from them, a step ahead):
    S1  SUCC_TAB row i holds the address fields {addrBus, addrInc, byteSel[1], outBus,
        va} of rows i + 1 and i + 2 of the same opcode (x where there is none)
    S2  NA_TAB row i holds those fields of row i
    S3  ST1_TAB holds va[0] of each opcode's step 1, and whether that step ends a
        two-cycle instruction (va 00 and stateCtrl 010)
    S4  every row that a defined row's stateCtrl can go on to is defined

What is read, and how.  Line comments and block comments are removed first, a string
literal being passed over whole (a quote behind a backslash does not end it), so text
in a comment is neither a row nor hides one.  Of what is left only this is read, as
text, and each piece must be written in the one form gen_fast_mcode.py writes it in:
    localparam logic [w-1:0] NAME[0:n-1] = '{ENTRY, ENTRY, ...};     the eight tables
    localparam logic [w-1:0] NAME = ENTRY;                           AF_FETCH, FETCH_ROW
    MI <= ENTRY; AF <= AF_FETCH; XT <= ENTRY; SN <= ENTRY; end       the fetch row, twice
where ENTRY is a sized binary constant (N'b and at most N of the digits 0 1 x, with _
between them) or one concatenation {.., ..} of such constants.  Nothing is evaluated.
The check stops with exit status 1, before any property is looked at, when
    - an entry or a constant is anything else: an operator, a hex or decimal constant,
      a name, a replication, a nested concatenation, a string;
    - one of the ten names is given a value more than once anywhere in the file (a
      second declaration in another module, a parameter beside the localparam) or is
      not declared in the form above;
    - a declaration stands between `ifdef / `ifndef and `endif, or the file holds any
      other compiler directive or a macro;
    - a string literal does not end on its line.
A fetch row that is not the four assignments with "end" directly behind them is a
finding of C1.

What this does not establish: that the table is the one gen_fast_mcode.py writes
("gen_fast_mcode.py --check" regenerates it and compares the bytes), or that a table
with these properties is a correct 65C816 (the benches run it against the stock core).
A table changed alike in every form, in a field none of the properties above names,
passes here.  And the logic around the tables is not read: which of the file's modules
the core instantiates, how a table is indexed, how a row's columns are taken apart,
whether a module uses these names or others.  A change there passes this check and
fails the comparison of the bytes; this check is the whole gate only on a file that
passes "gen_fast_mcode.py --check".

Usage: chk_fast_mcode.py [mcode.sv]      (default: the mcode.sv beside this script)
Exit status 0 if every property holds; 1 with one line per finding, or with one line
naming what could not be read.
gen_fast_mcode.py runs it on the table it has just written, and the bench suite
(sim/broker/run_gs_broker_sim.sh) runs it before it builds.
"""
import pathlib
import re
import sys

MI_FIELDS = (("stateCtrl", 3), ("addrBus", 4), ("addrInc", 2), ("loadP", 3), ("loadT", 2), ("muxCtrl", 2),
             ("addrCtrl", 8), ("loadPC", 3), ("loadSP", 3), ("regAXY", 3), ("loadDKB", 2), ("busCtrl", 6),
             ("ALUCtrl", 5), ("byteSel", 2), ("outBus", 3), ("va", 2))                       # FMicroInst_r, 53 bits
AF_FIELDS = (("FST", 8), ("SEC", 8), ("SEL_ADD", 1), ("fstOp", 3), ("secOp", 3), ("fc", 1), ("w16", 1))   # FALUCtrl_r, 25
XT_FIELDS = (("SB_SEL", 8), ("DB_SEL", 6), ("W16_FORCE", 1), ("W16_M", 1), ("W16_X", 1), ("PF_PLB", 1), ("PF_PLD", 1),
             ("PF_TSX", 1), ("PF_FORCE", 1), ("PF_M8", 1), ("PF_X8", 1), ("PF_M16", 1), ("PF_X16", 1))        # 25
MI_W, AF_W, XT_W, SN_W = 53, 25, 25, 24
BODY_W = MI_W + AF_W + XT_W                 # the columns the core's step is made from; the rest are the successor columns
ROW_W = BODY_W + SN_W

# the opcodes that add in decimal: ADC and SBC in their fifteen addressing modes
ADDER_OPCODES = frozenset(base | low for base in (0x60, 0xE0)
                          for low in (0x01, 0x03, 0x05, 0x07, 0x09, 0x0D, 0x0F, 0x11, 0x12, 0x13, 0x15, 0x17, 0x19, 0x1D, 0x1F))
ADDER_ROWS = 2 * len(ADDER_OPCODES)         # 60
NA_W, ST1_W = 12, 2

# C1: the fetch row, field by field
FETCH = (("stateCtrl", "000"), ("addrBus", "0000"), ("addrInc", "00"), ("loadP", "000"), ("loadT", "00"), ("muxCtrl", "00"),
         ("addrCtrl", "00000000"), ("loadPC", "001"), ("loadSP", "000"), ("regAXY", "000"), ("loadDKB", "00"),
         ("busCtrl", "000000"), ("ALUCtrl", "00000"), ("byteSel", "00"), ("outBus", "000"), ("va", "11"),
         ("FST", "00010000"), ("SEC", "00010000"), ("SEL_ADD", "0"), ("fstOp", "100"), ("secOp", "100"), ("fc", "0"), ("w16", "0"),
         ("SB_SEL", "00000001"), ("DB_SEL", "000001"), ("W16_FORCE", "0"), ("W16_M", "1"), ("W16_X", "0"), ("PF_PLB", "0"),
         ("PF_PLD", "0"), ("PF_TSX", "0"), ("PF_FORCE", "0"), ("PF_M8", "0"), ("PF_X8", "0"), ("PF_M16", "0"), ("PF_X16", "0"))
# A5: what an adder row loads, by its stateCtrl: (byteSel, the one PF_* bit that is 1)
ADDER_LOADS = {"100": ("01", "PF_M8"), "010": ("10", "PF_M16")}
PF_BITS = ("PF_PLB", "PF_PLD", "PF_TSX", "PF_FORCE", "PF_M8", "PF_X8", "PF_M16", "PF_X16")
# the rows a row can go on to, by stateCtrl, as offsets from its state; None is the fetch step
# (a branch's first step with stateCtrl 010 goes to the fetch or to state 2)
SUCCESSORS = {"000": (1,), "001": (1, 2), "010": (None,), "011": (None, 1), "100": (1, None), "101": (1, 2), "110": (1, 2),
              "111": (1, 2)}


def unreadable(text):
    sys.exit("chk_fast_mcode: not read, nothing checked: " + text)


def strip_comments(src):
    """The text without its // and /* */ comments; line ends are kept.  A string literal is passed over
    whole - a quote behind a backslash does not end it - and its content is blanked: nothing in a
    string is a row, a name or a comment."""
    out, i, n = [], 0, len(src)
    while i < n:
        two = src[i:i + 2]
        if two == "//":
            j = src.find("\n", i)
            i = n if j < 0 else j
        elif two == "/*":
            j = src.find("*/", i + 2)
            if j < 0:
                unreadable("a block comment that does not end")
            out.append("\n" * src.count("\n", i, j + 2) or " ")
            i = j + 2
        elif src[i] == '"':
            j = i + 1
            while j < n and src[j] != '"':
                if src[j] == "\\":
                    j += 1
                if j < n and src[j] in "\r\n":
                    j = n
                j += 1
            if j >= n:
                unreadable("line %d: a string literal that does not end on its line" % (src.count("\n", 0, i) + 1))
            out.append('"' + " " * (j - i - 1) + '"')
            i = j + 1
        else:
            out.append(src[i])
            i += 1
    return "".join(out)


def conditional(src):
    """The spans of the text between `ifdef / `ifndef and the `endif that ends it.  Any other
    compiler directive, and any macro, is something this check does not read."""
    spans, open_ = [], []
    for m in re.finditer(r"`(\w*)", src):
        word = m.group(1)
        if word in ("ifdef", "ifndef"):
            open_.append(m.start())
        elif word in ("else", "elsif", "endif"):
            if not open_:
                unreadable("line %d: `%s without `ifdef" % (src.count("\n", 0, m.start()) + 1, word))
            if word == "endif":
                start = open_.pop()
                if not open_:
                    spans.append((start, m.end()))
        else:
            unreadable("line %d: `%s: a compiler directive or a macro (only `ifdef, `ifndef, `else, `elsif and `endif "
                       "are passed over)" % (src.count("\n", 0, m.start()) + 1, word))
    if open_:
        unreadable("an `ifdef without `endif")
    return spans


_RE_LITERAL = re.compile(r"^(\d+)'b([01xX_]+)$")
_RE_MARKS = re.compile(r"[{},;]")


def literal_bits(text):
    """A sized binary constant N'b... as its N bits (extended on the left as the language does); None if the text is not one."""
    m = _RE_LITERAL.match(text)
    if not m:
        return None
    width, digits = int(m.group(1)), m.group(2).replace("_", "").lower()
    if width == 0 or not digits or len(digits) > width:
        return None
    return digits.rjust(width, "x" if digits[0] == "x" else "0")


def entry_bits(text):
    """An entry as this check reads one - a sized binary constant, or one concatenation {.., ..} of them - as a
    string of 0 / 1 / x; None for anything else (an operator, another base, a name, a replication, a string)."""
    text = text.strip()
    if text.startswith("{") and text.endswith("}"):
        parts = [literal_bits(part.strip()) for part in text[1:-1].split(",")]
        return None if None in parts else "".join(parts)
    return literal_bits(text)


def declared(src, name, pattern, spans, what):
    """The one place where `name` is given a value: it must be the declaration `pattern` describes, outside
    every `ifdef, and no other text of the file may give the name a value."""
    m = re.search(r"(?<![\w$])localparam\s+logic\s*" + pattern, src)
    if not m:
        unreadable("%s not found in the form 'localparam logic [..] %s ... ='" % (what, name))
    given = [g.start() for g in re.finditer(r"(?<![\w$.`])%s\s*(?:\[[^\]]*\]\s*)*=(?!=)" % name, src)]
    if len(given) != 1 or not m.start() <= given[0] < m.end():
        unreadable("%s is given a value %d times in the file (lines %s): which one the core uses is not something this "
                   "check reads" % (name, len(given), ", ".join(str(src.count("\n", 0, g) + 1) for g in given)))
    if any(a <= m.start() < b for a, b in spans):
        unreadable("%s is declared between `ifdef and `endif (line %d)" % (name, src.count("\n", 0, m.start()) + 1))
    return m


def table(src, name, count, width, spans):
    m = declared(src, name, r"\[\s*%d\s*:\s*0\s*\]\s*%s\s*\[\s*0\s*:\s*%d\s*\]\s*=\s*'\{" % (width - 1, name, count - 1), spans,
                 "table %s[0:%d] of %d bits" % (name, count - 1, width))
    # the entries: what stands between the commas that are inside no braces, up to the brace that closes the table
    texts, depth, start, end = [], 0, m.end(), None
    for mark in _RE_MARKS.finditer(src, m.end()):
        ch = mark.group()
        if ch == "{":
            depth += 1
        elif ch == "}":
            if depth == 0:
                end = mark.start()
                break
            depth -= 1
        elif ch == ";":
            break
        elif depth == 0:
            texts.append(src[start:mark.start()])
            start = mark.end()
    if end is None or not re.match(r"\s*;", src[end + 1:end + 200]):
        unreadable("table %s does not end with '};' (line %d)" % (name, src.count("\n", 0, start) + 1))
    texts.append(src[start:end])
    rows = [entry_bits(t) for t in texts]
    for i, r in enumerate(rows):
        if r is None:
            unreadable("table %s entry %d is not a binary constant or a concatenation of binary constants: %s"
                       % (name, i, " ".join(texts[i].split())[:120] or "(empty)"))
    if len(rows) != count or any(len(r) != width for r in rows):
        unreadable("table %s: %d entries of widths %s, expected %d of %d bits"
                   % (name, len(rows), sorted(set(len(r) for r in rows)), count, width))
    return rows


def const(src, name, width, spans):
    m = declared(src, name, r"\[\s*%d\s*:\s*0\s*\]\s*%s\s*=\s*([^;]*);" % (width - 1, name), spans,
                 "constant %s of %d bits" % (name, width))
    v = entry_bits(m.group(1))
    if v is None or len(v) != width:
        unreadable("constant %s is not a binary constant of %d bits: %s" % (name, width, " ".join(m.group(1).split())[:120]))
    return v


def fields(word, layout):
    out, at = {}, 0
    for name, width in layout:
        out[name] = word[at:at + width]
        at += width
    assert at == len(word)
    return out


def split(mi, af, xt):
    row = fields(mi, MI_FIELDS)
    row.update(fields(af, AF_FIELDS))
    row.update(fields(xt, XT_FIELDS))
    return row


def split_body(body):
    return split(body[:MI_W], body[MI_W:MI_W + AF_W], body[MI_W + AF_W:BODY_W])


def onehot(code):
    return format(1 << int(code, 2), "08b")


class Form:
    """One table's rows put to A1 - A3, B1, B2 and D1; what A4 needs is collected."""

    def __init__(self, name, bad):
        self.name, self.bad = name, bad
        self.adder = {}                     # opcode -> [(state, stateCtrl)]
        self.rows = self.n_x = self.n_y = self.n_t = 0

    def row(self, ir, state, body):
        """body: the row's 103 defined bits (MI, AF, XT)"""
        where = "%s row %02X state %d:" % (self.name, ir, state)
        bad = self.bad
        r = split_body(body)
        self.rows += 1
        # D1: the decoded ALU columns
        if r["FST"] != onehot(r["fstOp"]) or r["SEC"] != onehot(r["secOp"]) or \
           (r["SEL_ADD"] == "1") != (r["secOp"] in ("011", "110", "111")):
            bad("D1", where, "FST %s SEC %s SEL_ADD %s do not decode fstOp %s secOp %s"
                % (r["FST"], r["SEC"], r["SEL_ADD"], r["fstOp"], r["secOp"]))
        # ---- adder rows: what dec_sel in F65C816.sv selects (SEL_ADD & secOp[0])
        if r["SEL_ADD"] == "1" and r["secOp"][2] == "1":
            self.adder.setdefault(ir, []).append((state, r["stateCtrl"]))
            if r["secOp"] not in ("011", "111"):
                bad("A3", where, "the sum is selected with secOp %s: neither ADC (011) nor SBC (111)" % r["secOp"])
            if r["regAXY"] != "101" or ir == 0xEB:
                bad("A1", where, "an adder row that does not load A (regAXY %s): its result would stay binary" % r["regAXY"])
            if r["loadP"] != "001":
                bad("A1", where, "an adder row with loadP %s, not 001 (the flags from the ALU)" % r["loadP"])
            if r["loadT"] != "00":
                bad("A1", where, "an adder row that loads T (loadT %s)" % r["loadT"])
            if r["stateCtrl"] == "010":
                if (ir & 0x1F) == 0x10 and state == 1:
                    bad("A2", where, "an adder row in a branch's first step: a taken branch does not end the instruction")
            elif r["stateCtrl"] == "100":
                if r["byteSel"][0] != "0" or "1" in (r["PF_FORCE"], r["PF_X8"], r["PF_M16"], r["PF_X16"]):
                    bad("A2", where, "an adder row with stateCtrl 100 that loads A or the flags when the instruction goes on "
                        "(byteSel %s PF_FORCE %s PF_X8 %s PF_M16 %s PF_X16 %s)"
                        % (r["byteSel"], r["PF_FORCE"], r["PF_X8"], r["PF_M16"], r["PF_X16"]))
            else:
                bad("A2", where, "an adder row with stateCtrl %s: the step after it is not always the fetch" % r["stateCtrl"])
            if r["fstOp"] != "100":
                bad("A3", where, "an adder row whose first operation is %s, not 100 (pass)" % r["fstOp"])
            if r["secOp"] == "111" and r["fc"] != "1":
                bad("A3", where, "an SBC row with fc 0: its overflow is the V flag, which the second ALU does not have")
            if r["stateCtrl"] in ADDER_LOADS:
                bs, pf = ADDER_LOADS[r["stateCtrl"]]
                got = [n for n in PF_BITS if r[n] == "1"]
                if r["byteSel"] != bs or got != [pf]:
                    bad("A5", where, "an adder row with stateCtrl %s, byteSel %s and %s: byteSel %s and %s alone expected"
                        % (r["stateCtrl"], r["byteSel"], " ".join(got) or "no PF_* bit", bs, pf))
            if (r["W16_FORCE"], r["W16_M"], r["W16_X"]) != ("0", "1", "0"):
                bad("A5", where, "an adder row whose operand width is not the M flag's alone (W16_FORCE %s W16_M %s W16_X %s)"
                    % (r["W16_FORCE"], r["W16_M"], r["W16_X"]))
        # ---- X, Y and T ahead of the adder
        if r["regAXY"] in ("110", "111"):
            if r["regAXY"] == "110":
                self.n_x += 1
            else:
                self.n_y += 1
            if r["SEL_ADD"] != "0" or r["secOp"] != "100":
                bad("B1", where, "loads %s with a second operation (secOp %s, SEL_ADD %s): the register takes the first "
                    "operation's result" % ("X" if r["regAXY"] == "110" else "Y", r["secOp"], r["SEL_ADD"]))
        if r["loadT"] == "10":
            self.n_t += 1
            if r["SEL_ADD"] != "0":
                bad("B2", where, "loads T from the ALU with the adder's sum selected (secOp %s)" % r["secOp"])

    def count(self):
        return sum(len(v) for v in self.adder.values())

    def a4(self, step1_only=False):
        """the adder rows are the two rows of each ADC / SBC opcode and no others"""
        for ir in sorted(set(self.adder) | set(ADDER_OPCODES)):
            got = sorted(self.adder.get(ir, []))
            where = "%s opcode %02X:" % (self.name, ir)
            if ir not in ADDER_OPCODES:
                self.bad("A4", where, "adder rows (state %s) in an opcode that is neither ADC nor SBC"
                         % ", ".join(str(s) for s, _ in got))
            elif step1_only:
                # of step 1, only the immediate forms' low-byte row is an adder row
                want = [(1, "100")] if ir in (0x69, 0xE9) else []
                if got != want:
                    self.bad("A4", where, "step 1 is %s adder row (stateCtrl %s)" % (
                        "an" if got else "not an", ", ".join(c for _, c in got) or "-"))
            elif len(got) != 2 or [c for _, c in got] != ["100", "010"] or got[1][0] != got[0][0] + 1:
                self.bad("A4", where, "its adder rows are %s; the low byte's row (stateCtrl 100) and the row after it (010) expected"
                         % (", ".join("state %d stateCtrl %s" % sc for sc in got) or "none"))
        if not step1_only and self.count() != ADDER_ROWS:
            self.bad("A4", "%s:" % self.name, "%d adder rows, not %d" % (self.count(), ADDER_ROWS))


def check(path, label=None):
    """-> (findings, summary line)"""
    src = strip_comments(pathlib.Path(path).read_text())
    spans = conditional(src)
    m_tab = table(src, "M_TAB", 2048, MI_W, spans)
    af_tab = table(src, "AF_TAB", 2048, AF_W, spans)
    xt_tab = table(src, "XT_TAB", 2048, XT_W, spans)
    sn_tab = table(src, "SUCC_TAB", 2048, SN_W, spans)
    row_tab = table(src, "ROW_TAB", 2048, ROW_W, spans)
    st1_tab = table(src, "ST1ROW_TAB", 256, ROW_W, spans)
    na_tab = table(src, "NA_TAB", 2048, NA_W, spans)
    s1_tab = table(src, "ST1_TAB", 256, ST1_W, spans)
    af_fetch = const(src, "AF_FETCH", AF_W, spans)
    fetch_row = const(src, "FETCH_ROW", ROW_W, spans)

    errors = []

    def bad(tag, where, text):
        errors.append("%s  %-30s %s" % (tag, where, text))

    lut, rom, st1 = Form("M_TAB", bad), Form("ROW_TAB", bad), Form("ST1ROW_TAB", bad)

    # ---- the LUT form; index {IR, state - 1}: the row a step in state 1..8 runs
    defined = set()
    for i in range(2048):
        ir, state = i >> 3, (i & 7) + 1
        where = "M_TAB row %02X state %d:" % (ir, state)
        undefined = [set(t[i]) == {"x"} for t in (m_tab, af_tab, xt_tab)]
        partly = ["x" in t[i] and set(t[i]) != {"x"} for t in (m_tab, af_tab, xt_tab)]
        if partly[0]:
            bad("X1", where, "%d of the row's %d bits are x: neither a row nor an undefined row" % (m_tab[i].count("x"), MI_W))
            continue
        if partly[1] or partly[2] or undefined[1] != undefined[0] or undefined[2] != undefined[0]:
            bad("X1", where, "M_TAB is %s here, AF_TAB %s, XT_TAB %s" % tuple(
                "partly x" if p else "x" if u else "defined" for u, p in zip(undefined, partly)))
            continue
        if undefined[0]:
            continue
        defined.add(i)
        lut.row(ir, state, m_tab[i] + af_tab[i] + xt_tab[i])
    lut.a4()

    # ---- the block-memory form, on its own bits: every row of ROW_TAB, whatever M_TAB says of it
    for i in range(2048):
        ir, state = i >> 3, (i & 7) + 1
        where = "ROW_TAB row %02X state %d:" % (ir, state)
        if "x" in row_tab[i]:
            bad("X2", where, "%d bits of the memory's row are x" % row_tab[i].count("x"))
            continue
        if set(row_tab[i]) != {"0"}:        # (an all-zero row loads nothing and selects nothing)
            rom.row(ir, state, row_tab[i][:BODY_W])
        if i in defined:
            if row_tab[i][:BODY_W] != m_tab[i] + af_tab[i] + xt_tab[i]:
                bad("D2", where, "differs from M_TAB / AF_TAB / XT_TAB")
            if row_tab[i][BODY_W:] != sn_tab[i].replace("x", "0"):
                bad("D2", where, "its successor columns differ from SUCC_TAB")
        elif set(m_tab[i]) == {"x"} and set(row_tab[i]) != {"0"}:
            bad("X2", where, "M_TAB does not define this row and the memory holds %d one bits in it" % row_tab[i].count("1"))
    rom.a4()

    # ---- step 1 of each opcode, on its own bits
    for ir in range(256):
        where = "ST1ROW_TAB row %02X state 1:" % ir
        i = ir * 8
        body = st1_tab[ir][:BODY_W]
        if "x" in body:
            bad("D2", where, "%d bits of step 1 are x" % body.count("x"))
        else:
            st1.row(ir, 1, body)
        if i not in defined:
            bad("D2", where, "M_TAB does not define step 1 of this opcode")
        elif body != m_tab[i] + af_tab[i] + xt_tab[i]:
            bad("D2", where, "differs from M_TAB / AF_TAB / XT_TAB")
        if st1_tab[ir][BODY_W:] != sn_tab[i]:
            bad("D2", where, "its successor columns differ from SUCC_TAB")
        if "x" not in row_tab[i] and st1_tab[ir].replace("x", "0") != row_tab[i]:
            bad("D2", where, "differs from ROW_TAB's step 1 of the opcode")
    st1.a4(step1_only=True)

    # ---- S1 - S4: the tables derived from the rows, and where a row goes on to
    def na(j, ir):
        """the address fields of row j as the core takes them a step ahead; x outside opcode ir or where no row is"""
        if j >= 2048 or (j >> 3) != ir or j not in defined:
            return "x" * NA_W
        r = fields(m_tab[j], MI_FIELDS)
        return r["addrBus"] + r["addrInc"] + r["byteSel"][0] + r["outBus"] + r["va"]

    for i in range(2048):
        ir, state = i >> 3, (i & 7) + 1
        where = "row %02X state %d:" % (ir, state)
        if set(m_tab[i]) != {"x"} and i not in defined:
            continue                        # X1 has the row
        want = "x" * SN_W if i not in defined else na(i + 1, ir) + na(i + 2, ir)
        if sn_tab[i] != want:
            bad("S1", "SUCC_TAB " + where, "%s is not the address fields of the two rows after it (%s)" % (sn_tab[i], want))
        if na_tab[i] != na(i, ir):
            bad("S2", "NA_TAB " + where, "%s is not the row's address fields (%s)" % (na_tab[i], na(i, ir)))
        if i not in defined:
            continue
        ctrl = fields(m_tab[i], MI_FIELDS)["stateCtrl"]
        goes = SUCCESSORS[ctrl] + ((1,) if ctrl == "010" and (ir & 0x1F) == 0x10 and state == 1 else ())
        for step in goes:
            if step is not None and (state + step > 8 or i + step not in defined):
                bad("S4", "M_TAB " + where, "stateCtrl %s goes on to state %d, which is not a row" % (ctrl, state + step))
    for ir in range(256):
        if ir * 8 in defined:
            r = fields(m_tab[ir * 8], MI_FIELDS)
            want = r["va"][1] + ("1" if r["va"] == "00" and r["stateCtrl"] == "010" else "0")
            if s1_tab[ir] != want:
                bad("S3", "ST1_TAB opcode %02X:" % ir, "%s is not {va[0], ends a two-cycle instruction} of step 1 (%s)" % (s1_tab[ir], want))

    # ---- C1, C2: the fetch row and its successor columns, both forms
    lut_fetch = list(re.finditer(r"(?<![\w$.])MI\s*<=\s*(\{[^;]*\})\s*;\s*AF\s*<=\s*AF_FETCH\s*;\s*XT\s*<=\s*([^;]*);\s*"
                                 r"SN\s*<=\s*([^;]*);\s*end(?![\w$])", src))
    forms = [("F65C816_mcode_s FETCH_ROW:", fetch_row[:MI_W], fetch_row[MI_W:MI_W + AF_W], fetch_row[MI_W + AF_W:BODY_W],
              fetch_row[BODY_W:])]
    if len(lut_fetch) != 2:
        bad("C1", "F65C816_mcode:", "expected the fetch row twice (reset, the next state 0), each as 'MI <= {..}; AF <= AF_FETCH; "
            "XT <= ..; SN <= ..; end'; found %d" % len(lut_fetch))
    if len(re.findall(r"(?<![\w$.])MI\s*<=\s*\{", src)) != len(lut_fetch):
        bad("C1", "F65C816_mcode:", "a literal microinstruction that is not a whole fetch row (MI, AF_FETCH, XT, SN, end)")
    for m in lut_fetch:
        where = "F65C816_mcode fetch row (line %d):" % (src.count("\n", 0, m.start()) + 1)
        if any(a <= m.start() < b for a, b in spans):
            bad("C1", where, "stands between `ifdef and `endif")
        got = [entry_bits(t) for t in m.groups()]
        for what, v, t in zip(("MI", "XT", "SN"), got, m.groups()):
            if v is None:
                bad("C1", where, "%s is not a binary constant or a concatenation of binary constants: %s" % (what, " ".join(t.split())[:100]))
        forms.append((where, got[0] or "", af_fetch, got[1] or "", got[2] or ""))
    for where, mi, af, xt, sn in forms:
        if (len(mi), len(af), len(xt)) != (MI_W, AF_W, XT_W) or "x" in mi + af + xt:
            bad("C1", where, "not %d + %d + %d defined bits" % (MI_W, AF_W, XT_W))
            continue
        r = split(mi, af, xt)
        for name, value in FETCH:
            if r[name] != value:
                bad("C1", where, "%s is %s, not %s: the step after a decimal step must only fetch" % (name, r[name], value))
        if (mi, af, xt) != forms[0][1:4]:
            bad("C1", where, "differs from FETCH_ROW")
        if sn != "0" * SN_W:
            bad("C2", where, "its successor columns are %s, not 0: the address of the step after the fetch is PBR:PC"
                % (sn or "not a %d-bit constant" % SN_W))
    if "x" in fetch_row:
        bad("C1", "F65C816_mcode_s FETCH_ROW:", "%d of its bits are x" % fetch_row.count("x"))

    name = label or pathlib.Path(path).name
    if errors:
        return errors, ("chk_fast_mcode: %s: FAIL - the deferred decimal (F65C816.sv) does not hold with this table, %d findings:"
                        % (name, len(errors)))
    n010 = sum(1 for v in lut.adder.values() for _, c in v if c == "010")
    return errors, ("chk_fast_mcode: %s: PASS - %d rows; %d adder rows (stateCtrl 010: %d, 100: %d) load A and the flags and end "
                    "their instruction; %d rows load X, %d Y, %d T, none behind the adder; the fetch row loads PC only (%d forms, "
                    "successor columns 0); the block memory holds the same %d rows (%d adder rows) and zeros elsewhere, step 1 of "
                    "%d opcodes (%d adder rows); SUCC_TAB, NA_TAB and ST1_TAB say what the rows say, and every row a row goes on "
                    "to is defined"
                    % (name, lut.rows, lut.count(), n010, lut.count() - n010, lut.n_x, lut.n_y, lut.n_t, len(forms),
                       rom.rows, rom.count(), st1.rows, st1.count()))


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    path = pathlib.Path(argv[0]) if argv else pathlib.Path(__file__).resolve().parent / "mcode.sv"
    errors, line = check(path, None if not argv else str(path))
    print(line)
    for e in errors[:60]:
        print("  " + e)
    if len(errors) > 60:
        print("  ... and %d more" % (len(errors) - 60))
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
