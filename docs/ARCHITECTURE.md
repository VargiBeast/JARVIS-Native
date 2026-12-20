# J.A.R.V.I.S. Native — Architecture

**Version:** 0.1.1 (documentation)  
**Date:** 2026-12-20  
**Source reference:** VargiBeast/JARVIS-Native @ M3 finalized

## 1. Guiding Principles

1. **Swift-first** — The application, intelligence orchestration, Task Engine, Imagination Engine, World Model, Memory, Computer control, and UI are implemented in Swift.
2. **Local-first** — User data, conversations, and memory stay on device. No telemetry by default.
3. **Verify, never assume** — Every consequential computer action is followed by observation and verification.
4. **Interrupt-anytime** — Cancellation tokens propagate through speech, generation, planning, and tool execution.
5. **No fake functionality** — Unimplemented features are explicitly labelled.
6. **Stability over speed** — Every milestone must build, run, and pass its relevant tests before the next stage begins.

## 2. High-Level System Diagram

```text
┌─────────────────────────────────────────────────────────────────┐
│                        J.A.R.V.I.S. Native                      │
│                     (SwiftUI + AppKit)                          │
├──────────────┬──────────────────────────────┬───────────────────┤
│  UI Layer    │      JARVISCore contracts    │  JARVISServices   │
│              │                              │                   │
│ • Sidebar    │ • AssistantState             │ • System metrics  │
│ • Home       │ • BackendStatus              │ • Unified logging │
│ • Conv.      │ • NavigationDestination      │ • ScreenCaptureKit│
│ • Computer   │ • TaskSummary / ActivityItem │ • AXUIElement     │
│ • Memory     │ • TaskLifecycleState         │ • CGEvent         │
│ • Activity   │ • CancellationID, EngineError │ • AVAudioEngine  │
│ • Skills     │ • JARVISIdentity             │ • SQLite          │
│ • Intel.     │                              │ • Keychain        │
│ • Settings   │                              │                   │
│ • HUD        │                              │                   │
├──────────────┴──────────────────────────────┴───────────────────┤
│                    Intelligence Layer (Swift)                   │
│                                                                 │
│  IntelligenceEngine ──┬── TaskEngine                            │
│                       ├── Planner                               │
│                       ├── WorldModel                            │
│                       ├── ImaginationEngine                     │
│                       ├── ObservationEngine                     │
│                       ├── RecoveryEngine                        │
│                       └── SkillsEngine                          │
│                                                                 │
│  ModelProvider (protocol)                                       │
│    ├── OllamaProvider (HTTP)                                    │
│    └── (future: Apple Foundation Models / other)                │
├─────────────────────────────────────────────────────────────────┤
│                    Computer & Voice Layer                       │
│                                                                 │
│  ComputerEngine ── Accessibility, Windows, Apps, Input          │
│  VisionEngine   ── Screen understanding (VLM via ModelProvider) │
│  VoiceEngine    ── Capture, STT, TTS, Playback, Interruption    │
│  MemoryEngine   ── SQLite + migrations + retention + working KV │
└─────────────────────────────────────────────────────────────────┘
```

## 3. Module Responsibilities

### JARVISCore
- Shared, platform-independent state and data contracts
- Assistant/backend status, navigation, activity/task summaries, cancellation, errors, identity, and system metrics
- Memory contracts: `MemoryItem`, `MemoryTier`, `MemorySearchResult`, generation performance metrics

### Application
- Application lifecycle (`@main`, scene phase)
- Global `AppState` (Observable)
- UI presentation and app-level service coordination

### JARVISServices
- Native system metrics and system integration services
- Unified logging and diagnostics
- `SQLiteMemoryStore` (MemoryEngine implementation)
- `ApplicationCore` (conversation + generation orchestration)

### M2 intelligence path
- `ModelProvider` isolates inference from the UI; `OllamaProvider` communicates with the local Ollama HTTP API.
- `ApplicationCore` owns in-memory conversations, generation state, availability, cancellation, and performance profile.
- Chat uses `/api/chat` with NDJSON streaming. Each generation is counted and paired with a unique `CancellationID`; superseded or stopped generations cannot update the active conversation.
- Performance profiles map to Ollama options. The configured model is never silently changed.

### M3 memory and response performance
- `SQLiteMemoryStore` uses system SQLite3, prepared statements, WAL mode, foreign keys, schema version `1`.
- Data lives under `~/Library/Application Support/JARVIS/`.
- Memory tiers: `conversation`, `working`, `longTerm`. Saved conversations and explicit memories are excluded from 30-day retention.
- **Working context**: dedicated key-value table with `loadWorkingContext` / `setWorkingContext` / `clearWorkingContext`. Not auto-injected into prompts in M3.
- FTS5 indexes for conversations and memories; deletion keeps indexes consistent.
- **Retention**: collects expired conversation IDs, deletes matching `conversation_fts` rows, then deletes conversations in one transaction so search never returns expired content.
- **Database recovery**: after migration, `PRAGMA quick_check` runs. True integrity failures quarantine the DB (and WAL/SHM) and recreate a clean file. Schema-version mismatches (newer than supported) are never treated as corruption.
- Live and final response durations use `ContinuousClock`; TTFT is measured from submission to first non-empty chunk. Ollama throughput metrics used only when reliably present.
- Legacy import is explicit, read-only, and de-duplicated via `legacy_imports`.

### Future engines (M4+)
- ImaginationEngine, WorldModel, Planner, TaskEngine, ObservationEngine, RecoveryEngine — see M4 proposal.
- ComputerEngine, VisionEngine, VoiceEngine, SkillsEngine — later milestones.

## 4. Concurrency Model

- Swift Structured Concurrency. `SQLiteMemoryStore` is an actor.
- Model calls and long-running work stay off the MainActor.
- Cancellation IDs discard superseded generation output.

## 5. Visual Design

- Dark navy / black foundation, cyan/blue accents, restrained purple glass.
- `OrbVisualizerView.swift` is frozen for this milestone.

## 6. Packaging

- SwiftPM / Xcode producing a signed `.app` for macOS 14+.
