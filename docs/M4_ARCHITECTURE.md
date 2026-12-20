# M4 Architecture — World Intelligence, Imagination, Planning & Adaptive Execution

## Overview

M4 adds a reusable cognitive pipeline on top of the verified M3 memory stack:

Goal → Context → World Model → Imagine → Simulate → Evaluate → Plan → Act → Observe → Compare → Adapt

M3 SQLite memory, conversations, FTS, and retention are unchanged.

## Components

### M4.1 World Model (`InMemoryWorldModel`, `WorldModelTypes`)
Structured entities, environments, relations, provenance, confidence, and history snapshots.
Hypothetical/predicted data cannot be written as observed fact.

### M4.2 Planning Engine (`PlanningEngine`, `PlanningTypes`)
Typed goals, preconditions, dependency-aware steps, verification steps, cancel, and replan.

### M4.3 Imagination Engine (`ImaginationEngine`, `ImaginationTypes`)
Internal scenes, hypothetical transitions, and isolated simulations that never mutate the real World Model.

### M4.4 Strategy Evaluation (`StrategyEvaluationEngine`, `StrategyTypes`)
Deterministic scoring for success likelihood, goal fit, complexity, risk, uncertainty, and privileged actions.

### M4.5 Prediction & Recovery (`PredictionRecoveryEngine`, `PredictionTypes`)
Compare expected vs observed outcomes; bounded retries; no blind retry on insufficient observation; confirmation for consequential actions.

### M4.6 Integration (`IntelligencePipeline`)
Coordinates all engines for end-to-end task lifecycle with cancellation and honest completion reporting.

### M4.7 Live View (`LiveViewService`, `ScreenCaptureService`, `LiveViewTypes`)
Continuous screen observation via ScreenCaptureKit (macOS) with a mock capturer for tests.

- Explicit user enablement; pause / resume / stop
- Change detection (content hash) before vision invocation
- World Model updates use `provenance: observed` only
- Vision model selection via Model Manager (`qwen3-vl:4b-instruct` preferred when installed)
- No automatic model downloads; local Ollama only

## Model routing (`ModelManager`, `ModelRoles`)

Roles:
- Reasoning: prefers `qwen3.5:9b`, falls back to installed candidates (e.g. `qwen3:14b`)
- Vision: prefers `qwen3-vl:4b-instruct` / `qwen3-vl:4b`
- Embedding: `nomic-embed-text` (optional)

Never auto-downloads models. Uses existing `OllamaProvider` / `ModelProvider`.

## Safety

- Consequential steps require confirmation.
- Success is never claimed without observation.
- Live View must be explicitly enabled and can be stopped immediately.
- Computer-control execution remains permission-bound; pipeline prepares plans and verifies observations.

## Testing

Deterministic unit tests cover world model integrity, imagination isolation, planning, strategy ranking, recovery decisions, model routing (mocked provider), pipeline lifecycle, and Live View capture lifecycle. Tests do not require live Ollama or Screen Recording permission.

## Known limitations

- ApplicationCore/UI wiring for Live View panel and intelligence stage display is outstanding.
- Full SCStream continuous capture may need further tuning on target hardware; screenshot-style frame acquisition is implemented for macOS 14+.
- World Model is in-memory for M4 (session scope); durable knowledge still goes through M3 Memory Engine when explicitly saved.
- Vision model image payload plumbing to Ollama is routed via Model Manager selection but not fully wired for every frame format.
