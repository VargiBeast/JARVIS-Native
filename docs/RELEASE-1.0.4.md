# JARVIS Native 1.0.4 — Desktop HUD & remote communication

- Open Desktop HUD from the main or menu-bar menu. It contains a voice-reactive orb, live Mac metrics, fresh iPhone battery reports, optional Apple Music status, a composer and a Call me button. Window position and pin/compact preferences are saved. The dashboard can remain open independently of the main chat.
- Floating contextual and generated panels have actual window title bars for dragging and resizing across displays. Positions are remembered. The in-deck result card can be detached with its Float button; approvals stay in the main interface.
- Say “JARVIS, call me” or “can you call me?” and confirm the outbound call. Remote communication adds PIN-protected, turn-based incoming and outgoing calls and two-way SMS through a signed Twilio HTTPS webhook tunnel and local Ollama. A confirmation-gated Send SMS button is available in Settings.
- [Phone and SMS configuration](https://github.com/VargiBeast/JARVIS-Native/blob/main/docs/REMOTE-COMMUNICATION.md) requires your own Twilio number, tunnel, Python 3 and local model. Carrier charges may apply.
- Update from 1.0.3 using Check for Updates → Update & Restart; the verified DMG remains available as fallback. Settings remain under the same application identifier.

The release pipeline checks signed-webhook routing using fixtures, Swift tests and package checks. Real provider calls, actual microphone delivery, visual drag behavior and in-place updater relaunch must be checked on a physical Mac. Current builds without Apple signing credentials remain ad-hoc signed.
