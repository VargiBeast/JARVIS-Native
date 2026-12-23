#!/usr/bin/env python3
"""Generate cinematic soundscape for JARVIS Native.
Startup is synced to orb explosion at 2.82s with big orchestral bass impact.
All sounds are clear, stereo, ear-friendly.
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

def soft_limit(x):
    return math.tanh(x * 1.15) * 0.82

def generate_stereo(duration, synth):
    n = round(duration * RATE)
    left = [0.0] * n
    right = [0.0] * n
    rng = random.Random(0xA710)
    for i in range(n):
        t = i / RATE
        l, r = synth(t, duration, rng)
        left[i] = soft_limit(l)
        right[i] = soft_limit(r)
    return left, right

def write_wav(path, left, right, bits=24):
    n = len(left)
    with wave.open(str(path), "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(3 if bits == 24 else 2)
        w.setframerate(RATE)
        frames = bytearray(n * (6 if bits == 24 else 4))
        scale = 8388607 if bits == 24 else 32767
        width = 3 if bits == 24 else 2
        offset = 0
        pack = frames  # local alias keeps the hot loop tight
        for a, b in zip(left, right):
            for s in (a, b):
                val = round(max(-1.0, min(1.0, s)) * scale)
                pack[offset:offset + width] = int(val).to_bytes(width, "little", signed=True)
                offset += width
        w.writeframes(frames)

def startup_synth(t, duration, rng):
    # Build-up: rising tension pads + filtered noise
    build = max(0.0, min(1.0, (t - 0.2) / 2.6))
    # Orchestral string pad (multiple harmonics, slight detune)
    pad = (0.07 * math.sin(TAU * 196 * t) +
           0.05 * math.sin(TAU * 294 * t * 1.002) +
           0.04 * math.sin(TAU * 392 * t * 0.998) +
           0.03 * math.sin(TAU * 587 * t)) * build * build
    # Subtle rising high
    rise = 0.04 * math.sin(TAU * (440 + 80 * build) * t) * build
    # Noise bed
    noise = (rng.random() * 2 - 1) * 0.025 * build * (0.5 + 0.5 * math.sin(TAU * 0.4 * t))
    # Stereo movement
    pan = 0.12 * math.sin(TAU * 0.25 * t)
    base_l = pad + rise + noise + pan * 0.05
    base_r = pad + rise + noise - pan * 0.05

    # Big impact at orb explosion
    impact_l = impact_r = 0.0
    if BURST <= t < BURST + 1.2:
        d = t - BURST
        env = math.exp(-d * 2.8)
        # Deep sub bass
        sub = 0.62 * math.sin(TAU * 42 * d) * env
        # Low mid body
        body = 0.28 * math.sin(TAU * 85 * d) * math.exp(-d * 3.5)
        # Orchestral hit (brass-like)
        hit = (0.18 * math.sin(TAU * 130 * d) +
               0.12 * math.sin(TAU * 195 * d) +
               0.08 * math.sin(TAU * 260 * d)) * math.exp(-d * 4.2)
        # Explosion noise
        nse = (rng.random() * 2 - 1) * 0.38 * math.exp(-d * 7.5)
        # Stereo widen on impact
        widen = 0.15 * math.sin(TAU * 8 * d)
        impact = sub + body + hit + nse
        impact_l = impact + widen
        impact_r = impact - widen

    # Tail fade
    fade = 1.0 if t < 4.4 else max(0.0, (duration - t) / 0.7)
    return (base_l + impact_l) * fade, (base_r + impact_r) * fade

def ambient_synth(t, duration, rng):
    # Evolving soft pads, seamless loop
    # Slow evolving chords
    c1 = 0.06 * math.sin(TAU * 110 * t) * (0.6 + 0.4 * math.sin(TAU * 0.08 * t))
    c2 = 0.05 * math.sin(TAU * 165 * t * 1.001) * (0.7 + 0.3 * math.sin(TAU * 0.05 * t + 1))
    c3 = 0.04 * math.sin(TAU * 220 * t * 0.999)
    # Soft bass
    bass = 0.08 * math.sin(TAU * 55 * t) * (0.5 + 0.5 * math.sin(TAU * 0.03 * t))
    # Subtle stereo shimmer
    shimmer = 0.015 * math.sin(TAU * 880 * t) * math.sin(TAU * 0.2 * t)
    pan = 0.08 * math.sin(TAU * 0.15 * t)
    l = c1 + c2 + c3 + bass + shimmer + pan
    r = c1 + c2 + c3 + bass + shimmer - pan
    # Soft loop crossfade at ends
    edge = min(t / 0.8, (duration - t) / 0.8, 1.0)
    return l * edge, r * edge

def cue_synth(name, t, duration, rng):
    # Packaging checks require near-silent cue boundaries. Apply the attack
    # and release that were previously computed and then left unused.
    release = max(0.0, min(1.0, (duration - t) / min(0.06, duration * 0.4)))
    attack = min(1.0, t / 0.008)
    if name == "click":
        mono = (0.28 * math.sin(TAU * 820 * t) + 0.12 * math.sin(TAU * 1230 * t)) * math.exp(-t * 42)
    elif name == "navigate":
        mono = 0.26 * math.sin(TAU * 392 * t) * math.exp(-t * 12) + 0.18 * math.sin(TAU * 587 * (t - 0.06)) * math.exp(-(t - 0.06) * 10) if t > 0.06 else 0.26 * math.sin(TAU * 392 * t) * math.exp(-t * 12)
    elif name == "send":
        mono = 0.22 * math.sin(TAU * 440 * t) * math.exp(-t * 9) + 0.16 * math.sin(TAU * 660 * t) * math.exp(-t * 8)
    elif name == "complete":
        mono = (0.18 * math.sin(TAU * 392 * t) * math.exp(-t * 6) +
                0.16 * math.sin(TAU * 587 * (t - 0.08)) * math.exp(-(t - 0.08) * 5) +
                0.14 * math.sin(TAU * 784 * (t - 0.16)) * math.exp(-(t - 0.16) * 4.5))
    elif name == "notice":
        mono = 0.24 * math.sin(TAU * 523 * t) * math.exp(-t * 7) + 0.12 * math.sin(TAU * 784 * (t - 0.1)) * math.exp(-(t - 0.1) * 6)
    elif name == "warning":
        mono = 0.22 * math.sin(TAU * 247 * t) * math.exp(-t * 8) + 0.18 * math.sin(TAU * 196 * (t - 0.12)) * math.exp(-(t - 0.12) * 7)
    else:  # dismiss
        mono = 0.2 * math.sin(TAU * 349 * t) * math.exp(-t * 14) + 0.1 * math.sin(TAU * 262 * (t - 0.05)) * math.exp(-(t - 0.05) * 12)
    mono *= 1.15 * attack * release
    stereo = 0.08 * mono * math.sin(TAU * 3 * t)
    return mono + stereo, mono - stereo

def render_all(output: Path):
    output.mkdir(parents=True, exist_ok=True)
    # Startup
    print("Generating startup...", flush=True)
    l, r = generate_stereo(BOOT_DURATION, startup_synth)
    write_wav(output / "startup.wav", l, r, bits=24)
    # Ambient
    print("Generating ambient...", flush=True)
    l, r = generate_stereo(LOOP, ambient_synth)
    write_wav(output / "ambient.wav", l, r, bits=24)
    # Cues
    for name, dur in CUES.items():
        print(f"Generating {name}...", flush=True)
        l, r = generate_stereo(dur, lambda t, d, rng: cue_synth(name, t, d, rng))
        write_wav(output / f"{name}.wav", l, r, bits=24)
    expected = ["startup", "ambient", *CUES]
    missing = [name for name in expected if not (output / f"{name}.wav").is_file()]
    if missing:
        raise SystemExit("Sound pack incomplete: " + ", ".join(missing))
    print("Done.", flush=True)

if __name__ == "__main__":
    out = Path(sys.argv[1] if len(sys.argv) > 1 else "Sources/JARVIS/Resources/Soundscape")
    render_all(out)
