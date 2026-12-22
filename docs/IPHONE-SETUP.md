# Connect an iPhone to JARVIS (battery and charging)

No paid API key is needed. A real iPhone is needed for battery readings; the simulator may report unknown battery. Mac and phone must be on the same local network, not necessarily the same access point: a Mac Studio connected by Ethernet is supported. Network isolation/guest Wi-Fi may block discovery.

## 1. Update the Mac app

Quit older JARVIS instances first. In Terminal, run each command on its own line:

```sh
cd ~/JARVIS-Native
git switch main
git pull --ff-only origin main
bash scripts/distribute-mac.sh
```

Open the generated DMG in dist/, drag JARVIS into Applications, then launch it normally. Alternatively, use scripts/run-m7.sh for a development build. If main does not exist locally, run `git fetch origin` followed by `git switch --track origin/main`. Do not run an older app in Applications at the same time.

## 2. Install the iPhone companion from source

Install Xcode with an iOS SDK and connect your iPhone to the Mac by USB (or use a previously paired Xcode wireless device).

```sh
cd ~/JARVIS-Native/Companion
brew install xcodegen
xcodegen generate
open JARVISPhone.xcodeproj
```

In Xcode:
1. Sign in to your Apple Account under Xcode Settings → Accounts if needed.
2. Select the JARVISPhone target → Signing & Capabilities. Enable automatic signing and choose your development team.
3. If signing reports that `com.jarvis.native.phone` is not available to your team, choose a unique bundle identifier.
4. Choose your **physical iPhone** as the run destination. Unlock and trust the Mac if prompted. Enable Developer Mode if iOS requests it.
5. Click Run. Follow any signing/trust prompts shown by Xcode/iOS. No App Store publication is required for local development.

The companion is not bundled into the Mac executable; it must be installed on the phone separately.

## 3. Enroll and verify

1. In JARVIS on the Mac, open the ellipsis menu → Settings → Ambient & connected ecosystem → Connected devices.
2. Turn on **Accept encrypted iPhone battery reports on local network**.
3. Reveal the one-device enrollment key and copy it. Treat it as a credential. Paste it into the iPhone companion's Secure pairing field, then tap **Save pairing key**.
4. Allow **Local Network** access when the Mac or iPhone asks. If denied, enable the app under the respective Privacy & Security settings.
5. Select your Mac from the discovered list. The companion automatically attempts the first report; **Send battery now** is only an optional manual retry. Leave **Automatic background refresh** enabled.
6. Confirm the phone says **Paired · battery confirmed by Mac** and the Mac displays the registered name and percentage. Connect/unplug the phone to test charging state.

Each new phone gets its own key using **Enroll another iPhone**. Settings lists registered devices even after they stop reporting. Remove one device to revoke that key, or revoke all keys. A new installation UUID (e.g. after reinstall) needs a fresh enrollment. An older shared-key credential is migrated to one registered device; re-pair other phones separately.

## 4. Ask for the panel

Say or type:
- "What's my iPhone battery?"
- "Make a floating glass battery gauge with charging status."
- "Compare my iPhone battery with CPU and RAM in a dashboard."
- "Turn that into a compact ring and two columns."

For AI-designed panels using private connected information, start Ollama and select an installed **local** model in JARVIS settings. The model receives a bounded local catalogue and returns a validated presentation tree; actual percentages are sourced from authenticated reports. If no model is available, a source-only fallback is labeled honestly.

## Limitations and troubleshooting

- The companion reports automatically while active, while iOS grants brief transition time, and via opportunistic Background App Refresh. In Settings → General → Background App Refresh enable JARVIS and Wi-Fi. With Low Power Mode, a force-quit app, background restrictions or before first unlock after reboot, refresh may be unavailable. iOS—not JARVIS—decides when scheduled requests run. The requested earliest start is 15 minutes, not a promise. Returning to Wi-Fi resumes reporting when the app is allowed to execute. The Mac marks readings older than 45 seconds stale and keeps the last authenticated percentage, charging state and timestamp until enrollment is revoked.
- Ensure both devices are on the same LAN, discovery is allowed, and the Mac firewall does not block inbound connections for JARVIS. Guest/client isolation and VPN rules can prevent Bonjour discovery.
- If the Mac reports a keychain error, review the actual error, allow Keychain access for the freshly signed app, and try the pairing switch again.
- If authentication fails, revoke the obsolete enrollment, generate a new key and enter it in the companion. Do not share keys or paste them into chat.
- Phone calling is separate from battery reporting, and still requires the existing explicitly configured/verified phone provider and confirmation. Battery enrollment does not authorize calls or control the iPhone.
- Mac/iPhone app installation, battery, sleep/wake and networking need testing on your real devices.
