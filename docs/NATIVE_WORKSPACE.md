# JARVIS native workspace preview

This branch replaces the default home dashboard with a dark cyan, audio-reactive assistant. Other tools remain in the top-right menu. The orb uses measured mic RMS and AVAudioPlayer meters for Fish/Kokoro playback; system speech has a status glow, not a measured output waveform.

## Run and verify on macOS 14+
Use `swift test`, then `swift build` and `scripts/package-mac.sh`, following BUILD.md for launch. Native permissions and real playback require a Mac and actual provider credentials.

### Fish Audio
In Settings, save the API key in Keychain, select Fish Audio as primary, select the voice ID and model, enable **Allow Fish Audio (remember consent)**, then use **Test selected voice**. Check the displayed engine and error if it fails. Existing environment overrides remain supported. The consent toggle starts off until a user enables it. Never publish tokens. The configured model/account may incur charges.

### Native workspace
- "Put up my recent emails" opens a floating Mail panel.
- "Only unread", "Show all emails", "Open the second email", "Make it bigger", "Refresh", "Close that panel" operate on visible panels.
- "Show my calendar" reads events for the next seven days.

Mail defaults to direct Gmail OAuth (see GMAIL.md). Apple Mail remains available from the Mail panel menu; its read-only script requests recent inbox messages, not the entire mailbox, and requires Automation permission. Calendar uses EventKit and requests full access because read access is required. Neither provider writes or sends data. Email contents and event details are rendered as inert text, not instructions for the agent. No private records are persisted by the workspace. Window frames and unread preference are persisted. The first version uses a typed intent parser and row component, not model-generated arbitrary Swift code. Future general UI plans should be validated against allowlisted component schemas and bound to typed provider data, with no shell or network action supplied by generated UI.

### Call your phone
Configure a Twilio voice-enabled number, your own verified phone number in E.164 format and valid Twilio account credentials in the app launch environment. Variables: `TWILIO_ACCOUNT_SID`, `TWILIO_AUTH_TOKEN`, `JARVIS_CALL_FROM`, `JARVIS_CALL_TO`. Never place them in a commit or chat. Finder does not inherit shell environment; launch the packaged executable from a trusted environment. For example, set these securely in your local shell, then launch the executable inside the app bundle directly as described in BUILD.md.

Say "Call my phone", review the number and accept the confirmation. The app submits one call request; the provider's standard speech engine reads a fixed greeting. There is a one-minute cooldown; no automatic retry, recording, or arbitrary phone target. An accepted API call does not prove that the recipient answered. This is not yet a two-way AI call or Fish voice on the phone; those need a separately secured media-stream backend.

### Validation
- Confirm Fish output engine and hear the selected voice; verify cancellation and repeated responses.
- Test denied OS permissions, empty mail/calendar data, and refresh while a panel is open.
- Verify no mail content is sent to the model or persisted by the panels.
- Verify phone confirmation cancellation, missing credentials, call rejection, and cooldown.
- Verify home layout on small and large windows and Reduce Motion.
