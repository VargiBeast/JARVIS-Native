# J.A.R.V.I.S. Native — Voice

## Continuous TTS

Fish responses are split into merged sentence chunks. While chunk *N* plays, chunk *N+1* is synthesized in parallel (prefetch pipeline). Playback uses an ordered queue so chunks play back-to-back without waiting for the next network round-trip after the first audio starts.

## Fish Audio model

Official free tier (Dec 2026 docs): **`s3-pro-free`**

- Replaces deprecated `s2.1-pro-free` (that id is now billed as paid `s2.1-pro` → HTTP 402 without credit).
- Paid production: `s3-pro`.
- Default in this app: `s3-pro-free`.
- Sent as the HTTP **`model`** header on `POST /v1/tts`.

Voice reference_id: `05b36da8574341d0803391491850db20`

### API key

Settings → VOICE → paste key → **Save to Keychain**  
Service `JARVIS-FISH-API-KEY` / account `JARVIS`  
Or: `export FISH_API_KEY=…` before `swift run`

Never commit the key.

## Microphone

- Permission: System Settings → Privacy & Security → **Microphone**
- Speech Recognition (Apple STT): enable for the app
- Hold the mic button; release or wait for silence (VAD) to stop
- Logs: `Mic recording started (…)`, `Mic captured N frames → … byte WAV`

### Manual check

1. `swift run`
2. Hold mic, speak clearly, release
3. Status should move Listening → Transcribing → Thinking
4. If error: read the `[Recording]` / `[STT]` / `[Microphone]` message in the status chip

## Kokoro fallback

Only used when configured as `fallbackTTS` (default). Not an automatic path to system speech.

```bash
python3 -m venv ~/.venv/jarvis-kokoro
source ~/.venv/jarvis-kokoro/bin/activate
pip install kokoro soundfile numpy
export KOKORO_PYTHON="$HOME/.venv/jarvis-kokoro/bin/python"
```

## Build / test

```bash
cd ~/JARVIS-Native
git pull origin main
swift build
swift test --filter VoiceTests
swift run
```
