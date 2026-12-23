# JARVIS Native 1.3.0 — Free speech, Mac agent, Teach Mode

JARVIS now treats requests as meaning, not command phrases. Norwegian, English and mixed speech are interpreted, including fillers, self-corrections and follow-up references such as “open it” or “do the same for Thursday”. When two readings are equally plausible, JARVIS asks one short question.

The Mac agent can open apps, search the web, inspect the foreground UI, click and type through Accessibility, work with files, run shell commands, AppleScript and Shortcuts. Actions run immediately. Confirmation is required only for irreversible work: deleting or overwriting files, sending messages or email, payments, and similar. A spoken “yes” or “ja” confirms. Emergency stop remains.

Teach Mode starts when you say something like “watch what I do”. JARVIS records the frontmost app, Accessibility labels, typed text, files and your narration, then saves a named local skill. Later you can ask in free speech; replay prefers Accessibility labels over the original coordinates and adapts simple parameters such as a month name. Skills stay on this Mac and can be listed, renamed, re-taught or deleted by speaking.

A CI evaluation suite covers hundreds of Norwegian, English and mixed paraphrases with the on-device interpreter. The selected Ollama or Gemini model can refine the same turn at runtime. Physical microphone timing, Accessibility control and Teach Mode still need a real Mac.

Updates now prefer a stable signing identity so the designated requirement stays constant. After digest and signature checks, an in-place update clears quarantine on the replacement bundle. The first DMG install can still show Gatekeeper. If neither Developer ID nor `JARVIS_SIGNING_P12_BASE64` / `JARVIS_SIGNING_P12_PASSWORD` is configured, the release remains ad-hoc and permissions can reset. See [Mac distribution](MAC-DISTRIBUTION.md).

On Apple Silicon the app stays Swift. The particle core stays Metal. Microphone RMS uses Accelerate/vDSP. Local speech and chat continue through the existing Whisper/Ollama/MLX tools already chosen by the owner; 1.3.0 does not add a second model runtime.
