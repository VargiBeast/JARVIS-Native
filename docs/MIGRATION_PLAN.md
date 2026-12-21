> Historical design record from before this development pass. For current behavior, limits and verification use the [roadmap](ROADMAP.md), [architecture](ARCHITECTURE.md) and [verification record](VERIFICATION.md).

# Migration Plan — J.A.R.V.I.S. Native

**Source:** VargiBeast/JARVIS (read-only)  
**Destination:** VargiBeast/JARVIS-Native  
**Strategy:** Swift-first, incremental, verified milestones

## Phase Overview

| Phase | Goal | Exit criteria |
|-------|------|---------------|
| 1 | Complete source audit + architecture docs | These five documents exist and are accurate |
| 2 | Migration architecture locked | Technical decisions recorded; no large code yet |
| 3 | Native application foundation | SwiftPM package builds and launches the SwiftUI application on Apple Silicon |
| 4 | Intelligence foundation | Real Ollama chat + streaming works from the UI |
| 5 | Task + Imagination system | Task state machine + Imagination Engine unit-tested in Swift |
| 6 | Memory | SQLite conversations + retention + migrations |
| 7 | Computer Engine | AX + CGEvent open/verify apps; basic control |
| 8 | Voice | AVAudioEngine + STT/TTS chain + interruption |
| 9 | Live View | Real ScreenCaptureKit preview |
| 10 | Full UI | All sidebar pages, orb states, design system |
| 11 | Floating HUD | Optional always-on-top window sharing state |
| 12 | Packaging & polish | Signed .app, permissions, diagnostics, docs |

## Classification Rules

For every capability in the inventory:

1. **Rewrite in Swift** — default.
2. **Replace with Apple framework** — ScreenCaptureKit, AXUIElement, AVAudioEngine, NSWorkspace, Keychain, etc.
3. **Reuse via HTTP** — Ollama, Fish Audio (no Python needed).
4. **Temporary isolated Python worker** — only when a library (MLX Whisper, Kokoro) has no practical native equivalent yet. Must be optional, restartable, and behind a protocol.
5. **Remove** — only if obsolete or redundant.

## Key Migration Notes

### Imagination Engine
Port the pure logic from `core/imagination.py` almost verbatim into Swift value types and an actor. The design is already sound.

### Computer-use loop
The closed loop in `agent/computer_use_loop.py` + outcome policies becomes the responsibility of TaskEngine + ComputerEngine + ObservationEngine + RecoveryEngine working together. Do not keep a Python agent loop.

### Memory
Native SQLite schema versioning is implemented for conversations, messages, memories, working context, FTS5 indexes, and legacy-import deduplication. Unsaved conversations use 30-day retention; saved conversations and explicit memories persist until deleted. Legacy `jarvis.db` import is opt-in through the Memory UI and opens the source database read-only.

### Voice
- Capture and playback: pure Swift (AVAudioEngine).
- Fish Audio: pure Swift HTTP.
- System speech: NSSpeechSynthesizer.
- MLX Whisper: optional subprocess until replaced.

### Permissions
Implement proper TCC guidance (Accessibility, Screen Recording, Microphone) using the standard macOS APIs and Settings deep links. Never pretend a permission is granted.

## Risk Register

| Risk | Mitigation |
|------|------------|
| Electron apps with empty AX trees | Vision fallback already designed; keep it |
| Model latency dominates UX | Streaming + clear “thinking / executing” states |
| Permission friction | Explicit, early, recoverable UI |
| Over-ambitious first UI | Ship functional shell before holographic polish |
| Python worker crashes | Isolated process, health checks, graceful degradation |
| Data loss on migration | Opt-in import, never destructive default |

## What We Will Not Do

- Put the entire application in one Swift file.
- Keep Python as the intelligence orchestrator.
- Ship a fake Live View or fake computer control.
- Force-push or rewrite history on main.
- Claim macOS features work before they are tested on a real Mac.
