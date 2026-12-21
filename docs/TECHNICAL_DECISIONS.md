> Historical design record from before this development pass. For current behavior, limits and verification use the [roadmap](ROADMAP.md), [architecture](ARCHITECTURE.md) and [verification record](VERIFICATION.md).

# Technical Decisions — J.A.R.V.I.S. Native

## TD-001: Swift is the primary language and intelligence layer

**Decision:** All core systems (Intelligence, Task, Imagination, World Model, Computer, Memory, Voice orchestration) are implemented in Swift.

**Rationale:** The product vision is a genuine native macOS application. Keeping Python as the brain would produce a wrapper, not a native system. Swift Concurrency, actors, and Apple frameworks give better control over cancellation, main-thread safety, and system integration.

**Consequence:** Existing Python logic is treated as a reference implementation and algorithm source, not as runtime code to be wrapped.

## TD-002: Ollama remains the default local LLM runtime

**Decision:** Continue using Ollama (`qwen3:14b` default, `qwen3-vl:4b-instruct` for vision) via HTTP from Swift.

**Rationale:** Already proven, configurable, and requires no Python. Swift can speak HTTP natively.

## TD-003: Imagination Engine is ported, not reinvented

**Decision:** Translate the existing `core/imagination.py` design (SceneState, Prediction, strategy ranking, compare) into Swift value types + actor.

**Rationale:** The current design already embodies the required “Understand → Imagine → Plan → Act → Observe → Verify → Recover” cycle. Rewriting the concepts from scratch would risk losing hard-won edge-case handling.

## TD-004: Accessibility-first, vision as fallback

**Decision:** Primary computer interaction uses AXUIElement. Vision (VLM) is used only when AX information is missing or insufficient.

**Rationale:** Matches the proven approach in the Python codebase and is more reliable/faster when AX works. Electron and custom-drawn UIs still need the vision path.

## TD-005: ScreenCaptureKit for Live View

**Decision:** Real-time screen preview uses ScreenCaptureKit. No static placeholders or simulated desktops.

**Rationale:** Product requirement. Frame sampling and on-demand analysis prevent unnecessary VLM cost.

## TD-006: SQLite via GRDB (or SQLite.swift)

**Decision:** Native SQLite with a typed migration system. Default 30-day retention for temporary data; explicit saves are permanent.

**Rationale:** Matches existing privacy philosophy and is fully controllable from Swift.

## TD-007: Optional Python workers only for MLX Whisper (and optionally Kokoro)

**Decision:** MLX Whisper may run as an isolated, restartable subprocess. Everything else is Swift or HTTP.

**Rationale:** Highest-quality local STT on Apple Silicon currently lives in the MLX ecosystem. The worker is optional; the application must launch and function (text + system TTS) without it.

## TD-008: No Python IPC as the default foundation

**Decision:** The application does not require a Python backend to start, display UI, chat, plan, or control the Mac.

**Rationale:** Explicit product requirement. Python workers are secondary and optional.

## TD-009: Structured concurrency and explicit cancellation

**Decision:** All long-running work uses Swift `Task` / actors. User “Stop” cancels speech, generation, and the active task.

**Rationale:** Prevents stale responses and runaway computer actions — a hard requirement from the existing system’s cancellation design.

## TD-010: Design system is centralised from day one

**Decision:** Colors, materials, typography, spacing, and orb state definitions live in a single design-system module.

**Rationale:** Prevents visual drift across pages and the HUD.

## TD-011: M2 uses a typed provider boundary and Ollama NDJSON streaming

**Decision:** Chat orchestration depends on the `ModelProvider` protocol. The initial implementation uses `OllamaProvider` with Foundation `URLSession`, `/api/tags` for connectivity/model discovery, and `/api/chat` for streaming.

**Rationale:** The UI and conversation lifecycle remain provider-independent while the default path stays local and dependency-free.

**Consequence:** Ollama connectivity is unknown until checked. The configured model is verified against installed model tags and is never replaced automatically. HTTP, decoding, missing-model, and cancellation errors remain distinguishable.

## TD-012: Conversation generations own cancellation and stale-output checks

**Decision:** `ApplicationCore` increments a generation counter and assigns a `CancellationID` to each request. New input, Stop, or conversation selection cancels the old task; every published chunk verifies both active identities.

**Rationale:** Task cancellation alone cannot guarantee that already queued output will not reach a newer conversation state.

**Consequence:** Conversations remain in memory in M2. Persistence is deferred to M3.

## TD-013: Performance profiles map to Ollama generation options

**Decision:** Fast, Balanced, and Quality profiles set `temperature`, `num_predict`, and `num_ctx` on each Ollama request; Balanced is the default.

**Rationale:** The profile selector must change real inference settings rather than only the UI.

**Consequence:** Profiles do not switch models or claim a hardware performance guarantee. Unsupported/resource-limited options surface as request errors.

## TD-014: M3 uses system SQLite3 without a database framework

**Decision:** Memory uses SQLite3 C APIs behind an actor-isolated `MemoryEngine` service, with prepared statements, WAL, schema versioning, and FTS5 indexes.

**Rationale:** The system library keeps dependencies minimal and gives direct control over transactions, migrations, and cancellation-safe persistence.

**Consequence:** Database implementation details remain outside SwiftUI. The default database is in `~/Library/Application Support/JARVIS/jarvis.sqlite`.

## TD-015: Response timing uses monotonic clocks and reported provider metrics

**Decision:** Live response and TTFT timing use `ContinuousClock`. Ollama throughput uses provider-reported `eval_count` and `eval_duration` only.

**Rationale:** Character-count throughput is misleading and wall-clock-only provider latency cannot distinguish loading from generation.

**Consequence:** TTFT, duration, load duration, and throughput are associated with the assistant message. Missing provider metrics remain unavailable rather than fabricated.
