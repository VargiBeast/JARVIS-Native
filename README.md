# J.A.R.V.I.S. Native

A local-first, voice-reactive macOS assistant built in SwiftUI. One Liquid Glass conversation brings together chat, desktop actions, live context, camera and connected devices.

![Apple SDK verification](https://github.com/VargiBeast/JARVIS-Native/actions/workflows/m7-apple-verification.yml/badge.svg?branch=main)

**JARVIS Native 1.1.0** · [Release notes](docs/RELEASE-1.1.0.md) · [Verification](docs/VERIFICATION.md)


### Intelligence 1.1 — try these requests

- **“Remember that I prefer Notes”**, then **“Recall Notes”**: explicit local long-term notes; recall remains approved per conversation.
- **“Save routine work: open Calendar then open Notes”**, then **“Start work mode”**: saved, revalidated app-launch sequences. Computer control and preview settings still apply.
- **“Prepare everything for my meeting tomorrow”**: a Calendar-backed agenda and preparation checklist.
- **“Draft a reply to the email from Alex”**: uses exactly one matching recent authorized message and local Ollama. If ambiguous, choose a sender or subject. Draft only; no mail is sent.
- **“Remind me in 15 minutes to check the Mac”**, **“Watch Downloads for report.pdf”**, **“Watch this task”**, **“Show tasks”**: local reminders, exact filename watches, and current request completion. Background jobs persist; JARVIS must be running and unlocked to check files or display notices. Cancel by exact task title or cancel all background tasks.
- **“Organize my Downloads folder”**, then **“Apply Downloads plan”**: up to 100 eligible regular files; native confirmation is required before moving into a new categorized folder. Changed files, folders, symlinks, installers and unknown types are skipped.
- **“Help with my screen”**: focus the desired app within three seconds. JARVIS reads a bounded Accessibility snapshot and uses local Ollama to suggest next steps. No continuous monitoring.

Enable important/starred unread Gmail alerts in Ambient settings if desired. Notifications are silent, respect quiet hours, and auto-dismiss unless pinned. Use the orb or **Interrupt and talk** in the desktop HUD to interrupt playback; continuous voice remains explicitly activated and does not listen over its own audio.

## Install the Mac app

On Apple Silicon with macOS 14 or later, download the DMG from [GitHub Releases](https://github.com/VargiBeast/JARVIS-Native/releases). Check the signing statement on the release. An ad-hoc build can trigger a developer verification warning. See [Mac distribution](docs/MAC-DISTRIBUTION.md) for signing and notarization. Quit any running copy, drag JARVIS into Applications, eject the disk image and open the installed app. Intel users can build from source.

JARVIS checks for compatible GitHub releases every 15 minutes while running by default. Use **Check for Updates…** in the menu or **Settings → Software Update**. **Update & Restart** verifies the downloaded installer, stages the app and relaunches it. A writable Applications folder is required for replacement. The settings panel also controls automatic checks and previews. GitHub's release digest checks the download against the repository. It does not establish Apple notarization.

## Build from source

Requirements: macOS 14+, full Xcode 16+ and Swift 6. Xcode 26/macOS 26 or newer enable native Liquid Glass where available; earlier versions use translucent materials.

```sh
git clone https://github.com/VargiBeast/JARVIS-Native.git
cd JARVIS-Native
bash scripts/run-m7.sh
```

Already cloned? Quit JARVIS, then run:

```sh
cd ~/JARVIS-Native
git switch main
git pull --ff-only origin main
bash scripts/run-m7.sh
```

The launcher builds and opens a fresh development bundle. It prints the commit, version and bundle path. See [build and acceptance](BUILD.md) for backups, permissions and testing before release.

## Cinematic command deck

JARVIS opens with a short, skippable native ignition sequence and a live command deck. The core visibly forms, bursts into GPU-adaptive particles from its own spherical surface, then reforms. Settings offers Efficient, Adaptive and Ultra particle quality and optional motion trails. Its procedural particle core responds to actual microphone and playback levels; Mac traces come from measured CPU, memory and disk samples. The deck displays authenticated phone reports with their freshness and the configured model, voice and activity status. Use **Chat / Deck** in the header to switch views, and **Replay startup** or **Cinematic startup** in the top-right menu. Press **Continuous talk** in the composer to hold a hands-free voice session. JARVIS listens after each spoken reply until you tap End continuous, say 'stop listening', lock your Mac, or encounter an audio error. Your preferred mode is remembered, not the active recording. Reduce Motion skips the intro and pauses particle animation. No service connection or permission is added by the deck.

## One assistant, one conversation

| Ask JARVIS | What it does |
|---|---|
| “Open YouTube and search for MrBeast” | Opens a real search in the default browser. |
| “Open Google and draw a cat” | Plans a drawing, generates original safe vector artwork and opens its own local browser canvas. Editing arbitrary third-party sites is not supported yet. |
| “Show my recent emails” / “Open inbox” | Reads authorized Gmail or Apple Mail and shows the results or inbox in chat. |
| “Make a floating battery and CPU dashboard” | Designs a native panel from actual connected measurements. |
| “What's on my calendar tomorrow?” | Retrieves authorized Calendar events for the requested time range. |
| “What's playing?” | Reads the current Apple Music track if Music is running and access is enabled. |
| “What’s on my screen?” | Reads Accessibility labels from the foreground window; use screen or camera attachments for other visual tasks. |

Enable computer control from the composer and turn off **Preview only** to execute supported actions. Sensitive button presses still require explicit review. The assistant reports browser dispatch separately from webpage verification.

Open **Desktop HUD** from the menu-bar icon for an independent draggable live dashboard. Use the Float button on deck results to detach them into resizable native windows.

## Connect your services

- **AI:** Select an installed Ollama model (default tag `qwen3.5:9b`) in Settings or the top bar. The app never downloads models automatically. Optional Gemini 3.1 Flash-Lite uses your own API key; requests and recent ordinary chat turns are sent to Google. Check provider quotas and billing. Private connected-data panels and mail summarization use local Ollama only.
- **Voice and wake:** Click the orb or microphone. Enable double-clap listening, launch at login and briefings in Ambient settings if desired. Fish Audio, Kokoro and system speech are supported; cloud speech consent is separate from connected-context consent. [Voice setup](docs/VOICE.md)
- **Gmail:** [Connect your account](docs/GMAIL.md). Mail is read-only.
- **iPhone:** [Install and enroll the companion](docs/IPHONE-SETUP.md). Battery/charging reports are encrypted across your local network (Mac can use Ethernet). The companion must be active to guarantee fresh reports.
- **Camera:** Attach a camera via the composer and explicitly start capture. [Camera setup](docs/CAMERA.md). Standalone text-to-image and camera drawings use a local Stable Diffusion-compatible server.
- **Free phone calls and messages:** Open **Settings → Phone calling** and follow the [Linphone SIP setup](docs/PHONE-CALLING.md). Two free SIP accounts, local Whisper and Ollama support incoming and outgoing internet calls, keypad-PIN authorization and two-way SIP messages. No cellular number or paid carrier gateway is used.
- **Memory:** Manage locally stored notes and conversation history through the top-right menu. Recall requires explicit approval. Contextual tool snapshots stay session-scoped.

## Engineering

[Architecture](docs/ARCHITECTURE.md) · [M7 features](docs/M7.md) · [Desktop safety](docs/M5.md) · [Security & privacy](docs/SECURITY.md) · [Roadmap](docs/ROADMAP.md) · [Verification](docs/VERIFICATION.md) · [Performance](docs/PERFORMANCE.md)

SwiftPM has no external Swift package dependencies. The original Python project is not required; optional local voice/image tools are provisioned separately. No claim of unrestricted computer control, permanent iOS background telemetry, or production release readiness is made.
