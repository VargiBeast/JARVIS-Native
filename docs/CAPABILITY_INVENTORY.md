# Capability Inventory — Source: VargiBeast/JARVIS 5.1.0-beta

Audit date: 2026-12-19  
Reference commit: current `main` tip of VargiBeast/JARVIS

This inventory is derived from actual source files, not marketing claims.

## Legend

- **Status**: Working / Partial / Incomplete / Mac-only / Unverified in CI
- **Python necessary?**: Yes / No / Temporary
- **Native path**: Recommended Swift (or Apple framework) replacement

---

## 1. Application Entry & Lifecycle

| Capability | Modules | Status | Python necessary? | Native path |
|------------|---------|--------|-------------------|-------------|
| Terminal entry point | `jarvis.py` → `core/app_session.py` | Working | No | Swift `@main` + AppKit lifecycle |
| Orderly shutdown (audio, tasks) | `core/app_session.py`, voice lifecycle | Working | No | Swift process lifecycle + cancellation |
| Health / diagnostics command | `core/runtime.py`, instructions | Working | No | Diagnostics view + PermissionManager |

## 2. Identity, Instructions, Classification

| Capability | Modules | Status | Python necessary? | Native path |
|------------|---------|--------|-------------------|-------------|
| Versioned identity | `core/identity.py` | Working | No | Swift constants + Configuration |
| Dynamic system prompts | `core/instructions.py` | Working | No | Prompt builder in IntelligenceEngine |
| Request classification (meta / action / chat) | `core/instructions.py` | Working | No | Same logic in Swift |
| Live capability registry | `core/capabilities.py` + `agent/tools.py` | Working | No | SkillsEngine + ComputerEngine registry |

## 3. Conversation & Context

| Capability | Modules | Status | Python necessary? | Native path |
|------------|---------|--------|-------------------|-------------|
| Shared voice + text history | `core/conversation.py`, `core/app_handlers.py` | Working | No | MemoryEngine + Conversation models |
| Ephemeral task context | `core/context.py` | Working | No | WorldModel / Task context |
| Interruption / supersession | `core/cancellation.py` | Working | No | Structured concurrency + tokens |

## 4. Intelligence Orchestration

| Capability | Modules | Status | Python necessary? | Native path |
|------------|---------|--------|-------------------|-------------|
| Shared intelligence hub | `core/intelligence.py` | Working | No | IntelligenceEngine |
| Model policy / selection | `core/model_policy.py`, `core/models.py` | Working | No | ModelProvider protocol |
| Ollama HTTP client | `ai/ollama_client.py` | Working | No | URLSession / AsyncHTTP in Swift |
| Streaming responses | Ollama client + handlers | Working | No | AsyncStream in Swift |

## 5. World Model & Mental Workspace

| Capability | Modules | Status | Python necessary? | Native path |
|------------|---------|--------|-------------------|-------------|
| Environment facts, objectives, staleness | `core/world_model.py` | Working | No | WorldModel actor |
| Ephemeral hypotheses | `core/mental_workspace.py` | Working | No | Absorbed into ImaginationEngine / Planner |

## 6. Imagination Engine (core differentiator)

| Capability | Modules | Status | Python necessary? | Native path |
|------------|---------|--------|-------------------|-------------|
| SceneElement / SceneState | `core/imagination.py` | Working | No | Pure Swift value types |
| Desired outcome from text | same | Working | No | same |
| Observation update | same | Working | No | same |
| Strategy proposal + ranking | same | Working | No | same |
| Action prediction | same | Working | No | same |
| Predicted vs observed compare | same | Working | No | same |
| Invalidation on interrupt | same | Working | No | same |

> The existing Imagination Engine is already a clean, testable pure-logic module. It ports almost 1:1 into Swift.

## 7. Task Engine

| Capability | Modules | Status | Python necessary? | Native path |
|------------|---------|--------|-------------------|-------------|
| Task lifecycle states | `core/task_engine.py` (and related) | Working | No | TaskEngine actor + state machine |
| Persistence of tasks | SQLite via memory layer | Working | No | MemoryEngine |
| Supersession of older tasks | cancellation + task engine | Working | No | same pattern |

## 8. Computer Control

| Capability | Modules | Status | Python necessary? | Native path |
|------------|---------|--------|-------------------|-------------|
| Open / quit / activate apps | `computer/apps.py`, `computer/control.py` | Mac-only, Working | No | NSWorkspace + AX |
| AX tree inspection | `computer/accessibility.py`, `ax_tree.py` | Mac-only | No | AXUIElement (Swift) |
| Named control find / click | agent tools + AX | Mac-only, Partial (Electron weak) | No | same |
| Mouse / keyboard / scroll | `computer/control.py`, coords | Mac-only | No | CGEvent |
| Window management | `computer/windows.py` | Mac-only | No | CGWindow / AX |
| Drawing helpers | `computer/drawing.py` | Mac-only | No | CGEvent + vision |
| Vision observation | `computer/vision.py` | Mac-only, Partial | No | VisionEngine + VLM |
| Computer-use closed loop | `agent/computer_use_loop.py` + policies | Working (logic) | No | TaskEngine + ComputerEngine + Observation |
| Outcome / verification policy | `agent/outcome_policy.py`, `verify_policy.py` | Working | No | ObservationEngine + RecoveryEngine |

## 9. Voice

| Capability | Modules | Status | Python necessary? | Native path |
|------------|---------|--------|-------------------|-------------|
| STT (MLX Whisper) | voice + backend | Mac-only (Apple Silicon) | **Temporary** | AVAudioEngine capture + MLX Whisper worker or future native |
| TTS Fish Audio | HTTP | Working | No | URLSession in Swift |
| TTS Kokoro | local torch | Optional | **Temporary** | isolated worker or replace |
| TTS macOS `say` | system | Working | No | NSSpeechSynthesizer |
| Voice activity / interruption | voice lifecycle | Working | No | VoiceEngine + cancellation |

## 10. Memory & Skills

| Capability | Modules | Status | Python necessary? | Native path |
|------------|---------|--------|-------------------|-------------|
| SQLite store | memory layer | Working | No | GRDB / SQLite.swift |
| 30-day retention default | documented | Working | No | same policy |
| Explicit saved items | same | Working | No | same |
| Skill learning from verified success | memory/skills | Working | No | SkillsEngine |
| Skill registry / execution | backend/skills.py + agent | Working | No | SkillsEngine |

## 11. Models (current defaults)

| Role | Model | Notes |
|------|-------|-------|
| Reasoning | `qwen3:14b` via Ollama | Configurable `JARVIS_MODEL` |
| Vision | `qwen3-vl:4b-instruct` | Used when AX insufficient |
| STT | MLX Whisper large-v3-turbo | Apple Silicon |
| TTS primary | Fish Audio s3-pro-free | Requires `FISH_API_KEY` |
| TTS fallback | Kokoro → macOS speech | |

## 12. Summary — What Must Stay vs Leave

**Eliminate Python for:**
- All orchestration, Task Engine, Imagination, World Model, Planner, Recovery
- Ollama and Fish Audio HTTP clients
- Accessibility, CGEvent, ScreenCaptureKit, window management
- SQLite memory, conversation management, skills registry
- UI, permissions, configuration, logging

**Temporarily retain (isolated workers only):**
- MLX Whisper (until a proven native STT path of equal quality exists)
- Kokoro (optional local TTS) if still desired after Fish Audio + system speech

**Do not retain Python as the central intelligence layer.**
