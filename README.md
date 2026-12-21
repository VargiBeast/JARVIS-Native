# J.A.R.V.I.S. Native

**Genuine native macOS AI assistant** — Swift-first architecture.

This repository is the complete rewrite of the Python terminal assistant (VargiBeast/JARVIS v5.1.0-beta) into a polished, native macOS application.

## Current status

| Phase | Status |
|-------|--------|
| Foundation + Liquid Glass UI | **Complete** |
| Intelligence (Ollama) + Memory | **Complete** |
| Voice (mic, Whisper CLI, Fish TTS) | **Active** |
| Live View + Intelligence pipeline | **Complete** (foundation) |
| **M5 — Autonomous Computer Control** | **Foundation landed** |

## M5 (summary)

Observe (Accessibility) → Imagine → Plan → Act (CGEvent) → Verify → Adapt  
See [docs/M5.md](docs/M5.md). Dry-run by default; real input requires Accessibility + explicit enable.

## Quick start

```bash
cd ~/JARVIS-Native
git pull origin main
swift build
swift test --filter AutonomyTests
swift run
```

## Documentation

| Document | Purpose |
|----------|---------|
| [docs/COMPLETE_ARCHITECTURE_AUDIT.md](docs/COMPLETE_ARCHITECTURE_AUDIT.md) | Full subsystem audit |
| [docs/TECHNOLOGY_RESEARCH.md](docs/TECHNOLOGY_RESEARCH.md) | Inference engines & model research |
| [docs/M5.md](docs/M5.md) | Autonomous intelligence & computer control |
| [docs/VOICE.md](docs/VOICE.md) | Voice / STT / TTS |
| [BUILD.md](BUILD.md) | Build & run |

## Source of truth

- **This product:** https://github.com/VargiBeast/JARVIS-Native
