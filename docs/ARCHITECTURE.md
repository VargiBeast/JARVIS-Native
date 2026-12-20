# J.A.R.V.I.S. Native — Architecture

**Version:** 0.1.0 (documentation)  
**Date:** 2026-12-19  
**Source reference:** VargiBeast/JARVIS @ 5.1.0-beta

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
│  MemoryEngine   ── SQLite + migrations + retention              │
└─────────────────────────────────────────────────────────────────┘

Optional isolated workers (only if justified):
  • MLX Whisper (Python process) — until a native Whisper path is proven
  • Kokoro / other local TTS — until replaced
```

## 3. Module Responsibilities

### JARVISCore
- Shared, platform-independent state and data contracts
- Assistant/backend status, navigation, activity/task summaries, cancellation, errors, identity, and system metrics

### Application
- Application lifecycle (`@main`, scene phase)
- Global `AppState` (Observable)
- UI presentation and app-level service coordination

### JARVISServices
- Native system metrics and system integration services
- Unified logging and diagnostics
- Future configuration, permission, and platform service implementations

### M2 intelligence path
- `ModelProvider` isolates inference from the UI; `OllamaProvider` communicates with the local Ollama HTTP API.
- `ApplicationCore` owns in-memory conversations, generation state, availability, cancellation, and performance profile.
- `ModelConfiguration`, conversation/message values, provider availability, and profile options are typed `JARVISCore` contracts.
- The app checks `/api/tags` at launch and reports connectivity and installed models only from that response.
- Chat uses `/api/chat` with NDJSON streaming. Each generation is counted and paired with a unique `CancellationID`; superseded or stopped generations cannot update the active conversation.
- Performance profiles map to Ollama `temperature`, `num_predict`, and `num_ctx` options. The configured model is never silently changed.
- Host and model edits apply for the current app session; conversation data remains in memory and is not persisted in M2.

### M3 memory and response performance
- `SQLiteMemoryStore` uses the system SQLite3 library, native prepared statements, WAL mode, foreign keys, and schema version `1`.
- Conversation and message data is persistent under `~/Library/Application Support/JARVIS/`.
- `MemoryItem` tiers are `conversation`, `working`, and `longTerm`; explicitly saved conversations and memories are excluded from 30-day temporary retention.
- FTS5 standalone indexes mirror conversation messages and saved memories. Search and deletion synchronize through `SQLiteMemoryStore`.
- `ApplicationCore` initializes/restores memory asynchronously and persists conversation/message updates with stable IDs.
- Live and final response durations use `ContinuousClock`; TTFT is measured from submission to the first non-empty model chunk.
- Ollama final chunks supply reliable `eval_count`, `eval_duration`, load duration, and total duration when present. Character counts are never used for throughput.

### IntelligenceEngine
- Owns the conversation turn lifecycle
- Aggregates context (WorldModel, Memory, current task, capabilities)
- Selects tools / skills
- Streams model responses
- Emits structured events for the UI (thinking, tool calls, final answer)
- Never blocks the main actor for model calls

### TaskEngine
- Task identity, state machine, cancellation, progress, history
- States: `created → planning → running → waiting → verifying → recovering → completed | failed | cancelled`
- Supersession of older tasks when a new user instruction arrives
- Persistence of task history via MemoryEngine

### Planner
- Goal interpretation from natural language
- Decomposition into ordered / parallel actions
- Dependency graph between actions
- Strategy selection informed by ImaginationEngine

### WorldModel
- Current frontmost application, windows, relevant UI structure
- Objectives and their status
- Staleness tracking
- Shared facts visible to Planner, Imagination, and Observation

### ImaginationEngine
- Desired outcome representation (`SceneState`)
- Current observed state
- Strategy proposals with confidence and risk
- Action-level predictions (`Prediction`)
- Comparison of predicted vs observed reality
- Invalidation on user interruption or major environment change

> Direct port of the proven concepts from `core/imagination.py` (SceneElement, SceneState, Prediction, strategy ranking, compare logic). The logic becomes pure Swift value types + actor-isolated engine.

### ComputerEngine
- Application discovery / launch / quit / activate
- AXUIElement tree inspection and actions
- CGEvent mouse / keyboard / scroll
- Window management
- Coordinated with ObservationEngine for verification

### VisionEngine
- On-demand screen capture analysis via VLM (Ollama qwen3-vl)
- Element localisation when AX is insufficient (Electron apps, custom drawing)
- Diff against expected state from ImaginationEngine

### VoiceEngine
- AVAudioEngine capture + playback
- STT provider abstraction (MLX Whisper worker or future native)
- TTS provider chain: Fish Audio (HTTP) → Kokoro worker → `NSSpeechSynthesizer` / `say`
- Real-time amplitude for orb visualisation
- Full interruption support

### MemoryEngine
- GRDB / SQLite with explicit migrations
- Conversations, messages, saved memories, task history, skills
- 30-day default retention for temporary data; explicit saves are permanent until deleted
- Search and retrieval used by IntelligenceEngine

### SkillsEngine
- Registration, discovery, permission checks, execution interface
- Skills are first-class, versioned, and isolated from core

### ObservationEngine & RecoveryEngine
- Post-action observation (AX snapshot or vision)
- Evidence-based completion decisions (port of `agent/outcome_policy.py`)
- Alternative strategy selection and retry policies

## 4. Data Flow (Happy Path)

The M2 text-chat path is implemented as follows:

1. The input bar submits a non-empty message to `ApplicationCore`.
2. `ApplicationCore` appends stable user/assistant messages to the in-memory active conversation and enters `thinking`.
3. `ModelProvider` sends the configured conversation and selected profile to Ollama.
4. `OllamaProvider` decodes NDJSON chunks and streams content; the UI displays it progressively.
5. Stop, a new message, or conversation change cancels the current generation. Generation checks discard late output.
6. Completion returns the assistant to `idle`; provider and request errors are surfaced without generating fallback text.

Future action/voice flow remains planned:

1. VoiceEngine or text input produces a `UserMessage`.
2. IntelligenceEngine classifies intent (chat / action / meta).
4. For action intents:
   - WorldModel is refreshed.
   - ImaginationEngine builds desired state + ranked strategies.
   - Planner produces a `TaskPlan`.
   - TaskEngine creates a `Task` and begins execution.
5. ComputerEngine executes each action.
6. ObservationEngine captures result.
7. ImaginationEngine.compare() + outcome policy decide success / recovery.
8. MemoryEngine records verified outcomes and may promote a skill.
9. UI receives streaming events and updates the orb, Live View, and Activity timeline.

## 5. State Ownership

| Concern              | Owner                  | Notes                                      |
|----------------------|------------------------|--------------------------------------------|
| UI selection         | `AppState`             | Sidebar, selected conversation, etc.       |
| Assistant mode       | `AppState` + VoiceEngine | idle / listening / thinking / speaking / executing |
| Active task          | TaskEngine             | Single source of truth                     |
| Conversation history | MemoryEngine           | SQLite                                     |
| World facts          | WorldModel             | Actor-isolated                             |
| Configuration        | ConfigurationService   | File + Keychain                            |
| Permissions          | PermissionManager      | Live system status                         |

No competing sources of truth. UI observes; engines mutate through well-defined methods.

## 6. Concurrency Model

- Swift Structured Concurrency (`async`/`await`, `Task`, `TaskGroup`, actors).
- Long-running work (model calls, screen analysis, computer actions) never on the MainActor.
- Cancellation tokens (`Task.checkCancellation()` + custom `CancellationToken`) flow from UI stop button through TaskEngine into ComputerEngine and VoiceEngine.
- UI updates only via `@MainActor` published properties or `AsyncStream` events.

## 7. Visual Design System (centralised)

- Colors: deep black / midnight navy backgrounds, electric cyan + bright blue accents, restrained purple depth.
- Materials: translucent glass, controlled blur, fine borders, subtle shadows.
- Typography: SF Pro hierarchy, consistent spacing scale.
- Orb states driven exclusively by real `AssistantState` + audio amplitude samples.
- Live View uses real ScreenCaptureKit frames; never a static image.

## 8. Optional Python Workers

Only two candidates currently justify a temporary isolated worker:

1. **MLX Whisper** — highest-quality local STT on Apple Silicon today.  
   Interface: stdin/stdout or Unix socket JSON, restartable, optional.
2. **Kokoro TTS** — local neural TTS fallback.  
   Same isolation rules.

Everything else (Ollama HTTP, Fish Audio HTTP, Accessibility, ScreenCaptureKit, SQLite, task logic, imagination logic) is pure Swift.

## 9. Packaging Target

- Standard Xcode project producing a signed `.app` bundle.
- Python workers (if any) shipped inside the bundle Resources and launched as subprocesses managed by the Swift process.
- No requirement for the user to activate a virtual environment.
