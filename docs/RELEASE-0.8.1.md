# JARVIS Native 0.8.1 — Continuous voice preview

Includes the cinematic startup, adaptive Metal particles, settings persistence and native command deck from [0.8.0](RELEASE-0.8.0.md).

## Continuous conversation

- Click **Continuous talk** in either the command deck or chat composer. Speak normally; silence detection submits the utterance, JARVIS responds, then opens the microphone again after playback finishes. No need to click for every turn.
- The orb and microphone controls end an active continuous session. You can also say “stop listening” or “stop talking”. The ordinary Stop action still cancels work and prevents recording.
- The live orb reacts to input and output. Previous temporary panels can dismiss normally while the assistant waits for the next utterance.
- JARVIS won't open the microphone during its own speech, model generation, camera processing or an action awaiting approval. Silent capture buffers are recycled without transcription. A device, recognition or playback error stops the session for explicit retry.
- The preferred continuous mode is saved in Settings. Active recording is never restored on launch, sleep, lock or conversation switch. Cloud and connected-data permissions remain separate.

## Install

Download the arm64 DMG (Apple Silicon) from GitHub Releases, open it and drag JARVIS.app into Applications, replacing the previous copy after quitting it. The existing app bundle identifier is unchanged, preserving saved settings. A ZIP and SHA-256 verification file are also provided.

Requires macOS 14+. This is an ad-hoc-signed developer preview, not Apple-notarized. Verify the checksum and review the source before installing. Intel Mac owners can build locally with `bash scripts/distribute-mac.sh`.

The release builds and tests on an Intel macOS runner and cross-compiles the packaged Apple Silicon executable. Hardware microphone, audio feedback, GPU and physical device behavior still require acceptance on your Mac.
