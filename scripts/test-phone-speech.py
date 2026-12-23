"""Check the actual macOS system TTS output is valid, audible SIP PCM."""
import array
import os
import sys
import tempfile
import wave
sys.path.insert(0,os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),"Remote"))
from sip_core import synthesize
if sys.platform!="darwin":
    print("Phone TTS requires macOS; skipped on this host.")
    sys.exit(0)
with tempfile.TemporaryDirectory() as folder:
    path=os.path.join(folder,"speech.wav")
    duration=synthesize("Hello, this is JARVIS. Phone audio test.",path)
    with wave.open(path,"rb") as f:
        assert (f.getnchannels(),f.getsampwidth(),f.getframerate())==(1,2,16000)
        samples=array.array("h"); samples.frombytes(f.readframes(f.getnframes()))
    assert duration>0.25 and len(samples)>4000 and max(abs(x) for x in samples)>50,"No audible PCM speech"
    print("macOS system speech generated audible 16 kHz mono WAV.")
