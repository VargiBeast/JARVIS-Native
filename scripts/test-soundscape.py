#!/usr/bin/env python3
"""Portable checks for the actual generated and packaged sound files."""
import sys
import math
import wave
from pathlib import Path

root=Path(sys.argv[1])
expected={"startup":5.10,"ambient":24.0,"click":.115,"navigate":.27,
          "send":.32,"complete":.7,"notice":.55,"warning":.53,"dismiss":.23}

def unpack(data):
    return [int.from_bytes(data[i:i+3],"little",signed=True)/8388608 for i in range(0,len(data),3)]

for name,duration in expected.items():
    candidates=list(root.rglob(name+".wav"))
    assert len(candidates)==1,(name,candidates)
    with wave.open(str(candidates[0]),"rb") as w:
        assert (w.getframerate(),w.getsampwidth(),w.getnchannels())==(48000,3,2), name
        assert w.getnframes()==round(duration*48000), name
        samples=unpack(w.readframes(w.getnframes()))
    peak=max(map(abs,samples))
    rms=math.sqrt(sum(v*v for v in samples)/len(samples))
    assert rms>.012,(name,"unexpectedly quiet",rms)
    assert 0.035<peak<.84,(name,peak)
    assert max(abs(a-b) for a,b in zip(samples[::2],samples[1::2]))>.0001,name
    if name=="ambient":
        # Consecutive sample boundary must not produce a loop click.
        assert max(abs(a-b) for a,b in zip(samples[:2],samples[-2:]))<.01
    else:
        assert max(map(abs,samples[:2]+samples[-2:]))<.001,(name,"hard boundary")
    if name=="startup":
        def peak_at(begin,end):
            return max(map(abs,samples[round(begin*96000):round(end*96000)]))
        assert peak_at(2.82,3.03)>1.5*peak_at(1.0,1.8),"Missing synchronized particle impact"
        # Low-pass check of the impact to catch a bright transient without body.
        low=0.; power=0.; count=0
        alpha=1-math.exp(-2*math.pi*150/48000)
        for v in samples[round(2.82*96000):round(3.15*96000):2]:
            low+=alpha*(v-low); power+=low*low; count+=1
        assert math.sqrt(power/count)>.10,"Missing bass energy"
    print(f"{name}: stereo 24-bit PCM, duration, headroom, RMS and boundaries verified")
