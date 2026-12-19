# Building J.A.R.V.I.S. Native on macOS

**Environment note:** This repository was authored from a Linux environment. No Xcode build was performed. You must build on an Apple Silicon Mac with Xcode 15+ (macOS 14+ SDK).

## Requirements

- macOS 14 Sonoma or later
- Xcode 15 or later
- Apple Silicon recommended

## Option A — Open as Swift Package (fastest)

1. Clone the repository:
   ```bash
   git clone https://github.com/VargiBeast/JARVIS-Native.git
   cd JARVIS-Native
   ```
2. Open in Xcode:
   ```bash
   open Package.swift
   ```
3. Select the **JARVIS** scheme and a **My Mac** destination.
4. Press **⌘R** to build and run.

SwiftPM will produce a command-line style executable that launches the SwiftUI window.

## Option B — Create a proper .app target (recommended for later packaging)

1. In Xcode: **File → New → Project → macOS → App**.
2. Product Name: `JARVIS`, Interface: SwiftUI, Language: Swift.
3. Delete the default `ContentView.swift` / `App` files Xcode created.
4. Add all files under `Sources/JARVIS/` to the new app target (drag into the project navigator, check the app target).
5. Set minimum deployment to macOS 14.
6. Build and run (⌘R).

Later phases will convert this into a full signed `.app` bundle with entitlements for Accessibility, Screen Recording, and Microphone.

## What you should see

- Dark window with permanent left sidebar (Home selected).
- Central holographic Earth / energy orb (visual only).
- Right-side Live View panel marked **Not implemented**.
- Bottom input bar (disabled — visual foundation only).
- Clicking sidebar items switches between Home and the other placeholder screens.

## What is intentionally not present

- No Python process
- No Ollama / model calls
- No real screen capture
- No voice recognition or TTS
- No message sending

## Troubleshooting

- If the window is blank, ensure the scheme is **JARVIS** and the destination is **My Mac**.
- If Swift version errors appear, use Xcode 15.2+ with Swift 5.9+.
