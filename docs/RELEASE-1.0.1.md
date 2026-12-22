# JARVIS Native 1.0.1 — In-app automatic update preview

Install this release once using the DMG (or the existing 1.0.0 installer-opening update flow). Drag JARVIS into a writable Applications folder and launch it.

## New updater

- Automatically checks the official GitHub Releases feed at launch and every 15 minutes while running (subject to the same rate limit). Checks are on by default and can be disabled in Settings.
- A separate update window announces a newer compatible published version. Choose Later or Update & Restart. Manual checks are available in Settings and both menus.
- Shows actual download percentage, then verifies expected byte count and SHA-256 against GitHub's release metadata.
- On explicit approval, verifies the application bundle identifier, version, architecture and code signature and checks that a previously Developer ID-signed app retains its signing team. Stages the replacement in a private directory on the same filesystem.
- Saves conversation writes and quits. An external helper replaces only JARVIS.app, launches it and waits for a startup receipt before deleting its backup. On an unconfirmed launch, the helper restores the original if no JARVIS process is running; otherwise it retains the backup for recovery.
- The installer never deletes the user's settings, conversation database or Keychain. No admin escalation or quarantine removal.
- If the app is on a DMG, in Downloads, in a development directory, or in an unwritable folder, the verified DMG remains available for manual installation.

## Verification and limitations

GitHub publishes the Apple Silicon DMG and ZIP only after strict Swift tests, packaging and checksum validation. macOS 14 or newer is required. This preview is ad-hoc signed and not Apple-notarized. The updater trusts the official HTTPS repository's asset digest, not an independent release-signing key; a future public distribution should use Developer ID signing, notarization, and independently signed updates. Gatekeeper may require separate approval or manual installation.

Before promoting to stable, test a real upgrade from 1.0.1 to a subsequent published release on Apple Silicon, including download cancellation, interrupted downloads, rejected assets, restart, preserved preferences/memory and recovery if the new app fails to launch. In a failed update the hidden .jarvis-update-* directory next to JARVIS.app holds install.log and any retained backup.app. Quit JARVIS before restoring a backup; do not overwrite user data.

Only the release feed and installer are requested from GitHub. Conversation or device information is never uploaded for updates. A source commit by itself is not an update: the workflow must publish a newer versioned release with the correct architecture and digest.
