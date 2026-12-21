# J.A.R.V.I.S. Native — Voice System

## Architecture

```
Microphone (AVAudioEngine, native format)
  → offline mono 16 kHz WAV
  → STT (Apple Speech default, optional MLX Whisper)
  → ApplicationCore.sendMessage → Ollama
  → TTS: Fish Audio S3 Pro (primary) → Kokoro (fallback) → AVSpeech (last resort)
  → AVAudioPlayer / AVSpeechSynthesizer
```

Auto-stop uses energy-based VAD (RMS threshold + configurable silence window). Hold-to-talk remains available.

## Selected Fish Audio voice

**Voice ID (reference_id):** `05b36da8574341d0803391491850db20`  
https://fish.audio/app/m/05b36da8574341d0803391491850db20/

This is the default `fishVoiceID`. Do not substitute another voice unless you change Settings or `FISH_VOICE_ID`.

## Configure Fish Audio

```bash
export FISH_API_KEY="your_fish_api_key"
export FISH_VOICE_ID="05b36da8574341d0803391491850db20"
cd ~/JARVIS-Native
swift run
```

If you start the app from Finder/Xcode without `FISH_API_KEY`, Fish Audio is skipped and the UI shows a clear `[Fish Audio]` message while Kokoro/System speak instead.

## Kokoro fallback

```bash
python3 -m venv ~/.venv/jarvis-kokoro
source ~/.venv/jarvis-kokoro/bin/activate
pip install kokoro soundfile numpy
export KOKORO_PYTHON="$HOME/.venv/jarvis-kokoro/bin/python"
export KOKORO_VOICE="bm_george"
```

## Permissions

System Settings → Privacy & Security:
1. Microphone — enable J.A.R.V.I.S.
2. Speech Recognition — enable for Apple STT

## Build & run

```bash
cd ~/JARVIS-Native
git pull origin main
export FISH_API_KEY="…"
swift build
swift test --filter VoiceTests
swift run
```
