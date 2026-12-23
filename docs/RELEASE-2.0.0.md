# JARVIS Native 2.0.0 — Awareness pre-release

This is a **pre-release**. It is not marked latest. The in-app updater offers it only when **Include pre-releases** is on. That setting now defaults to off, so a stable 1.3.0 install is not offered 2.0.0 automatically.

## What changed

- **Awareness.** JARVIS can speak up without being asked when a meeting is about to start, memory or disk is critically high, the paired iPhone battery is low, or the same failure repeats. Yes runs the existing agent. No declines. “ikke nå” / “not now” snoozes. Meetings, screen sharing, quiet hours and rate limits keep it quiet. Learning is local, visible and resettable.
- **Memory.** Matching long-term notes are recalled by relevance. Conflicts keep the newer note. A privacy switch restores per-note approval. The memory view stays editable.
- **Agent recovery.** Multi-step work records postconditions and can undo a reversible earlier step when a later step fails.
- **Speed.** Local interpretation is benchmarked in CI. End-of-speech to first spoken word still needs a Mac Studio measurement; the target is under 1 second with local models.
- **JARVIS Everywhere.** A paired iPhone can send an authenticated request to the Mac on the local network and wait for the Mac's answer. Watch and AirPods use the iPhone. Remote use is documented with a user-provided overlay such as Tailscale. No new paid cloud service.
- **Updates.** Pre-releases are opt-in. Stable signing and notarization paths from 1.3.0 remain.

## CI-verified vs hardware

CI compiles the Mac and iPhone targets, runs the awareness, memory, recovery and speech tests, and packages the app. Physical microphone latency, Focus detection, Accessibility undo, iPhone/Watch/AirPods routing and idle power need the checklist in [V2-HARDWARE-TEST-PLAN.md](V2-HARDWARE-TEST-PLAN.md).

## Known limitations

- Focus mode is not read from the system Focus API yet; meetings, screen sharing and quiet hours are the quiet signals that are implemented.
- Awareness currently samples on a 45-second timer rather than every calendar or metrics event.
- The under-1-second spoken latency target is not proven on hardware in this pre-release.
- Everywhere requires the iPhone app in the foreground and the Mac app running.
- Builds stay ad-hoc unless the owner has added the signing secrets.
