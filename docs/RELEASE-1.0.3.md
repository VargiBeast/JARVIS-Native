# JARVIS Native 1.0.3 — double-clap wake crash fix

This release addresses a macOS audio-queue crash in 1.0.2. Double-clap detection and microphone capture now handle audio buffers directly on the audio callback queue. Only confirmed wake events reach the main actor. Stopping wake listening invalidates pending events, including those arriving after a restart of the listener. System speech rendering also uses an explicitly sendable callback.

## Updating

Use **Check for Updates… → Update & Restart** if the installed app stays open. If double-clap wake causes a crash on launch, quit JARVIS and replace the app in Applications using **JARVIS-1.0.3-arm64.dmg**. No preference reset is needed. Requires Apple Silicon and macOS 14 or later.

## Verification

The regression tests use generated PCM audio on a background task. They check double-clap recognition, delivery on the main actor, cancellation and microphone frame handling. On a physical Mac, enable **Listen for a local double-clap** in Settings, clap twice, finish a spoken request and repeat after the listener resumes. Also check disabling and re-enabling wake listening and restarting the app. These hardware checks are separate from automated testing.
