#!/bin/bash
# Explicit one-time installation; runtime synthesis is offline.
set -euo pipefail
[[ "$(uname -s)" == Darwin ]] || { echo "macOS required" >&2; exit 1; }
command -v brew >/dev/null || { echo "Install Homebrew first, or provision Python 3.12 and espeak-ng yourself." >&2; exit 1; }
# Homebrew can build the formula and still exit 1 when python3.12 is already
# linked from python.org. The keg binary is enough for the virtualenv below.
brew install python@3.12 espeak-ng || true
python="$(brew --prefix python@3.12)/bin/python3.12"
[[ -x "$python" ]] || { echo "python@3.12 was not installed." >&2; exit 1; }
command -v espeak-ng >/dev/null || { echo "espeak-ng was not installed." >&2; exit 1; }
venv="${JARVIS_KOKORO_VENV:-$HOME/.venv/jarvis-kokoro}"
"$python" -m venv "$venv"
# Kokoro/Misaki's dependency still imports torch.jit.script, removed in torch 2.16.
"$venv/bin/python" -m pip install 'torch>=2.6,<2.16' 'kokoro==0.9.4' 'soundfile>=0.12,<1' 'numpy>=1.26,<3' 'misaki[en]>=0.9,<1'
# Explicitly fetch/cache assets on setup; repeat synthesis offline as a smoke check.
for offline in 0 1; do
HF_HUB_OFFLINE="$offline" TRANSFORMERS_OFFLINE="$offline" "$venv/bin/python" - <<'PY'
import io, wave
import numpy as np
import soundfile as sf
from kokoro import KPipeline
pipeline = KPipeline(lang_code="b")
audio = np.concatenate([np.asarray(a, dtype=np.float32) for _, _, a in pipeline("JARVIS local speech is ready.", voice="bm_george") if a is not None])
assert audio.size > 2400 and np.max(np.abs(audio)) > 0.001
f = io.BytesIO()
sf.write(f, audio, 24000, format="WAV", subtype="PCM_16")
with wave.open(io.BytesIO(f.getvalue()), "rb") as w:
    assert w.getframerate() == 24000 and w.getsampwidth() == 2 and w.getnframes() > 2400
print("Kokoro non-silent PCM synthesis passed", len(audio), "samples")
PY
done
printf 'Kokoro ready at %s/bin/python. Select Test local Kokoro in JARVIS Settings to check real playback.\n' "$venv"
