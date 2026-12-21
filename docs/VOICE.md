# J.A.R.V.I.S. Voice System

## Architecture

```
Microphone (push-to-talk)
  → Speech recognition (MLX Whisper CLI, fallback Apple SFSpeech)
  → ApplicationCore.sendMessage (existing Ollama pipeline)
  → Response text in chat
  → TTS (Fish Audio S3 Pro → Kokoro local → System AVSpeech)
  → SpeechPlaybackService (cancellable, non-overlapping)
```

## Environment configuration (secrets never committed)

```bash
export FISH_API_KEY="sk-..."           # required for Fish Audio
export FISH_VOICE_ID="<32-char-id>"    # from https://fish.audio voice page URL
export FISH_MODEL="s3-pro"             # optional, default s3-pro
export FISH_BASE_URL="https://api.fish.audio"
export JARVIS_AUTO_SPEAK="true"
export JARVIS_SPEECH_RATE="1.0"
export KOKORO_PYTHON="$HOME/.venvs/kokoro/bin/python"
export KOKORO_VOICE="bm_george"        # British male-style when available
export MLX_WHISPER_CMD="mlx_whisper"
```

Launch the app from a shell where these variables are set (or Xcode scheme environment).

### Choosing a Fish Audio voice (JARVIS personality)

1. Open [fish.audio](https://fish.audio) Voice Library.
2. Prefer a **male**, **British / RP**, medium-low, composed narrator.
3. Copy the model id from the URL (`/m/<id>`).
4. Set `FISH_VOICE_ID` or paste it in **Settings → Voice**.

Do not invent voice IDs.

## Fish Audio API (verified Dec 2026)

- Endpoint: `POST https://api.fish.audio/v1/tts`
- Header: `Authorization: Bearer $FISH_API_KEY`
- Header: `model: s3-pro` (or `s3-pro-free`)
- JSON body: `text`, optional `reference_id`, `format` (`mp3`/`pcm`/`wav`/`opus`), `latency` (`balanced`/`low`/`normal`)
- Streaming: HTTP response body streams audio bytes; WebSocket `wss://api.fish.audio/v1/tts/live` exists for token-level streaming (future enhancement).

Implementation uses sentence-chunked HTTP synthesis so speech can start before an entire long answer is voiced.

## MLX Whisper (local STT)

```bash
python3 -m venv ~/.venvs/mlx-whisper
source ~/.venvs/mlx-whisper/bin/activate
pip install mlx-whisper
# ensure mlx_whisper is on PATH or set MLX_WHISPER_CMD
```

If MLX Whisper is missing, recognition automatically falls back to **Apple on-device Speech**.

## Kokoro (local TTS fallback)

```bash
python3 -m venv ~/.venvs/kokoro
source ~/.venvs/kokoro/bin/activate
pip install "kokoro>=0.9.4" soundfile
export KOKORO_PYTHON="$HOME/.venvs/kokoro/bin/python"
export KOKORO_VOICE="bm_george"
```

If both Fish and Kokoro fail, J.A.R.V.I.S. uses **AVSpeechSynthesizer** (en-GB when available).

## Microphone permission

macOS will prompt on first push-to-talk. If denied:

**System Settings → Privacy & Security → Microphone → enable J.A.R.V.I.S.**

## UI

- Hold the **mic** button in the input bar to talk; release to transcribe and send.
- Status chip shows Listening / Transcribing / Speaking.
- **Stop** cancels playback immediately.
- Settings → Voice configures engines and voice id.

## Tests

```bash
swift test --filter VoiceTests
swift test --filter JARVISCoreTests
```

## Known limitations

- Fish Audio WebSocket msgpack streaming is not yet wired; sentence-chunked HTTP is used instead.
- MLX Whisper runs as an external process (not in-process MLX Swift) to keep Package.swift light.
- Kokoro quality depends on local install; British male voice availability varies by package voice set.
- Real microphone / Fish API / TCC prompts must be verified on your Mac.
