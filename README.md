# J.A.R.V.I.S. Native

A local-first macOS assistant in SwiftUI. This development branch needs a native build and acceptance run before release.

## Start here

Use macOS 14 or later with Xcode 16 or newer and Swift 6. Xcode 26 supplies the newer glass APIs. [Build and verify](BUILD.md) includes the Mac commands, local app bundle, permissions and acceptance checklist.

- **Chat** streams an installed local Ollama model. The default tag is qwen3.5:9b. Change it in Settings. Intelligence optionally selects another installed chat model for short requests. No automatic downloads.
- **Memory** stores conversations locally. Right-click a completed message to review a note. Enable recall separately for each long-term note in Memory.
- **Voice** uses the same chat path. Hold the microphone to speak. Fish Audio requires separate session consent. [Voice setup](docs/VOICE.md)
- **Camera** previews a selected camera, answers questions about stills, reads text and generates drawings. Use the packaged app. [Setup, privacy and Mac tests](docs/CAMERA.md)
- **Computer** starts in preview on a fresh installation. Try “Open Calculator” or “Describe my screen”. Only exact supported app launches and individually reviewed AX button presses can send input. Review [safety limits](docs/M5.md) before enabling control.
- **Home** provides system metrics, a bundled Earth scene, a selected-source Live View and recent session activity. Window → Floating assistant opens a shared compact window with Shift-Command-J.

## Engineering notes

[Architecture](docs/ARCHITECTURE.md) · [Roadmap and limitations](docs/ROADMAP.md) · [Research](docs/TECHNOLOGY_RESEARCH.md) · [Memory](docs/MEMORY.md) · [Privacy](docs/SECURITY.md) · [Performance](docs/PERFORMANCE.md) · [Verification](docs/VERIFICATION.md)

The separate Python project is not required to run this package. Optional speech helpers use independently installed dependencies.
