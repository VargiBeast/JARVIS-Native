# Distributing JARVIS for macOS

The signing statement at the top of each GitHub release describes that specific build. An ad-hoc signature does not identify a registered developer. If macOS cannot verify the developer, use a Developer ID signed and notarized release when available. Do not disable Gatekeeper, strip quarantine or ignore malware or damaged-app alerts. A normal downloaded-app confirmation and prompts for microphone, camera or other permissions can still appear after notarization.

## Configure the release runner

The maintainer needs Apple Developer Program access and a **Developer ID Application** signing certificate with its matching private key. In Keychain Access, export that identity as a password-protected .p12. In [GitHub Actions secrets](https://github.com/VargiBeast/JARVIS-Native/settings/secrets/actions), create these repository secrets. Never upload the .p12 to the repository or share credentials in chat.

If Developer ID is not available, generate a persistent self-signed identity once:

```sh
bash scripts/generate-signing-identity.sh "$HOME/jarvis-signing"
```

Then add these repository secrets from that output. Do not commit the `.p12`.

| Name | Value |
|---|---|
| JARVIS_SIGNING_P12_BASE64 | Base64 of `jarvis-signing.p12` |
| JARVIS_SIGNING_P12_PASSWORD | Export password printed by the generator |

A stable certificate keeps the designated requirement the same across versions, which is what lets macOS keep Accessibility, Screen Recording, Microphone, Camera and Automation grants. Ad-hoc signing changes that requirement every build. The first install after switching from ad-hoc to a stable identity still needs permissions granted once.

| Name | Value |
|---|---|
| APPLE_CERTIFICATE_BASE64 | Base64 of the exported .p12. On your Mac, use /usr/bin/base64 -i /path/to/identity.p12 \| pbcopy and paste directly into the secret field. Clear the clipboard afterward. |
| APPLE_CERTIFICATE_PASSWORD | Export password for that .p12 |
| APPLE_TEAM_ID | Apple developer team ID matching the certificate |
| APPLE_ID | Apple Account email used for notarization |
| APPLE_APP_PASSWORD | An app-specific password for that account, created at account.apple.com |

The main-branch packaging step imports the certificate into a temporary keychain, enables Hardened Runtime, signs the app, notarizes and staples it, verifies it, then signs, notarizes, staples and assesses the DMG. Checksums are calculated after stapling. A partial configuration or failed signing step stops publishing. If all five inputs are absent the workflow labels its artifacts ad-hoc signed. No signing identities are needed to run the test suite.

## Publish a version

Update the application version and build in Packaging/Info.plist, Sources/JARVISCore/JARVISIdentity.swift and Companion/project.yml. Add docs/RELEASE-x.y.z.md. The workflow publishes a regular release if Packaging/public-version contains exactly that version. Other versions are prereleases. Existing tags and assets are never overwritten. To ship a notarized replacement for an existing ad-hoc release use a higher version. Check the run, the signing statement and the attached Apple Silicon DMG, ZIP and checksum file before distributing.

For local signing, configure a notarytool keychain profile and set JARVIS_SIGN_IDENTITY and JARVIS_NOTARY_PROFILE before running bash scripts/distribute-mac.sh. No signing secrets belong in tracked files.

[Apple notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)
