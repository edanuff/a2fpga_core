#!/usr/bin/env python3
"""Constants for hdl/sound/audio_out_dec.sv (the decimate-first audio filter).

Takes the poles of audio_out.v's low-pass at the a2p25 / Tang Nano tuning,
moves them from its 4.634 MHz channel rate to clk / DECIM, and prints the
parameters C_GAIN, C_A1..3, C_DC, with the analytic response of both filters.
Pure standard library. Run: python3 sim/audio_out/design_dec.py
"""
import cmath, math
def roots(c):  # c: monic-normalised poly coefficients highest first; Durand-Kerner
    n=len(c)-1; c=[x/c[0] for x in c]
    r=[(0.4+0.9j)**k for k in range(n)]
    for _ in range(2000):
        nr=[]
        for i,x in enumerate(r):
            p=sum(c[k]*x**(n-k) for k in range(n+1)); d=1
            for j,y in enumerate(r):
                if j!=i: d*=(x-y)
            nr.append(x-p/d)
        r=nr
    return r
def poly(rs):
    c=[1+0j]
    for r in rs:
        c=[a-b*r for a,b in zip(c+[0],[0]+c)]
    return [x.real for x in c]
def H(b,a,f,fs):
    z=cmath.exp(-2j*math.pi*f/fs)
    return sum(bk*z**k for k,bk in enumerate(b))/sum(ak*z**k for k,ak in enumerate(a))
FS_OLD=54e6/(54e6/(2*5594066)+1)/2   # ce rate / 2 channels
cy=[-6216759/2**21, 6143386/2**21, -2023767/2**21]
a_old=[1]+cy
b_old=[1,3/16,3/16,1/16]
print('old per-channel rate',FS_OLD)
p=roots(a_old); print('old poles',[(abs(x),cmath.phase(x)*FS_OLD/2/math.pi) for x in p])
g_old=abs(H(b_old,a_old,1e-3,FS_OLD)); print('old dc gain (before cx)',g_old)
for N in (125,):
    FS=54e6/N
    pn=[x**(FS_OLD/FS) for x in p]
    a_new=poly(pn)
    print('N',N,'fs',FS,'a_new',a_new,'|poles|',[abs(x) for x in pn])
    for bname,b in (('allpole',[1,0,0,0]),('1+z^-1',[1,1,0,0])):
        g=abs(H(b,a_new,1e-3,FS))
        print(bname)
        for f in (100,1000,2000,5000,8000,10000,12000,15000,18000,20000,24000,30000,50000,100000,200000):
            o=abs(H(b_old,a_old,f,FS_OLD))/g_old
            box=abs(math.sin(math.pi*f*N/54e6)/(N*math.sin(math.pi*f/54e6)))
            n=abs(H(b,a_new,f,FS))/g*box
            print(f'  {f:7d}  old {20*math.log10(o):8.2f}  new {20*math.log10(n):8.2f}  diff {20*math.log10(n/o):6.2f}')

# ---- parameters for audio_out_dec (constants x 2^20, state in 2^-11 output LSB) ----
N=125; FS=54e6/N; FRAC=11
a_new=poly([x**(FS_OLD/FS) for x in p])
G=4258969/2**40*g_old          # audio_out's DC gain: its cx, 40-bit product, y[35:20]
S=sum(a_new)                   # all-pole numerator for unity gain
print()
print('audio_out DC gain %.5f (%.2f dB)' % (G, 20*math.log10(G)))
print('C_GAIN', round(G*S/N*2**FRAC*2**14), '  (operand = sum << 8)')
print('C_A1  ', round(-a_new[1]*2**20))
print('C_A2  ', round(-a_new[2]*2**20))
print('C_A3  ', round(-a_new[3]*2**20))
fc=14.9                         # audio_out's DC blocker: 48 kHz, pole 1 - 2^-9 (with its 2^-10 zero term)
print('C_DC  ', -round(2*math.pi*fc/FS*2**20), '  (corner %.1f Hz)' % fc)
