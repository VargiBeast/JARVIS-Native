# J.A.R.V.I.S. Native

**Genuine native macOS AI assistant** — Swift-first architecture.

This repository is the complete rewrite of the Python terminal assistant (VargiBeast/JARVIS v5.1.0-beta) into a polished, native macOS application.

## Status

**Phase 1 complete** — Source audit and architecture documentation.

| Document | Purpose |
|----------|---------|
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Target Swift module architecture |
| [docs/MIGRATION_PLAN.md](docs/MIGRATION_PLAN.md) | Phased migration sequence |
| [docs/CAPABILITY_INVENTORY.md](docs/CAPABILITY_INVENTORY.md) | Every capability from the Python source |
| [docs/TECHNICAL_DECISIONS.md](docs/TECHNICAL_DECISIONS.md) | Why each decision was made |
| [docs/TESTING_STRATEGY.md](docs/TESTING_STRATEGY.md) | How we will verify correctness |

## Source of truth

- **Reference (read-only):** https://github.com/VargiBeast/JARVIS  
- **This product:** https://github.com/VargiBeast/JARVIS-Native

## Core principle

Swift is the body **and** the brain.  
Python is retained only when a specific library or model runtime cannot be replaced without unacceptable loss of capability, and then only as an isolated, restartable, optional worker.

## Next milestone

Phase 3 — Native application foundation (SwiftUI shell that compiles and launches on Apple Silicon).
