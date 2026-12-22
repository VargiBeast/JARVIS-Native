# Voice setup and boundaries

Launch the development app bundle described in [BUILD](../BUILD.md). Click the voice-reactive orb or use the microphone in the composer, speak and finish (silence detection can also end capture). The first use requests microphone access. A denied permission can be changed in macOS Privacy & Security.

## Recognition

Whisper CLI defaults to /opt/homebrew/bin/whisper-cli, ~/.local/share/whisper/ggml-small.bin and language auto for new configurations. Existing explicit language preferences are preserved. For another language set WHISPER_LANG, for example en. WHISPER_CLI and WHISPER_MODEL override paths. Use JARVIS_STT=apple for Apple Speech or select a recognizer in Settings. Apple Speech requires authorization and an available on-device locale. Whisper and Apple can fall back to one another. MLX Whisper is optional, uses MLX_WHISPER_CMD and needs cached weights. Set JARVIS_SILENCE_MS and JARVIS_MAX_RECORD_MS for voice activity timing. Environment variables must be present in the launched process. Finder does not inherit a Terminal session.

## Ambient wake

Opt in to double-clap listening and adjust sensitivity in Settings → Ambient & connected ecosystem. Local detection does not send microphone audio to a cloud service. Speech recognition and speech synthesis have their own provider and permission settings. Disable wake in Settings or the menu bar; test sleep/wake and microphone handoff on a real Mac.

## Playback

Automatic playback starts enabled. Disable it in Settings or with JARVIS_AUTO_SPEAK=0. Only completed assistant replies qualify (except pending computer approvals). Speech begins after the text turn completes. Computer approvals and previews are read on screen.

The configured Fish selection resolves to local Kokoro first, then system speech, while cloud consent is off. Allow Fish Audio (remember consent) permits spoken replies to be sent to api.fish.audio. This explicitly enabled choice persists across launch and can be revoked in Settings. Check your account terms before enabling it. A configured tag is not evidence of free service. Store a key through the secure Settings field. FISH_API_KEY overrides the Keychain. Remove that environment override separately. FISH_VOICE_ID and FISH_MODEL change synthesis options. Custom Fish endpoints are rejected. Fish splits long responses and plays chunks in order; subsequent chunks use the same session and cannot overlap. After playback starts a failure does not replay the full answer through another engine.

Install the local Kokoro runtime and cache its weights once (internet access is needed only for setup):

```sh
bash scripts/setup-kokoro.sh
```

The script provisions an isolated Python environment, downloads model assets, and repeats non-silent PCM synthesis with offline flags. The default environment is ~/.venv/jarvis-kokoro/bin/python; no Terminal environment is required when launching the installed app. In voice Settings, select **Test local Kokoro** to exercise the JARVIS synthesis/playback path. A successful smoke test is not proof of physical speaker output.

Kokoro uses KOKORO_PYTHON and KOKORO_VOICE. Supply a trusted isolated interpreter, cached model and either mlx-audio or kokoro with soundfile and numpy. The helper reads text from stdin. Hugging Face and Transformers offline flags are set for Python helpers. These settings are not a process sandbox. No helper dependencies are installed by the app. System speech renders AVSpeechSynthesizer PCM and plays it through the same metered audio path as other engines.

Microphone capture, Apple recognition timeouts, subprocess termination, local engine availability, physical speaker latency and uninterrupted playback need native tests. Settings reports transcription, first available audio buffer where measurable and playback service time. Buffer arrival precedes audible sound. Debug audio dumps to a fixed shared path were removed.

Connected-data speech uses a local voice unless the separate **Allow contextual information in cloud voice** setting is enabled. The wake detector and iPhone companion do not grant cloud consent.
