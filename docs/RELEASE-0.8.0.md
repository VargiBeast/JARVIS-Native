# JARVIS Native 0.8.0 — Cinematic Mac preview

- The startup constructs the live orb, releases a spherical burst outward from it, and reassembles into the command deck.
- Native-resolution Metal particles use an adaptive GPU budget, with Efficient, Adaptive and Ultra profiles and optional radial streaks. Actual frame rate depends on display, GPU and other workload.
- Chat remains available directly from the deck; the separate conversation view is optional.
- Settings retain AI provider, local Ollama model and endpoint, performance profile, fast model, voice configuration, cloud voice consent, ambient preferences and cinematic controls. Credentials remain in Keychain; sensitive screen/camera and execution permissions are not silently restored.

## Install

Choose the DMG for your Mac's architecture, open it, then drag JARVIS.app into Applications. Quit any older copy before replacing it. ZIP is an alternative; the SHA-256 file verifies both downloads.

This is an ad-hoc-signed developer preview, not an Apple-notarized release. macOS may block it or request permissions again after an update. Review the source and verify the checksum before installing. Do not disable Gatekeeper system-wide. The versioned installer retains the bundle identifier and local preferences.

Requires macOS 14+. The preview release cross-compiles for Apple Silicon (arm64) using an Intel macOS runner and verifies the Mach-O architecture before packaging. XCTest/Swift Testing executes natively on the Intel runner; actual arm64 runtime and GPU behavior require an Apple Silicon Mac. Intel Mac owners can build locally. Ollama/models and any optional speech services still require their documented setup. No API keys are packaged with the app.

## Verify / package locally

On a Mac with full Xcode installed: `bash scripts/distribute-mac.sh`. The ZIP, DMG and checksum appear in `dist/`. For Developer ID signing and notarization, see `docs/M74.md`.

Automated publishing requires successful Mac tests and packaging. GPU timing, physical device connections and the exact visual appearance still need on-device acceptance.
