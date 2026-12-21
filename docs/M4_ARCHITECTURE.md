> Historical design record from before this development pass. For current behavior, limits and verification use the [roadmap](ROADMAP.md), [architecture](ARCHITECTURE.md) and [verification record](VERIFICATION.md).

# M4 Intelligence Architecture

M4 adds a structured cognitive pipeline on top of the M3 foundation (SQLite memory, Ollama integration, task lifecycle).

## Components

### M4.1 World Model (`InMemoryWorldModel`, `WorldModelTypes`)
Structured entities, relations, environments, provenance, confidence, and temporal snapshots. Observed vs predicted vs hypothetical state are distinguished.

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

## Model routing (`ModelManager`, `ModelRoles`)

Roles:
- Reasoning: prefers `qwen3.5:9b`, falls back to installed candidates (e.g. `qwen3:14b`)
- Vision: prefers `qwen3-vl:4b-instruct` / `qwen3-vl:4b`
- Embedding: `nomic-embed-text` (optional)

Never auto-downloads models. Uses existing `OllamaProvider` / `ModelProvider`.

## Safety

- Consequential steps require confirmation.
- Success is never claimed without observation.
- Computer-control execution remains permission-bound; pipeline prepares plans and verifies observations.

## Testing

Deterministic unit tests cover world model integrity, imagination isolation, planning, strategy ranking, recovery decisions, model routing (mocked provider), and pipeline lifecycle. Tests do not require live Ollama.

## Known limitations

- No full accessibility/ScreenCaptureKit executor in this milestone boundary; observation is supplied by callers or future interaction services.
- World Model is in-memory for M4 (session scope); durable knowledge still goes through M3 Memory Engine when explicitly saved.
- Vision model invocation hooks are routed via ModelManager but image payload plumbing depends on future observation adapters.

## M4.7 Live View

Continuous screen observation via ScreenCaptureKit (macOS) with a mock capturer for tests.

- Explicit user enablement; pause / resume / stop
- Change detection (content hash) before vision invocation
- World Model updates use `provenance: observed` only
- Vision model selection via Model Manager (`qwen3-vl:4b-instruct` preferred when installed)
- No automatic model downloads; local Ollama only
