# Self-made lo-fi / chill beat (numpy synth) -> no licence needed. music.py out.wav seconds bpm [energy]
import sys, numpy as np, wave
out, secs, bpm = sys.argv[1], float(sys.argv[2]), float(sys.argv[3]); energy = float(sys.argv[4]) if len(sys.argv) > 4 else 1.0
SR=44100; N=int(SR*secs); L=np.zeros(N); R=np.zeros(N); rng=np.random.default_rng(7)
beat=60/bpm; bar=4*beat
def add(sig, start, pan=0.0, g=1.0):
    i=int(start*SR); 
    if i>=N: return
    s=sig[:N-i]*g; L[i:i+len(s)]+=s*(1-pan)/1.0; R[i:i+len(s)]+=s*(1+pan)/1.0
def env(n, a=0.005, d=0.3):
    t=np.arange(n)/SR; e=np.minimum(1,t/a)*np.exp(-t/d); return e
def keys(freqs, length):
    n=int(length*SR); t=np.arange(n)/SR; s=np.zeros(n)
    for f in freqs:
        s+= (np.sin(2*np.pi*f*t) + 0.35*np.sin(2*np.pi*2*f*t)*np.exp(-t*3) + 0.12*np.sin(2*np.pi*3*f*t)*np.exp(-t*6))
    trem=1+0.12*np.sin(2*np.pi*5*t)
    return s*trem*env(n,0.01,1.6)/len(freqs)
def kick():
    n=int(0.45*SR); t=np.arange(n)/SR; f=48+90*np.exp(-t*28); ph=2*np.pi*np.cumsum(f)/SR
    return np.sin(ph)*np.exp(-t*7)*1.1
def snare():
    n=int(0.3*SR); t=np.arange(n)/SR; nz=rng.standard_normal(n)
    nz=np.convolve(nz,[1,-0.6],'same'); return (0.55*nz*np.exp(-t*16)+0.35*np.sin(2*np.pi*190*t)*np.exp(-t*25))*0.6
def hat(open_=False):
    n=int((0.18 if open_ else 0.05)*SR); t=np.arange(n)/SR; nz=rng.standard_normal(n); nz=np.diff(np.concatenate([[0],nz]))
    return nz*np.exp(-t*(18 if open_ else 70))*0.18
def bass(f, length):
    n=int(length*SR); t=np.arange(n)/SR; return (np.sin(2*np.pi*f*t)+0.2*np.sin(2*np.pi*2*f*t))*env(n,0.01,0.6)*0.55
mid=lambda m:440*2**((m-69)/12)
prog=[([57,60,64,67],45),([53,57,60,64],41),([48,52,55,59],48),([55,59,62,65],43)]   # Am7 Fmaj7 Cmaj7 G7
nb=int(np.ceil(secs/bar))+1; sw=beat*0.08
for b in range(nb):
    t=b*bar; ch,bn=prog[b%4]
    add(keys([mid(m) for m in ch], bar*1.05), t, 0.0, 0.42)
    add(keys([mid(ch[-1]+12)], beat*0.9), t+2.5*beat+sw, 0.3, 0.16)
    add(bass(mid(bn), beat*1.5), t); add(bass(mid(bn), beat*0.9), t+2.5*beat+sw); add(bass(mid(bn+7), beat*0.9), t+3.5*beat+sw)
    if b==0 and energy<1.2: continue   # intro: keys + bass only
    add(kick(), t); add(kick(), t+2.5*beat+sw, 0, 0.8); add(kick(), t+2*beat if energy>1.1 else t+2.75*beat+sw, 0, 0.7)
    add(snare(), t+beat, 0.1); add(snare(), t+3*beat, 0.1)
    for h in range(8):
        add(hat(h==7), t+h*beat/2+(sw if h%2 else 0), -0.25, 1.0 if h%2==0 else 0.6)
vin=rng.standard_normal(N)*0.004; L+=vin; R+=vin
fade=np.ones(N); fl=int(1.5*SR); fade[-fl:]=np.linspace(1,0,fl); fi=int(0.3*SR); fade[:fi]=np.linspace(0,1,fi)
st=np.stack([L,R],1)*fade[:,None]; st=st/np.max(np.abs(st))*0.89
with wave.open(out,'wb') as w:
    w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR); w.writeframes((st*32767).astype(np.int16).tobytes())
print('ok', out)
