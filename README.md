# J.A.R.V.I.S. Native

**Genuine native macOS AI assistant** — Swift-first architecture.

This repository is the complete rewrite of the Python terminal assistant (VargiBeast/JARVIS v5.1.0-beta) into a polished, native macOS application.

## Current status

| Phase | Status |
|-------|--------|
| 1 — Source audit & architecture docs | **Complete** |
| 3 — Native application foundation | **Complete** |
| Visual redesign (Liquid Glass + reference Home) | **Complete** (source ready; confirm on Mac Studio) |
| 4+ — Intelligence, Task, Computer, Voice, Live View… | Not started |

## What’s implemented

- SwiftUI macOS application (`Package.swift` + `Sources/JARVIS`)
- **Liquid Glass design system**: native `glassEffect` on macOS 26+, Material + custom border fallback on macOS 14–15
- Permanent left sidebar with all 8 destinations (subtitles, selection, hover)
- Home composition matching the reference: left status panels, central Earth/orb, right Live View + Quick Actions + Recent Activity
- Floating Liquid Glass command input
- **Honest placeholders only** — no fake CPU/memory/network/task/activity data
- State-driven orb accent colors (Idle / Listening / Thinking / …)

## Documentation

| Document | Purpose |
|----------|---------|
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Target Swift module architecture |
| [docs/MIGRATION_PLAN.md](docs/MIGRATION_PLAN.md) | Phased migration sequence |
| [docs/CAPABILITY_INVENTORY.md](docs/CAPABILITY_INVENTORY.md) | Capability inventory from Python source |
| [docs/TECHNICAL_DECISIONS.md](docs/TECHNICAL_DECISIONS.md) | Design decisions |
| [docs/TESTING_STRATEGY.md](docs/TESTING_STRATEGY.md) | Testing approach |
| [BUILD.md](BUILD.md) | Exact steps to open and run on your Mac |

## Quick start (Mac Studio)

```bash
git pull origin main
open Package.swift
```

Select the **JARVIS** scheme → **My Mac** → ⌘R.

## Source of truth

- **Reference (read-only):** https://github.com/VargiBeast/JARVIS  
- **This product:** https://github.com/VargiBeast/JARVIS-Native

## Next milestone

Phase 4 — Native Intelligence Foundation (Ollama HTTP client, streaming, real message path). Do not start automatically; confirm visual redesign on Mac first.
