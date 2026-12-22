# JARVIS Native 1.0.2 for Apple Silicon

Requires macOS 14 or later. Download **JARVIS-1.0.2-arm64.dmg**, quit JARVIS, drag the app into Applications and launch it there. Existing settings and conversation storage use the same app identity. The source build requires Xcode. The iPhone companion is built separately.

- Configure Twilio directly in **Settings → Phone calling**. The Mac stores the details in Keychain. **Check connection** checks the sending number without placing a call. **Test call…** asks for confirmation and can incur charges. Calls play one greeting. [Setup and troubleshooting](https://github.com/VargiBeast/JARVIS-Native/blob/v1.0.2/docs/PHONE-CALLING.md)
- Explicit phone commands take priority over an attached camera. Error messages explain common provider rejections. A pending call blocks duplicate requests, and the cooldown survives relaunch.
- Includes automatic GitHub release checks, download progress and Update & Restart for writable Applications folders. Manual installation remains available.
- The release workflow supports Developer ID signing and notarization when configured. Check the signing statement above. [Mac distribution](https://github.com/VargiBeast/JARVIS-Native/blob/v1.0.2/docs/MAC-DISTRIBUTION.md)

The automated suite uses simulated Twilio responses. Real carrier delivery, device permissions, iPhone background scheduling, voice quality, visual performance and full in-place relaunch require device testing. A successful build cannot establish those results.
