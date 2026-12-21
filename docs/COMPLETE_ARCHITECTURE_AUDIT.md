> Historical design record from before this development pass. For current behavior, limits and verification use the [roadmap](ROADMAP.md), [architecture](ARCHITECTURE.md) and [verification record](VERIFICATION.md).

# COMPLETE ARCHITECTURE AUDIT — J.A.R.V.I.S. Native

**Date:** 2026-12-21  
**Commit baseline:** a9fed8493bb925b03fb8adaa73cf3c45999f9ba9  
**Auditor:** Principal architecture review (automated + code inspection)

## 1. Executive Summary

J.A.R.V.I.S. Native is a Swift-first, local-first macOS AI assistant built with SwiftPM. The architecture is modular (JARVISCore contracts, JARVISServices implementations, JARVIS executable UI). M5 (Autonomous Intelligence & Computer Control) has a solid foundation with Observation → Imagination → Planning → Execution → Verification, dry-run by default, and safety policies.

**Overall quality:** Good foundation. Clear separation of concerns. Strong safety posture. Needs deeper testing of real hardware paths, concurrency hygiene in UI, and performance measurement.

## 2. Subsystem Inventory

| Subsystem | Purpose | Implementation | Integration | Quality | Performance | Reliability | Concurrency | Intelligence | Testing | Recommendation |
|-----------|---------|----------------|-------------|---------|-------------|-------------|-------------|--------------|---------|----------------|
| JARVISCore | Contracts, types, identity | Complete | Yes | High | N/A | High | N/A | N/A | Partial | Preserve |
| ApplicationCore | Conversation + generation orchestration | Complete | Yes | High | Needs measure | High | Actor/MainActor | High | Good | Preserve + optimize |
| OllamaProvider | Local inference via HTTP | Complete | Yes | High | External | High | Async | High | Partial | Preserve; consider in-process MLX later |
| MemoryEngine / SQLiteMemoryStore | Persistent memory, FTS, retention | Complete | Yes | High | Good (WAL) | High | Actor | Medium | Good | Preserve |
| VoiceCoordinator + services | Mic, STT (Whisper CLI), TTS (Fish/Kokoro) | Active | Yes | Medium | Needs measure | Medium | Async | Medium | Partial | Improve latency path |
| ScreenCaptureService / LiveView | Pixel perception | Foundation | Yes | Medium | Needs measure | Medium | Async | Medium | Partial | Preserve + optimize |
| AccessibilityPerceptionService | AX tree perception | Complete | Yes | High | Variable by app | High | Async | High | Mocked | Preserve |
| AutonomyOrchestrator | Full control pipeline | Foundation | Yes | High | Needs measure | High | Actor | High | Partial (placeholder fixed) | Complete M5 |
| ImaginationEngine | Hypothetical simulation | Complete | Yes | High | Light | High | Async | High | Good | Preserve |
| PlanningEngine | Goal decomposition | Complete | Yes | Medium | Light | High | Async | Medium | Good | Enhance with model |
| ComputerActionExecutor | CGEvent / AppKit actions | Complete | Yes | High | Fast | High | Actor | N/A | Mocked | Preserve; real hardware verify |
| WorldModel (InMemory) | Entity tracking | Complete | Yes | Medium | Light | High | Actor | Medium | Evolve to persistent |
| UI Layer (SwiftUI) | Dashboard, chat, panels | Complete | Yes | High (glass) | UI-bound | High | MainActor | N/A | None | Align closer to reference image |

## 3. Known Issues (as of audit)

- Runtime `@MainActor` concurrency warnings in `ConversationsView.swift` (lines ~176, 214, 216, 250) — Task closures capturing isolated state.
- Placeholder assertion in `AutonomyTests.swift::testAutonomyDryRunCompletesWithoutExecution` — fixed in this cycle by holding mock executor reference and asserting zero executions.
- Real-world computer-control behavior requires Accessibility permission and is not covered by unit tests.
- Full test suite not yet re-run against latest integration on target Mac.

## 4. Dead / Incomplete Items

- SkillsView, ActivityView, IntelligenceView are thin or placeholder.
- Some engines (PredictionRecovery, StrategyEvaluation) exist but are lightly integrated.
- No in-process MLX path yet (Ollama HTTP is current).

## 5. Architecture Map (text)

```
User (Chat / Voice / Sidebar)
        │
        ▼
ApplicationCore (MainActor Observable)
        │
        ├── OllamaProvider (HTTP) ── Local models
        ├── MemoryEngine (SQLite actor)
        ├── VoiceCoordinator
        └── AutonomyOrchestrator (actor)
                ├── AccessibilityPerceptionService
                ├── ImaginationEngine
                ├── PlanningEngine
                ├── InMemoryWorldModel
                └── ComputerActionExecutor (CGEvent)
```

## 6. Recommendations (prioritized)

1. Fix remaining MainActor isolation warnings (use `@MainActor` Tasks or `MainActor.assumeIsolated` where safe).
2. Replace remaining placeholder tests with meaningful assertions.
3. Add Instruments signposts and baseline performance measurements (chat TTFT, voice latency, perception time).
4. Evaluate in-process MLX (mlx-swift or Ollama's MLX backend) for lower latency on Apple Silicon.
5. Complete real-hardware verification of M5 actions under Accessibility permission.
6. Align UI more tightly with the provided reference image (globe, status cards, live view, quick actions).

## 7. Status Labels

- BUILD: Not re-verified in this environment (Linux sandbox; requires macOS).
- TESTS: AutonomyTests dry-run path improved.
- HARDWARE: NOT YET VERIFIED (requires user Mac).
