#!/usr/bin/env python3
"""dp_diag_watch.py — log the a2p25 A2_INSTR_DP_DIAG counters over telnet.

  python3 tools/dp_diag_watch.py <card-ip> [hours, default 24] [poll seconds, default 30] >> watch.log

Needs a core built with A2_INSTR_DP_DIAG = 1 (boards/a2p25/hdl/a2p25_profile.vh;
see boards/a2p25/docs/DP_DIAG_COUNTERS.md).  Polls every 30 s and prints a
BASELINE line, then one CHANGE line per poll in which a counter moved.
Telnet safety: sends ':' alone to enter line mode and only 'spireg' reads.
"""
import socket,time,re,sys
if len(sys.argv)<2: print(__doc__); sys.exit(2)
HOST=sys.argv[1]; HOURS=float(sys.argv[2]) if len(sys.argv)>2 else 24
PERIOD=float(sys.argv[3]) if len(sys.argv)>3 else 30
REGS=[0x3C,0x3D,0x3E,0x3F,0x20,0x22,0x1C,0x79,0x7C,0x7D,0x21]
NAMES={0x3C:"symerr0",0x3D:"symerr1",0x3E:"est/status",0x3F:"underrun",0x20:"late_lines",0x21:"ev_flags",0x7C:"ev_disp",0x7D:"ev_held",0x22:"locks/phy",0x1C:"dpcd202",0x79:"timer"}
def read():
    s=socket.create_connection((HOST,23),timeout=5); s.settimeout(0.3)
    def rd(t):
        end=time.time()+t; b=b""
        while time.time()<end:
            try:
                d=s.recv(4096)
                if not d: break
                b+=d
            except socket.timeout: pass
        return b
    try:
        rd(0.8); s.sendall(b":"); r=rd(0.8)
        if not r.rstrip(b"\x00").endswith(b": "): return None
        v={}
        for a in REGS:
            s.sendall(b"spireg 0x%02X\r"%a); r=rd(0.6).decode(errors="replace")
            m=re.search(r"reg\[0x%02X\] -> 0x([0-9A-Fa-f]+)"%a,r)
            if not m: break
            v[a]=int(m.group(1),16) & 0xFF
        s.sendall(b"\x1b"); rd(0.2)
        return v if len(v)==len(REGS) else None
    finally: s.close()
prev=None; fails=0; end=time.time()+HOURS*3600
while time.time()<end:
    try: v=read()
    except Exception: v=None
    ts=time.strftime("%H:%M:%S")
    if v is None:
        fails+=1
        if fails==4: prev=None; print(ts,"CARD NOT ANSWERING (4 polls)",flush=True)
    else:
        if fails>=4: print(ts,"card answering again",flush=True)
        fails=0
        if prev is None: print(ts,"BASELINE "+" ".join("%s=%02X"%(NAMES[a],v[a]) for a in REGS),flush=True)
        else:
            d=[ "%s %02X->%02X"%(NAMES[a],prev[a],v[a]) for a in REGS if v[a]!=prev[a]]
            if d:
                ev=""
                if v[0x20]!=prev[0x20]:
                    f=v[0x21]; disp=v[0x7C]|((f&1)<<8); held=v[0x7D]|(((f>>1)&1)<<8)
                    ev=" | last late line: display=%d held=%s fetch_running=%d first_line_of_frame=%d"%(disp,"none" if held==511 else held,(f>>2)&1,0 if (f>>3)&1 else 1)
                d=[x for x in d if not x.startswith("ev_")]
                if d: print(ts,"CHANGE "+", ".join(d)+ev,flush=True)
        prev=v
    time.sleep(PERIOD)
