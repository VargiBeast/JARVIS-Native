#!/bin/bash
# Explicit one-time installation; runtime synthesis is offline.
set -euo pipefail
[[ "$(uname -s)" == Darwin ]] || { echo "macOS required" >&2; exit 1; }
command -v brew >/dev/null || { echo "Install Homebrew first, or provision Python 3.12 and espeak-ng yourself." >&2; exit 1; }
# Prefer an interpreter that is already on the machine. Intel Homebrew no longer
# ships a Python bottle, and a source build can exceed the job timeout.
python=""
for candidate in \
  "$(brew --prefix python@3.12 2>/dev/null)/bin/python3.12" \
  /Library/Frameworks/Python.framework/Versions/3.12/bin/python3.12 \
  "$(command -v python3.12 || true)"; do
  if [[ -n "$candidate" && -x "$candidate" ]]; then python="$candidate"; break; fi
done
if [[ -z "$python" ]]; then
  brew install python@3.12 || true
  python="$(brew --prefix python@3.12)/bin/python3.12"
fi
[[ -x "$python" ]] || { echo "Python 3.12 was not installed." >&2; exit 1; }
if ! command -v espeak-ng >/dev/null; then
  brew install espeak-ng || true
fi
command -v espeak-ng >/dev/null || { echo "espeak-ng was not installed." >&2; exit 1; }
venv="${JARVIS_KOKORO_VENV:-$HOME/.venv/jarvis-kokoro}"
"$python" -m venv "$venv"
# Kokoro/Misaki's dependency still imports torch.jit.script, removed in torch 2.16.
# PyPI's last macOS Intel wheel is torch 2.2.2. Apple Silicon can use the newer builds.
if [[ "$(uname -m)" == "x86_64" ]]; then
  "$venv/bin/python" -m pip install 'torch==2.2.2' 'transformers>=4.48,<5' 'kokoro==0.9.4' 'soundfile>=0.12,<1' 'numpy>=1.26,<2' 'misaki[en]>=0.9,<1'
else
  "$venv/bin/python" -m pip install 'torch>=2.6,<2.16' 'kokoro==0.9.4' 'soundfile>=0.12,<1' 'numpy>=1.26,<3' 'misaki[en]>=0.9,<1'
fi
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
