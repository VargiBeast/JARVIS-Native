# J.A.R.V.I.S. Native

**Genuine native macOS AI assistant** — Swift-first architecture.

This repository is the complete rewrite of the Python terminal assistant (VargiBeast/JARVIS v5.1.0-beta) into a polished, native macOS application.

## Current status

| Phase | Status |
|-------|--------|
| 1 — Source audit & architecture docs | **Complete** |
| 3 — Native application foundation | **Complete** (source ready; requires Xcode on Mac to build) |
| 4+ — Intelligence, Task, Computer, Voice, Live View… | Not started |

## What’s in the foundation

- SwiftUI macOS application (`Package.swift` + `Sources/JARVIS`)
- Permanent left sidebar (Home, Conversations, Computer, Memory, Activity, Skills, Intelligence, Settings)
- Home screen with holographic Earth + energy orb (visual foundation only)
- Live View placeholder clearly marked **Not implemented**
- Bottom input bar (visual only — does not send)
- Centralized design system (colors, typography, spacing, materials, animation)
- `AppState` foundation for navigation and assistant state
- Placeholder screens for every destination

**No Python. No fake AI. No fake screen capture.**

## Documentation

| Document | Purpose |
|----------|---------|
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Target Swift module architecture |
| [docs/MIGRATION_PLAN.md](docs/MIGRATION_PLAN.md) | Phased migration sequence |
| [docs/CAPABILITY_INVENTORY.md](docs/CAPABILITY_INVENTORY.md) | Capability inventory from Python source |
| [docs/TECHNICAL_DECISIONS.md](docs/TECHNICAL_DECISIONS.md) | Design decisions |
| [docs/TESTING_STRATEGY.md](docs/TESTING_STRATEGY.md) | Testing approach |
| [BUILD.md](BUILD.md) | **Exact steps to open and run on your Mac** |

## Quick start (on your Mac Studio)

```bash
git clone https://github.com/VargiBeast/JARVIS-Native.git
cd JARVIS-Native
open Package.swift
```

Select the **JARVIS** scheme → **My Mac** → ⌘R.

See [BUILD.md](BUILD.md) for details and the recommended path to a proper `.app` target.

## Source of truth

- **Reference (read-only):** https://github.com/VargiBeast/JARVIS  
- **This product:** https://github.com/VargiBeast/JARVIS-Native

## Next milestone

Phase 4 — Native Intelligence Foundation: conversation models, Ollama HTTP client, streaming responses, and a real message path from the input bar (still no computer control or voice).
