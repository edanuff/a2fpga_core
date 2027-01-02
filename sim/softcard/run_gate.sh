#!/bin/sh
# Gate-level Z80 SoftCard bench: the card and the real T80 core as
# GowinSynthesis builds them, under the same testbench as run.sh.
# Requires Verilator and a Gowin install (gw_sh); takes about two minutes.
#
# run.sh uses a stand-in Z80 because Verilator cannot read the T80's VHDL.
# This bench is the only check that the T80 itself, as synthesized, runs on
# the card. It exists because GowinSynthesis mis-wired the T80 as first
# imported (see hdl/softcard/t80/README). Run it after any change to
# hdl/softcard/ and after a Gowin upgrade.
#
#   GW_SH   path to gw_sh (default: the macOS GowinIDE.app, else gw_sh on PATH)
set -e
cd "$(dirname "$0")"
HERE="$(pwd)"
ROOT="$(cd ../.. && pwd)"
if [ -z "$GW_SH" ]; then
    case "$(uname -s)" in
        Darwin) GW_SH=/Applications/GowinIDE.app/Contents/Resources/Gowin_EDA/IDE/bin/gw_sh ;;
        *)      GW_SH="$(command -v gw_sh || echo /opt/gowin/IDE/bin/gw_sh)" ;;
    esac
fi
SIMLIB="$(dirname "$GW_SH")/../simlib/gw5a/prim_sim.v"
[ -x "$GW_SH" ] || { echo "gw_sh not found at $GW_SH"; exit 1; }
[ -f "$SIMLIB" ] || { echo "Gowin simulation library not found at $SIMLIB"; exit 1; }

W="$HERE/gate_build"
rm -rf "$W"
mkdir -p "$W"
{
    echo "set_device -name GW5AST-138B GW5AST-LV138PG484AC1/I0"
    echo "add_file $ROOT/hdl/bus/a2bus_if.sv"
    echo "add_file $ROOT/hdl/slots/slot_if.sv"
    echo "add_file $ROOT/hdl/softcard/z80_softcard.sv"
    echo "add_file $HERE/z80_softcard_gate.sv"
    for f in T80_Pack T80_MCode T80_ALU T80_Reg T80 T80s; do
        echo "add_file $ROOT/hdl/softcard/t80/$f.vhd"
    done
    echo "set_option -top_module z80_softcard_gate"
    echo "set_option -verilog_std sysv2017"
    echo "set_option -vhdl_std vhd2008"
    echo "set_option -output_base_name z80_softcard_gate"
    echo "run syn"
} > "$W/run.tcl"
(cd "$W" && "$GW_SH" run.tcl > syn.log 2>&1) || { tail -20 "$W/syn.log"; exit 1; }
NETLIST="$W/impl/gwsynthesis/z80_softcard_gate.vg"
[ -f "$NETLIST" ] || { tail -20 "$W/syn.log"; echo "no netlist"; exit 1; }

# GowinSynthesis has wired unrelated nets into the T80 where a VHDL input port
# had a default value (hdl/softcard/t80/README), and the testbench does not
# reach every such input. So check the netlist too: the only card signals the
# core may take are its clock enable, /WAIT, data in (with the interrupt-
# acknowledge select) and the two synchronized interrupt lines.
STRAY="$(awk '/^module T80(s)? \(/,/^endmodule/' "$NETLIST" | grep '^input' \
    | grep 'g_card\.' | grep -v 'z80_cen_r\|z80_wait_n_r\|z80_di_r\|z80_inta_w\|irq_sync_r\|nmi_sync_r' || true)"
if [ -n "$STRAY" ]; then
    echo "stray card nets enter the T80 in the synthesized netlist:"
    echo "$STRAY"
    echo "Z80 SOFTCARD RESULT: FAIL"
    exit 1
fi

# The carry cell comes from the installed library; the rest is gowin_cells.v.
{
    echo '`timescale 1ns/1ps'
    awk '/^module ALU /,/^endmodule/' "$SIMLIB"
} > "$W/gowin_alu.v"
grep -q "^endmodule" "$W/gowin_alu.v" || { echo "ALU model not found in $SIMLIB"; exit 1; }

verilator --binary --timing -DGATE -Wno-fatal -Wno-lint -Wno-TIMESCALEMOD -j 4 \
    --Mdir "$W/obj_dir" --top-module tb_z80_softcard -o tb_z80_softcard \
    ../../hdl/bus/a2bus_if.sv ../../hdl/slots/slot_if.sv \
    gowin_cells.v "$W/gowin_alu.v" "$NETLIST" tb_z80_softcard.sv > "$W/verilator.log" 2>&1 \
    || { grep -A4 "^%Error" "$W/verilator.log" | head -40; exit 1; }
"$W/obj_dir/tb_z80_softcard" | tee z80_softcard_gate_run.log
grep -q "Z80 SOFTCARD RESULT: PASS" z80_softcard_gate_run.log
