# JARVIS Native 1.0.0 — Release candidate

The first major-version candidate brings together the cinematic, voice-reactive command deck, optional full chat, continuous hands-free conversation, temporary native data panels, local-first AI and connected-device tools, and persistent settings.

## In-app updates

Open **Settings → Software Update**, the top-right **Check for Updates…** menu item, or the menu-bar update command. The app queries only this repository's public GitHub Releases list, chooses a newer version for the current CPU architecture, verifies the SHA-256 digest and expected size, and downloads the DMG into Downloads. Press **Download & open installer** when ready. Quit JARVIS, replace JARVIS.app in Applications, and relaunch. The updater does not execute or replace itself; standard macOS quarantine and Gatekeeper remain in effect. The original app bundle identifier and local settings are preserved.

You may enable once-daily launch checks and choose whether to include previews. These choices persist and no chat, model prompts, device context, or credentials are sent to the update endpoint. The first installation of an update-enabled version requires the usual DMG install.

## Other release quality changes

- Continuous talk and its preference remain available from the deck and chat.
- Installer and internal version identity are synchronized; an early release check and automated tests gate publishing.
- Kokoro setup prevents installing PyTorch 2.16+, which removed the TorchScript API its dependency currently uses. Actual local speech still requires installing and caching the documented models.
- Update tests cover numeric version ordering, draft and preview filtering, same-version and wrong-architecture rejection, trusted URL and digest requirements, file-size and checksum mismatch, and preference persistence.

## Install and verification

Download the arm64 DMG (Apple Silicon) or ZIP from [GitHub Releases](https://github.com/VargiBeast/JARVIS-Native/releases), check the provided SHA-256 file, and drag JARVIS into Applications after quitting the older copy. Requires macOS 14+. Intel owners can build locally with `bash scripts/distribute-mac.sh`.

This is an ad-hoc-signed, **not Apple-notarized** release candidate. It remains a prerelease until physical Mac/iPhone acceptance and signing requirements have been met. Automated release publication requires successful strict Swift tests and verified Apple Silicon packaging. Never disable Gatekeeper system-wide. Developer ID signing and notarization remain supported for a maintainer with the required Apple credentials.

### Before promoting 1.0.0 to stable

- Confirm the pinned GitHub Actions test and packaging run succeeded.
- Install the DMG on Apple Silicon, relaunch, confirm provider/voice settings and conversation history persist.
- Verify continuous conversation, stopping, lock/sleep behavior, camera, real microphone/playback, orb FPS and companion battery sync on real devices.
- Test **Check for Updates** against GitHub; since 1.0.0 is the current version it must report no newer compatible installer. A subsequent version should be offered and its digest checked before opening.
- If distributing broadly, build a new Developer ID-signed, notarized version rather than replacing the immutable preview assets. A preview's digest from GitHub authenticates the downloaded bytes relative to the GitHub release, not an Apple Developer ID signature.
