> Historical design record from before this development pass. For current behavior, limits and verification use the [roadmap](ROADMAP.md), [architecture](ARCHITECTURE.md) and [verification record](VERIFICATION.md).

# Testing Strategy — J.A.R.V.I.S. Native

## Environment Reality

| Environment | What can be verified |
|-------------|----------------------|
| Linux CI / current agent environment | Documentation and source review only; the current environment has no Swift toolchain or macOS SDK |
| Developer Mac (Xcode) | Full build, unit + integration tests, UI previews |
| User’s Apple Silicon Mac | Permissions, ScreenCaptureKit, AX, real voice, real computer control, packaging |

**Rule:** Never report a macOS-specific feature as “working” until it has been exercised on a real Mac with the required permissions.

## Test Layers

### 1. Unit tests (Swift Testing / XCTest)
- `JARVISCoreTests`: assistant transitions, backend labels, lifecycle classification, metrics formatting/capacity validation, activity/task summaries, cancellation/errors, and identity values
- Intelligence: Ollama request construction and NDJSON decoding, provider/model availability mapping, profile options, in-memory conversation lifecycle, streaming, errors, Stop, and generation supersession using a deterministic mock provider
- Memory: temporary SQLite initialization/migration/reopen, ordered conversation persistence, message and memory CRUD, FTS5 synchronization/search, 30-day retention, legacy import/deduplication, and timer/performance calculations
- ImaginationEngine: strategy ranking, prediction, compare logic
- TaskEngine state machine transitions and cancellation
- WorldModel updates and staleness
- Planner decomposition (deterministic fixtures)
- MemoryEngine migrations and retention rules
- Configuration validation

Pure-logic tests must pass on any platform that can compile their targets. Run the package tests on macOS with `swift test`; `swift build` verifies the full native package.

The standard intelligence tests do not require Ollama. A live Ollama streaming check is an opt-in integration test and must use a locally installed model.

### 2. Integration tests (Mac only)
- OllamaProvider streaming against a live Ollama instance
- ComputerEngine open-app + verify-frontmost with Accessibility granted
- ScreenCaptureKit capture start/stop and frame delivery
- VoiceEngine capture → STT → TTS round-trip (with fallbacks)
- End-to-end “Open Calculator and verify” task

### 3. UI / snapshot tests
- Design-system components
- Orb state rendering (idle / listening / thinking / speaking / executing / error)
- Sidebar navigation

### 4. Manual verification checklist (user Mac)

Required before any “feature complete” claim:

- [ ] Application launches from Finder / Xcode
- [ ] Backend (Ollama) detected or graceful degradation shown
- [ ] Text conversation + streaming response
- [ ] Stop / interrupt cancels speech and active task
- [ ] Live View shows real screen (permission granted)
- [ ] Accessibility inspection of a standard app (Calculator, TextEdit)
- [ ] Memory persists across restart
- [ ] Settings changes persist
- [ ] HUD (when implemented) shares the same state
- [ ] Clean shutdown

## Continuous Integration Goals

- Linux CI: documentation + pure logic unit tests
- macOS CI (when available): build + unit + selected integration tests that do not require interactive permissions

## Honesty Rules

- “Implemented” = code exists
- “Unit-tested” = automated tests pass
- “Built with Xcode” = successful archive or run on Mac
- “Verified on Mac” = manual or automated test with real permissions and hardware

A feature that is only “implemented” is not yet complete.
