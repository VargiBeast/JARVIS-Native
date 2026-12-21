# TECHNOLOGY RESEARCH — J.A.R.V.I.S. Native on Apple Silicon

**Date:** 2026-12-21  
**Hardware assumption:** Mac Studio M2 Max (unified memory; exact config to be confirmed by user diagnostic).  
**macOS target:** 14+

## 1. Programming Languages

| Language | Role | Verdict | Rationale |
|----------|------|---------|-----------|
| Swift | Primary | **Keep** | Native macOS integration, SwiftUI, actors, Accessibility, CGEvent, ScreenCaptureKit. Lowest overhead. |
| Python | Optional ML research | Defer | Useful for prototyping but adds process overhead. Not needed for production path. |
| Rust | Performance-critical | Defer | No current bottleneck justifies FFI cost. |
| C++ | Inference kernels | Via existing runtimes | Already used inside Ollama / llama.cpp / MLX. |

**Decision:** Remain Swift-first. Hybrid only if measured benefit exceeds maintenance cost.

## 2. Local Inference Engines (Apple Silicon, late 2026)

| Engine | Status on Mac | Strengths | Weaknesses | Recommendation |
|--------|---------------|-----------|------------|----------------|
| Ollama (v0.40+) | Mature | Easy model management, OpenAI-compatible API, now uses MLX for supported architectures by default | HTTP process boundary | **Current production path** — keep |
| MLX / mlx-swift | Excellent | Purpose-built for unified memory, Neural Accelerator use on M3+, lower latency, in-process possible | Model format specific, still evolving Swift bindings | **Future in-process path** for latency-critical chat |
| llama.cpp (Metal) | Excellent | Widest model support (GGUF), mature | Slightly behind MLX on large models | Fallback |
| Core ML | Good for smaller models | ANE utilization, app-store friendly | Poor for long-context LLM generation | Not primary for chat |
| oMLX / Splash / Genie | Specialized | High throughput for agents | Additional dependency | Monitor |

**Sources:** Ollama release notes (MLX default for supported models Sep 2026+), Apple ML research on MLX, community benchmarks (M4/M5 Max ~90-145 tok/s on mid-size models with 4-bit).

**Decision:** Stay with Ollama HTTP for reliability and model ecosystem. Plan optional in-process MLX provider for TTFT-sensitive paths once mlx-swift bindings are production-stable. No paid APIs without explicit approval.

## 3. Model Ecosystem Recommendations (roles)

- **General / Fast response:** Qwen3-8B or Gemma-4-E2B class (4-bit) via Ollama — good balance.
- **Complex reasoning / Coding:** Larger Qwen3 / DeepSeek-class when memory allows; route only when intent classifier detects complexity.
- **Vision / Screen understanding:** Keep ScreenCaptureKit + optional VLM (Qwen-VL class) for semantic understanding; AX remains primary for structured UI.
- **Embeddings / Rerank:** Local small models or Apple's Accelerate/CoreML where possible.
- **Speech:** Current Whisper CLI + Fish/Kokoro is acceptable; monitor native Speech framework improvements.

## 4. Visual / UI Technologies

- SwiftUI + Liquid Glass materials (macOS 26 / Tahoe style) — already used via custom GlassSurface.
- Reference image is a high-fidelity dark holographic dashboard with central globe, status cards, live view, and quick actions. Closest native implementation: continue custom glass panels + OrbVisualizerView, refine spacing, typography, and glow to match reference more closely.
- Avoid heavy custom Metal for UI unless needed for the globe animation.

## 5. Rejected or Deferred

- Full rewrite in another language: no measured benefit.
- Immediate switch away from Ollama: unnecessary disruption.
- Cloud APIs by default: violates local-first and requires user approval for cost/privacy.

## 6. Next Engineering Actions

1. User runs consolidated diagnostic (chip, memory, Ollama version, model list).
2. Measure current chat TTFT and voice latency on actual Mac.
3. Prototype optional MLX in-process path behind feature flag if benchmarks show clear win.
4. Refine UI to reference image fidelity.

**Verification status:** Research based on public 2026 sources. Actual Mac performance NOT YET MEASURED.
