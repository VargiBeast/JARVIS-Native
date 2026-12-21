# M5 Unified Intelligence — Chat is the control plane

## Principle

J.A.R.V.I.S. is **one** assistant. Computer control is a **capability**, not a separate product surface.

The user types or says:

> Open Chrome.

in the normal conversation. The same pipeline that handles chat routes the request, plans, acts (when allowed), verifies, and answers **in that conversation**.

## Flow

```
User message (chat or voice transcript)
  → IntentClassifier
      → conversation → Ollama stream (existing)
      → computerControl / screenObservation → AutonomyOrchestrator
  → Progress lines in the same assistant message
  → Final natural-language result in the same chat
```

## Key components

| Piece | Role |
|-------|------|
| `IntentClassifier` | First-pass routing (apps, verbs, safety) |
| `ApplicationCore.sendMessage` | Unified entry; no second assistant |
| `AutonomyOrchestrator` | Observe → imagine → plan → act → verify |
| `AppLaunchResolver` | Map "Chrome" → bundle id / launch |
| `ComputerView` | Optional diagnostics only |

## Permissions & safety

- Low-risk opens (e.g. Chrome) execute when `computerControlEnabledPreference` is true (default).
- Destructive / external actions require approval (`approve` in chat).
- Accessibility still required for rich UI perception; app launch works via NSWorkspace.
- Never claim success without verification.

## Voice

Voice STT already calls `ApplicationCore.sendMessage(transcript)`. Computer control therefore works from voice with no separate path.

## Manual check

```bash
cd ~/JARVIS-Native && git pull && swift build && swift test --filter ChatComputerIntegrationTests && swift run
```

In chat: `Open Chrome` → expect plan/execute + reply in the same thread.
