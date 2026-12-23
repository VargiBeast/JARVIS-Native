# JARVIS Everywhere

The iPhone companion can send a free-speech or typed request to the paired Mac. The Mac Studio does the work and returns an authenticated reply. Apple Watch and AirPods use the iPhone microphone and speaker; they do not pair with the Mac directly.

## Local network

1. Pair the companion with the existing one-device enrollment key.
2. On the Mac, enable **Settings → Devices → JARVIS Everywhere**.
3. On the iPhone, type or dictate a request and tap **Send to Mac**.

The voice channel uses Bonjour `_jarvis-voice._tcp`. Payloads are AES-GCM sealed with the same pairing secret as battery reports, with a distinct authenticated-data tag so a battery packet cannot be replayed as a command. The Mac listener accepts local connections only.

## Remote path

No new cloud service is added. For use away from home, put the Mac and iPhone on the same user-provided overlay network, such as Tailscale or another WireGuard mesh the owner already runs. Bonjour may not cross that overlay; in that case enter the Mac's overlay address in a later companion build, or keep both devices on the home LAN through the overlay's subnet route. Do not expose the voice port to the public internet.

## Limits

- The iPhone app must be in the foreground to send a request.
- A suspended Mac app cannot answer.
- Hardware speech, Watch and AirPods routing need a real-device check.
