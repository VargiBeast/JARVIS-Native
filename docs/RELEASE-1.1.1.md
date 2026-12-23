# JARVIS Native 1.1.1 — phone reliability hotfix

Includes all features of [1.1.0](RELEASE-1.1.0.md), plus:
- Separates registration, incoming message, outgoing SIP delivery, local Ollama, call and RTP counters in Phone calling settings.
- Handles plain SIP messages and basic CPIM text with strict authorized-account validation. Accepts follow-up messages immediately after PIN authorization, acknowledges local AI work, reports missing Ollama models, and supports an authenticated “call me back” message.
- Waits for active audio media after call confirmation, accepts early keypad PIN digits, retries media attachment until timeout, and reports speech/media failures rather than silently swallowing them.
- Uses local system speech WAV output and local Whisper. Finds standard installed Whisper paths; includes an explicitly run, checksum-verified free multilingual model setup command. A diagnostic call can connect even if recognition is not configured.
- Removes the stale duplicate desktop call cooldown and isolates the loopback control port for reconnects. The helper still requires the authorized SIP identity, PIN, TLS and SRTP. It never sends audio to a paid or cloud AI endpoint.
- Regression tests exercise the actual JARVIS SIP bridge using two local SIP endpoints (plain and CPIM text, PIN, local-reply fixture, two-way RTP, outgoing callback, hang-up), plus Mac-generated system-speech PCM. Local recognition/model fixture tests do not replace live device/provider verification.

The phone feature is free internet calling and messaging between Linphone SIP accounts, not carrier calling/SMS. Encrypted LIME/group chat is not supported. [Complete setup and diagnostic instructions](PHONE-CALLING.md).

Real iPhone media routes, Linphone public-provider delivery, device speech model performance, and Apple privacy permissions still require device testing. The release workflow publishes only after its checks pass.
