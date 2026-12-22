# JARVIS connected workspace and calling

Main has one dark glass, audio-reactive conversation. History, memory, settings and activity are utilities; connected workspaces open in chat. The orb uses measured mic RMS and AVAudioPlayer meters for Fish/Kokoro playback; system speech has a status glow, not a measured output waveform.

## Run and verify on macOS 14+
Use `swift test`, then `swift build` and `scripts/package-mac.sh`, following BUILD.md for launch. Native permissions and real playback require a Mac and actual provider credentials.

### Fish Audio
In Settings, save the API key in Keychain, select Fish Audio as primary, select the voice ID and model, enable **Allow Fish Audio (remember consent)**, then use **Test selected voice**. Check the displayed engine and error if it fails. Existing environment overrides remain supported. The consent toggle starts off until a user enables it. Never publish tokens. The configured model/account may incur charges.

### Native workspace
- "Show my recent emails" retrieves authorized data into an AI-designed panel; "Open inbox" opens the linked inbox in chat. Request a floating panel to show context on the desktop.
- "Only unread", "Show all emails", "Open the second email", "Make it bigger", "Refresh", "Close that panel" operate on visible panels.
- "Show my calendar today" reads events for the requested date window.

Mail defaults to direct Gmail OAuth (see GMAIL.md). Apple Mail remains available from the Mail panel menu; its read-only script requests recent inbox messages, not the entire mailbox, and requires Automation permission. Calendar uses EventKit and requests full access because read access is required. Neither provider writes or sends data. Email contents and event details are rendered as inert text, not instructions for the agent. No private records are persisted by the workspace. Window frames and unread preference are persisted. The inbox/calendar viewer uses typed rows. Contextual panels use an AI-designed component tree validated against source fact IDs, with no model-provided code, shell or network actions.

### Call your phone
Configure a Twilio voice-enabled number, your own verified phone number in E.164 format and valid Twilio account credentials in the app launch environment. Variables: `TWILIO_ACCOUNT_SID`, `TWILIO_AUTH_TOKEN`, `JARVIS_CALL_FROM`, `JARVIS_CALL_TO`. Never place them in a commit or chat. Finder does not inherit shell environment; launch the packaged executable from a trusted environment. For example, set these securely in your local shell, then launch the executable inside the exact fresh app bundle printed by the build script: `"$app/Contents/MacOS/JARVIS"` (set app to that path first).

Say "Call my phone", review the number and accept the confirmation. The app submits one call request; the provider's standard speech engine reads a fixed greeting. There is a one-minute cooldown; no automatic retry, recording, or arbitrary phone target. An accepted API call does not prove that the recipient answered. This is not yet a two-way AI call or Fish voice on the phone; those need a separately secured media-stream backend.

### Validation
- Confirm Fish output engine and hear the selected voice; verify cancellation and repeated responses.
- Test denied OS permissions, empty mail/calendar data, and refresh while a panel is open.
- Verify only local Ollama receives bounded excerpts for opt-in summarization/panel design; no private context is sent to Gemini or persisted by the panels.
- Verify phone confirmation cancellation, missing credentials, call rejection, and cooldown.
- Verify unified chat layout on small and large windows and Reduce Motion.
