# JARVIS Everywhere

The iPhone companion can send a free-speech or typed request to the paired Mac. The Mac Studio does the work and returns an authenticated reply. Apple Watch and AirPods use the iPhone microphone and speaker; they do not pair with the Mac directly.

## Local network

1. Pair the companion with the existing one-device enrollment key.
2. On the Mac, enable **Settings → Devices → JARVIS Everywhere**.
3. On the iPhone, type or dictate a request and tap **Send to Mac**.

The voice channel uses Bonjour `_jarvis-voice._tcp`. Payloads are AES-GCM sealed with the same pairing secret as battery reports, with a distinct authenticated-data tag so a battery packet cannot be replayed as a command.

## Away from home

1. Install Tailscale on the Mac and the iPhone and sign in to the same account.
2. In the iPhone app, open **Mac** and enter the Mac's Tailscale name or its 100.x address.
3. JARVIS tries the home network first and then Tailscale.

The Mac listens on TCP port 47811. Every connection gets a one-use challenge, and anything that is not sealed with the pairing key is dropped. Never forward this port to the public internet.

## Missions and approvals

Turn on **Let the enrolled iPhone and Apple Watch approve steps** under Settings → Devices. A yes names the exact step that was shown, and the Mac refuses it if the step has changed. The iPhone asks for Face ID or the passcode first. The Watch holds no key; it goes through the iPhone.

## Limits

- Without a push server, iOS decides how often the app may check for a mission that needs you.
- A suspended Mac app cannot answer.
- Hardware speech, Watch and AirPods routing need a real-device check.
