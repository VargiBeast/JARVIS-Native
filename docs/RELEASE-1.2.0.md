# JARVIS Native 1.2.0 — Soundscape

A new original cinematic audio identity that follows the existing Liquid Glass interface, without changing its animation, local Ollama, updater or permission model.

- **Startup:** 5.10 seconds of low-end power-up, status tones, a stereo sub-bass/metallic particle impact at 2.82 seconds and a harmonic finish as the orb reforms. Skip, Reduce Motion, speech and window closure stop the score.
- **Ambient:** a low-volume, seamless 24-second atmospheric music loop while the foreground interface is idle. Fades during work; no audio during microphone use, speech playback, continuous voice, double-clap monitoring, or phone calls. Mac lock, sleep and app deactivation stop playback.
- **Feedback:** restrained detents, menu/navigation, send, successful response, attention, warning and dismiss sounds on key controls and events. No noisy keypresses, background polling sounds or repeated hover effects.
- **Settings → Sound:** persistent master, startup, effects and ambient volume sliders, independent switches, previews and stop. Menu bar and desktop HUD include a quick interface-audio mute. Voice volume and third-party speech consent are unchanged.
- **Quality:** original 48 kHz, 24-bit stereo PCM assets generated reproducibly at package time using checked-in math-based synthesis, with peak headroom, smooth envelopes, stereo separation and a continuous ambient loop. No subscriptions, streamed music, telemetry or third-party sound assets.
- Includes the unpublished [1.1.1 phone reliability work](RELEASE-1.1.1.md), plus a recorder-finalization fix: PJSIP's asynchronous media teardown is allowed to finish updating the WAV header before local speech recognition reads it. The production SIP bridge and packaging tests remain mandatory.

The soundtrack is an original composition, not the PlayStation startup recording. Perceived bass and clarity depend on the Mac's audio output. Headphones, external speakers, physical iPhone audio, public Linphone transport and live Ollama/Whisper performance require device verification. Apple signing/notarization still depends on configured Developer ID credentials.

**Developer builds:** run `python3 scripts/render-soundscape.py` before `swift run`. Packaging renders and checks the same assets automatically. The generated WAV files are deliberately not committed to keep the source tree small and reproducible.
