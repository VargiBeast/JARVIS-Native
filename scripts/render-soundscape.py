#!/usr/bin/env python3
"""Install original mastered music and render existing feedback effects.
Music masters are checked-in lossless stereo PCM; output uses 24-bit WAV.
"""
import gzip
import io
import math
import random
import sys
import wave
from pathlib import Path

RATE = 48000
TAU = 2 * math.pi
BOOT_DURATION = 5.10
BURST = 2.82
LOOP = 24.0
CUES = {"click": .115, "navigate": .27, "send": .32, "complete": .7,
        "notice": .55, "warning": .53, "dismiss": .23}

def smooth(x):
    x = max(0., min(1., x))
    return x*x*(3-2*x)

def gate(t, start, end, attack, release):
    return smooth((t-start)/attack)*smooth((end-t)/release)

def bell(t, start, f, decay=.32):
    d=t-start
    if d < 0 or d > decay*7: return 0.
    return smooth(d/.012)*math.exp(-d/decay)*(math.sin(TAU*f*d)+.21*math.sin(TAU*f*2.01*d)+.08*math.sin(TAU*f*3.005*d))

def soft_limit(x):
    # Rounded saturation instead of hard digital clipping.
    return math.tanh(x*1.23)*.83

def install_master(output, name, seconds):
    source = Path(__file__).resolve().parents[1] / "AudioMasters" / (name + ".wav.gz")
    with wave.open(io.BytesIO(gzip.decompress(source.read_bytes())), "rb") as audio:
        assert (audio.getnchannels(), audio.getsampwidth(), audio.getframerate(), audio.getnframes()) == (2, 2, RATE, round(seconds * RATE)), name
        with wave.open(str(output / (name + ".wav")), "wb") as w:
            w.setparams((2, 3, RATE, 0, "NONE", "not compressed"))
            while raw := audio.readframes(4096):
                # Exact PCM16-to-PCM24 expansion; no additional quantization.
                data = bytearray(len(raw) // 2 * 3)
                data[1::3] = raw[0::2]
                data[2::3] = raw[1::2]
                w.writeframesraw(data)
    print(f"{name}: installed lossless mastered soundtrack ({seconds:.2f}s)", flush=True)

def cue(name,t,duration):
    end=smooth((duration-t)/min(.06,duration*.42))
    attack=smooth(t/.007)
    if name=="click":
        # A soft, short detent with no raw square waves.
        mono=(.22*math.sin(TAU*790*t)+.13*math.sin(TAU*1317*t)+.21*math.sin(TAU*220*t))*math.exp(-t*34)
    elif name=="navigate":
        mono=.24*bell(t,0,392,.065)+.18*bell(t,.066,587.33,.085)
    elif name=="send":
        mono=.19*bell(t,0,440,.085)+.21*bell(t,.075,659.25,.10)
    elif name=="complete":
        mono=.17*bell(t,0,392,.15)+.17*bell(t,.09,587.33,.17)+.19*bell(t,.18,783.99,.19)
    elif name=="notice":
        mono=.23*bell(t,0,493.88,.135)+.13*bell(t,.12,739.99,.145)
    elif name=="warning":
        mono=.21*bell(t,0,261.63,.13)+.20*bell(t,.15,207.65,.13)
    else:
        mono=.22*bell(t,0,440,.075)+.13*bell(t,.07,293.66,.065)
    # A restrained tactile low-mid transient and wide, filtered tail.
    mono+=.055*math.sin(TAU*130*t)*math.exp(-t*19)
    mono*=1.24
    stereo=.11*mono*math.sin(TAU*2.5*t)
    return soft_limit((mono+stereo)*attack*end),soft_limit((mono-stereo)*attack*end)

def render(output, name, seconds):
    rng=random.Random(0xA710)
    peak=0.
    with wave.open(str(output/(name+".wav")), "wb") as w:
        w.setparams((2,3,RATE,0,"NONE","not compressed"))
        for offset in range(0,round(seconds*RATE),4096):
            block=bytearray()
            for sample in range(offset,min(offset+4096,round(seconds*RATE))):
                t=sample/RATE
                l,r=cue(name,t,seconds)
                peak=max(peak,abs(l),abs(r))
                for s in (l,r):
                    # Triangular one-LSB dither at 24-bit precision.
                    n=round(s*8388607+rng.random()-rng.random())
                    block.extend(n.to_bytes(3,"little",signed=True))
            w.writeframesraw(block)
    print(f"{name}: {seconds:.2f}s, peak {20*math.log10(max(peak,1e-8)):.1f} dBFS",flush=True)

if __name__=="__main__":
    output=Path(sys.argv[1] if len(sys.argv)>1 else "Sources/JARVIS/Resources/Soundscape")
    output.mkdir(parents=True,exist_ok=True)
    install_master(output,"startup",BOOT_DURATION)
    install_master(output,"ambient",LOOP)
    for name,duration in CUES.items():
        render(output,name,duration)
