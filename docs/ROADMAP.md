# Delivery status and roadmap

See [current release notes](RELEASE-1.0.4.md) and [verification](VERIFICATION.md) for the scope of automated and hardware testing.

| Area | Implemented | Next work / acceptance |
|---|---|---|
| Unified UI | One glass chat with inline workspaces, native composable panels, voice-reactive orb and floating desktop panels | Physical Mac visual review, motion, keyboard, resize and accessibility tests |
| AI runtime | Local Ollama and optional Gemini, cancellation, provider health, model routing, constrained semantic desktop planning | Broader semantic intent/reference resolution, planner quality/recovery, performance measurement, expanded providers |
| Memory | SQLite WAL/FTS, thread import, session-approved note recall, conversation persistence | Large-data migration/restart trials, relevance and conflict resolution |
| Desktop control | Preview-first, exact app activation, bounded multi-step app/browser search/drawing plans, reviewed AX presses, verification and emergency stop | Arbitrary third-party site interaction, richer observations/postconditions, general safe multi-action recovery; physical AX tests |
| Live View and camera | Selected window/display capture, OCR, optional vision model, local image generation | Real permissions, hardware, quality and cancellation tests |
| Ambient/voice | Opt-in double-clap, login startup, lifecycle handling, Fish/Kokoro/system speech, optional briefings and quiet hours | Physical microphone/sleep/wake/voice fallback tests, latency and idle power measurement |
| Connected context | Read-only Gmail/Apple Mail, calendar, Mac metrics, configured weather, Apple Music status, AI-designed panels | Semantic importance detection, more integrations, measured panel quality and actionable reminders |
| iPhone | Separate SwiftUI companion, encrypted per-device enrollment, foreground battery/charging updates, expiry and revocation | Real-device setup/reconnect/revocation tests; iOS background reporting remains OS-limited |
| Phone calling | [Keychain setup](PHONE-CALLING.md), connection check, confirmed Twilio call and rejection messages | [Remote voice and SMS](REMOTE-COMMUNICATION.md) use turn-based local Ollama; real carrier and tunnel acceptance pending |
| Distribution | Verified DMG and ZIP, in-app updater, [optional Developer ID signing and notarization](MAC-DISTRIBUTION.md) | Hardware acceptance and end-to-end update verification |

Historical M1–M6 and architecture design records remain in the repository for context, not as current setup guides. No unattended destructive input, self-modifying agent code or automatic model installation is planned.
