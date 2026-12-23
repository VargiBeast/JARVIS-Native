# JARVIS Native 1.1.0 — Intelligence update

## New in this release

- Persistent local reminders, exact filename watches (24 hours while running), and explicit monitoring of a current request. Status is based on observed results, including failure or cancellation. The desktop HUD exposes the task count and work-mode shortcut.
- Reusable, validated app routines; a starter work routine opens Calendar and Notes. The computer-control enable/preview/verification rules still apply. Direct mixed browser/app sequences can bypass the model where every step validates.
- Explicit natural-language local memory saving and session-approved recall.
- Meeting briefs based on actual Calendar rows, with a practical preparation checklist; local Ollama email-reply drafts from one matching recent message. No email is sent; ambiguous matching requires clarification.
- Preview and confirmed organization of up to 100 regular top-level Downloads files. Never overwrite, delete, or move a directory or symbolic link. A new uniquely named category folder contains the reviewed moves; changed files are skipped. The resulting report lists moves and skips.
- On-demand, bounded Accessibility-label screen help via local Ollama, not a screenshot or background surveillance.
- Optional Gmail important/starred unread notifications, based on actual provider labels and timestamps. Existing Calendar, phone and provider notifications use temporary native glass panels that can be pinned, refreshed or dismissed. Quiet hours and busy-state checks remain in force.
- Interrupt speech or model generation and talk again via the orb or HUD. Spoken requests receive a concise-response hint; the existing installed fast-model routing remains available. This is not full-duplex listening over TTS.
- Existing verified incremental updates now record a successful relaunch receipt; the old application is retained until a launch receipt is written. Update settings show the last confirmed installation.
- Preserves the Liquid Glass interface, local Ollama, SIP/Linphone voice and text, continuous microphone settings and companion enrollment.

## Try it

See the example requests in [the README](../README.md). Connect Gmail and authorize Calendar/Accessibility only for the features you need. Enable proactive Gmail alerts explicitly. Review every file move and generated draft.

## Update and signing

The public release workflow requires portable checks, strict-concurrency macOS tests, Apple Silicon application/DMG/ZIP verification, incremental archive checks, and real SIP loopback tests before publishing. Use **Check for Updates** from a writable Applications installation to receive changed files when the matching base delta is available. A verified full archive is the fallback, installed in place rather than creating another app.

Sparkle has not replaced the existing native updater: a safe migration needs long-lived release-signing keys, an appcast, and verified packaging/signing. Do not use a new random signing identity per release. macOS permission retention depends on the application's stable designated signing requirement, not the updater alone. Ad-hoc releases can still prompt for permission. Developer ID and notarization require the repository owner's Apple Developer credentials.

## Limitations and testing

Reminders and watch jobs require the Mac application to be running; work is suspended on sleep/lock; overdue reminders are retained. The email matcher searches only the recent authorized inbox snapshot (not the entire archive). Gmail alert importance comes from Gmail's existing labels. Screen help is limited to readable AX labels. Routine execution is limited to supported app activations; browser acceptance is not proof of page loading. No unrestricted shell tools, automatic email sending, arbitrary background computer actions or full-duplex microphone capture are introduced.

Physical Mac microphone/audio latency, macOS privacy permissions, real Gmail/Calendar accounts, cross-device SIP calling and iPhone background execution require device/provider tests. No live credentials or devices are required by the CI tests.
