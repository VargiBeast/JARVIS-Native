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
