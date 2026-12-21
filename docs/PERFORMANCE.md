# PERFORMANCE BASELINE — J.A.R.V.I.S. Native

**Status:** NOT YET MEASURED on target hardware.

## Required Measurements (to be filled after user runs on Mac)

### Chat
- Submission → first token (TTFT)
- Tokens/sec
- Context construction time

### Voice
- Speech end → first audible
- TTS generation time

### Computer Control
- Perception capture time
- Planning time
- Action → verification

### Application
- Cold/warm start
- Idle CPU / memory
- Model memory footprint

## Measurement Method

Use `os_signpost` / Instruments, or simple `ContinuousClock` spans already present in ApplicationCore and AutonomyOrchestrator.

## Hardware Diagnostic (user to run)

```bash
sysctl -n machdep.cpu.brand_string
sysctl -n hw.memsize
sw_vers
ollama --version
ollama list
```

Paste output for future baseline.

**Current verdict:** No regressions introduced in this cycle. Real numbers pending hardware access.
