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

def note(t, f, phase=0.):
    """A softly bowed, band-limited orchestral oscillator, not a square wave."""
    x = TAU*f*t+phase
    vibrato = .095*math.sin(TAU*5.1*t+phase)
    return (.63*math.sin(x+vibrato)+.22*math.sin(2*x+vibrato)
            +.105*math.sin(3*x+.5*vibrato)+.045*math.sin(4*x))

def horn(t, f):
    x = TAU*f*t
    return .61*math.sin(x)+.24*math.sin(2*x)+.1*math.sin(3*x)+.05*math.sin(5*x)

def boot(t, rng, previous):
    # Three-stage original score: ignition, ascent/impact, expansive resolution.
    # Low bass stays centered; harmonics make the impact audible on laptop speakers.
    onset=gate(t,0,2.82,.25,.06)
    swell=gate(t,.32,2.82,2.30,.065)
    power=gate(t,0,5.10,.12,.36)
    sub=power*(.105*math.sin(TAU*49*t)+.055*math.sin(TAU*98*t)+.035*math.sin(TAU*147*t))
    # Wide detuned string section, slow harmonic ascent, bright upper voices.
    left=right=0.
    for i,(f,g) in enumerate(((98,.052),(146.83,.055),(196,.046),(233.08,.043),(293.66,.038))):
        a=(.24+.76*swell)*onset*g
        left+=a*note(t,f*.9985,i*.73)
        right+=a*note(t,f*1.0015,i*1.17)
    climb=gate(t,1.05,2.82,1.65,.035)
    sweep=.11*climb*math.sin(TAU*(68*t+21*t*t+4*t*t*t))
    brass=climb*(.11*horn(t,98)+.072*horn(t,146.83)+.05*horn(t,196))
    ticks=sum(.033*bell(t,.18+i*.31,680+84*i,.075) for i in range(6))
    white=rng.uniform(-1,1); hf=white-previous
    # Filtered riser goes dark just before the explosion. No long harsh noise.
    riser=hf*.035*gate(t,.95,2.79,1.65,.04)
    d=t-BURST
    hit=wash=0.
    if d>=0:
        # Cinematic drum plus subharmonic body and a pitched brass strike.
        pitch=43*d+3.7*(1-math.exp(-d*15))
        hit=smooth(d/.006)*math.exp(-d/.31)*(.69*math.sin(TAU*pitch)
             +.25*math.sin(TAU*2*pitch)+.12*math.sin(TAU*3*pitch))
        hit+=gate(d,0,1.26,.012,.62)*(.13*horn(d,73.42)+.09*horn(d,146.83))
        wash=hf*.084*gate(d,0,1.68,.015,1.32)*math.exp(-d*1.75)
    # Rising particles: tiny resonant impacts spread across both channels.
    sparkle_l=sparkle_r=0.
    for i,(when,f) in enumerate(((2.84,523.25),(2.96,783.99),(3.09,1174.66),(3.22,1567.98),
                               (3.38,587.33),(3.56,880),(3.78,1174.66),(4.02,1760))):
        a=.045*bell(t,when,f,.23)
        echo=.015*bell(t,when+.13,f,.25)
        sparkle_l+=a*(.95 if i%2==0 else .34)+echo
        sparkle_r+=a*(.34 if i%2==0 else .95)+echo
    # Warm resolution: D-major add9 choir/strings, broad brass and glass melody.
    final=gate(t,3.02,5.10,.62,.40)
    chord=0.
    for i,(f,g) in enumerate(((73.42,.09),(110,.072),(146.83,.062),(185,.055),(220,.045),(293.66,.045),(329.63,.029))):
        chord+=g*horn(t,f)
        left+=final*g*.62*note(t,f*.998,i+.25)
        right+=final*g*.62*note(t,f*1.002,i+.85)
    melody=.085*bell(t,3.48,293.66,.38)+.066*bell(t,3.81,440,.32)+.06*bell(t,4.08,587.33,.30)
    mono=sub+brass+sweep+ticks+hit+.80*wash+riser+final*chord+melody
    envelope=smooth(t/.015)*smooth((BOOT_DURATION-t)/.16)
    return soft_limit((mono+left+sparkle_l+wash*.21)*envelope),soft_limit((mono+right+sparkle_r-wash*.21)*envelope),white

def ambient(t, rng, previous):
    # Music-like evolving analogue strings / glass motif: mathematically periodic,
    # all frequencies quantized to integer cycles for seamless playback.
    p=TAU*t/LOOP
    base=0.; left=0.; right=0.
    for i,(freq,gain) in enumerate(((55,.085),(82.4167,.045),(110,.05),(164.833,.044),
                                     (220,.035),(261.625,.025),(329.625,.025),(440,.013))):
        f=round(freq*LOOP)/LOOP
        amp=gain*(.64+.28*math.cos((i%3+1)*p+i*.8)+.08*math.sin(p*2+i))
        phase=TAU*f*t+i*.47+.27*math.sin(p*(i%2+1)+i)
        base+=amp*(.78*math.sin(phase)+.18*math.sin(2*phase)+.04*math.sin(3*phase))
        left+=amp*.43*math.sin(phase+.56*math.sin(p+i))
        right+=amp*.43*math.sin(phase-.56*math.sin(p+i))
    light=0.
    for i,f in enumerate((220,329.625,392,440,523.25,659.25)):
        a=max(0,math.cos(p*2-i*math.pi/3))**7
        phase=TAU*round(f*LOOP)/LOOP*t+i
        light+=.022*a*(math.sin(phase)+.15*math.sin(3*phase))
    return soft_limit(base+left+light),soft_limit(base+right+light),previous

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
