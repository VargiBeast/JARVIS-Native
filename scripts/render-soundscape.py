#!/usr/bin/env python3
"""Original JARVIS audio score, rendered offline as 48 kHz stereo 24-bit PCM.
No recordings, external assets, proprietary melodies, or runtime dependencies.
The boot timeline mirrors LaunchSequence / LaunchParticleBurst / CommandCore.
"""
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

def boot(t, rng, previous):
    # Power-on: slowly widening warm harmonic field and orbital scan.
    rise=gate(t,0,5.1,.40,.46)
    breath=.75+.25*math.sin(TAU*.35*t)
    body=rise*breath*(.115*math.sin(TAU*55*t)+.075*math.sin(TAU*82.5*t)
                      +.052*math.sin(TAU*110*t))
    sweep=gate(t,1.70,2.86,.97,.08)
    body+=.11*sweep*math.sin(TAU*(86*t+27*t*t))
    # Status lines: six understated metallic ticks, time-aligned to reveal.
    ticks=sum(.024*bell(t,.18+i*.31,560+55*i,.065) for i in range(6))
    # The particle explosion exactly at 2.82 seconds. Sub-bass, chest impact,
    # and a controlled stereo metallic wash, rather than a loud white-noise pop.
    d=t-BURST
    hit=0.
    if d>=0:
        hit=smooth(d/.009)*math.exp(-d/0.42)*(.56*math.sin(TAU*(47*d+1.7*(1-math.exp(-d*12))))
                  +.14*math.sin(TAU*(94*d+2*(1-math.exp(-d*12)))))
    white=rng.uniform(-1,1)
    hp=white-previous
    impact_noise=hp*gate(t,BURST,4.55,.016,1.46)*.045*math.exp(-max(0,d)*1.7)
    # Resolving orb: spaced, original airy tones and stereo echoes.
    chime=0.; spread=0.
    for i,(when,f) in enumerate(((2.845,440),(3.04,659.25),(3.31,987.77),(3.76,329.63),(4.03,493.88),(4.25,659.25))):
        a=.046*bell(t,when,f,.32)
        chime+=a
        spread+=((-1)**i)*a*.40+.012*bell(t,when+.095,f,.24)
    final=gate(t,3.62,5.10,.42,.40)*(.094*math.sin(TAU*110*t)+.054*math.sin(TAU*164.8*t)+.027*math.sin(TAU*246.94*t))
    envelope=smooth(t/.020)*smooth((BOOT_DURATION-t)/.12)
    mono=(body+ticks+hit+impact_noise+chime+final)*envelope
    side=(spread+.025*rise*math.sin(TAU*110.5*t)+impact_noise*.5)*envelope
    return soft_limit(mono+side),soft_limit(mono-side),white

def ambient(t, rng, previous):
    # All frequencies and LFOs are integer cycles per 24-second loop.
    # Periodic phases make the last-to-first sample a natural continuation.
    p=TAU*t/LOOP
    base=0.; side=0.
    for i,(freq,gain) in enumerate(((55,.115),(82.406,.07),(110,.055),(164.814,.045),(246.942,.023),(329.628,.012))):
        f=round(freq*LOOP)/LOOP
        amp=gain*(.60+.30*math.cos((i%3+1)*p+i*.7)+.10*math.sin(p*2+i))
        phase=TAU*f*t+i*.41+.19*math.sin(p*(i%2+1)+i)
        base+=amp*math.sin(phase)
        side+=amp*.35*math.sin(phase+(-1)**i*.72)
    # Soft, slow moving arpeggiated light; no drums or continuous sharp transients.
    light=0.
    for i,f in enumerate((220,329.625,246.958,440)):
        a=max(0,math.cos(p*2-i*math.pi/2))**5
        light+=.013*a*math.sin(TAU*round(f*LOOP)/LOOP*t+i)
    return soft_limit(base+side+light),soft_limit(base-side+light),previous

def cue(name,t,duration):
    end=smooth((duration-t)/min(.06,duration*.42))
    attack=smooth(t/.007)
    if name=="click":
        # A soft, short detent with no raw square waves.
        mono=(.28*math.sin(TAU*790*t)+.12*math.sin(TAU*1317*t)+.10*math.sin(TAU*185*t))*math.exp(-t*39)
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
    stereo=.06*mono*math.sin(TAU*2.5*t)
    return soft_limit((mono+stereo)*attack*end),soft_limit((mono-stereo)*attack*end)

def render(output, name, seconds):
    rng=random.Random(0xA710)
    prev=0.; peak=0.
    with wave.open(str(output/(name+".wav")), "wb") as w:
        w.setparams((2,3,RATE,0,"NONE","not compressed"))
        for offset in range(0,round(seconds*RATE),4096):
            block=bytearray()
            for sample in range(offset,min(offset+4096,round(seconds*RATE))):
                t=sample/RATE
                if name=="startup": l,r,prev=boot(t,rng,prev)
                elif name=="ambient": l,r,prev=ambient(t,rng,prev)
                else: l,r=cue(name,t,seconds)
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
    for name,duration in {"startup":BOOT_DURATION,"ambient":LOOP,**CUES}.items():
        render(output,name,duration)
