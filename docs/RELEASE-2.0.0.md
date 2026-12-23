# JARVIS Native 2.0.0 — Awareness

The newest public version before this one was 1.2.1. Versions 1.2.2 and 1.3.0 were prepared but never published, so 2.0.0 includes their work too.

## New

- **Awareness.** JARVIS can speak up when a meeting is about to start, memory or disk is critically low, important mail is waiting, the paired iPhone battery is low, or the same failure keeps repeating. Say **yes**, **no** or **not now** / **ikke nå**. Each situation is offered once, then left alone for three hours.
- **Meeting briefs.** Say yes before a meeting and JARVIS prepares a short brief from your calendar.
- **Catch me up.** “Catch me up” or “hva har jeg gått glipp av” sums up the rest of today, unread important mail and waiting reminders.
- **Undo that.** “Undo that” or “angre” restores a file JARVIS just trashed or renamed, or closes an app it just launched.
- **Clipboard help.** “Summarize my clipboard” or “oversett utklippstavlen” uses the local model only. Clipboard content marked private by a password manager is not read.
- **Norwegian timers and reminders.** “Sett en timer på 10 minutter”, “minn meg på å ringe mamma om 20 minutter”.
- **JARVIS Everywhere.** A paired iPhone can send a request over the local network and receive the Mac's actual answer.
- **Free speech and Teach Mode.** Norwegian, English and mixed requests, plus skills you teach by showing.
- **Memory.** Matching long-term notes are recalled by relevance. The newer note wins a conflict, and a privacy switch restores approval per note.
- **Sound.** A new generated soundscape and startup.

## Safer

- The emergency stop, preview mode and the computer-control switch now cover every Mac action, including skills and undo.
- The AI model can add a confirmation but can never remove one. Shell commands that do more than read always ask first, and the question shows exactly what will run.
- Deleting or renaming needs one exact file name. JARVIS no longer picks a similar one.
- Skills stop before buttons such as Send or Delete.
- An unanswered confirmation or offer expires, so a later “yes” cannot trigger it.

## Faster

- Simple requests start immediately instead of waiting for the AI model.
- Long command output can no longer freeze the agent, and slow commands stop after 30 seconds.
- Less background work: no polling without pending jobs, and Awareness reads nothing during quiet hours.

## Known limitations

- System Focus modes are not read. Calendar meetings, JARVIS screen sharing and quiet hours keep Awareness quiet.
- Awareness checks about every 45 seconds, so an offer can come slightly late.
- Everywhere needs the iPhone app open in the foreground and JARVIS running on the Mac.
- Builds are ad-hoc signed unless signing secrets are configured. macOS may block the first launch and ask for permissions again after an update.
- Microphone latency, Accessibility control and iPhone pairing are checked on real devices with the [hardware test plan](V2-HARDWARE-TEST-PLAN.md), not in CI.
