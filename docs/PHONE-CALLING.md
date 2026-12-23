# Free JARVIS phone calling and messaging

JARVIS now uses the [Linphone Free SIP Service](https://subscribe.linphone.org/) instead of Twilio or a Tailscale browser page. Calls and messages between SIP accounts use Wi-Fi or mobile data; they do not send carrier SMS or dial a normal telephone number. Linphone's free service has no uptime guarantee. Normal data charges may apply.

## One-time setup

1. Install [Linphone on iPhone](https://apps.apple.com/no/app/linphone/id360065638). Create a free individual account in the app; use it for your phone. Create a second free account for your JARVIS Mac through [Linphone registration](https://subscribe.linphone.org/register/email). Activate each account as instructed by Linphone. Do not share the Mac account password.
2. On the Mac, keep Ollama installed and choose an installed local model. Install Homebrew and Xcode Command Line Tools if not already available. Install the open-source SIP and Whisper prerequisites:
   ```sh
   brew install swig openssl@3 python@3.12 whisper-cpp
   bash /Applications/JARVIS.app/Contents/Resources/setup-sip.sh
   ```
   The setup script builds the official PJSIP 2.17 Python binding in `~/.local/share/jarvis-sip/venv`. It downloads source and tool dependencies; it requires no SIP credentials or payment. This may take several minutes. If the app is in your home Applications folder, use that path. The user-installed PJSIP library is GPL-licensed; it is not bundled in the JARVIS release.
3. **Easier voice setup in v1.1.1:** choose Copy free Whisper setup command in Phone calling settings, then paste it into Terminal. It uses Homebrew if needed, downloads a checksum-verified multilingual base model (~148 MB), and lets the phone bridge discover it automatically. Reconnect after setup. Alternatively, in JARVIS Voice settings, configure the local Whisper executable (`/opt/homebrew/bin/whisper-cli` on Apple Silicon) and an installed model. If you have no model, download one from the [official whisper.cpp model collection](https://huggingface.co/ggerganov/whisper.cpp), such as `ggml-base.bin`, and set its actual local path. Voice calls require this local model. Messaging works without Whisper.
4. Open **Settings → Phone calling**. Enter the JARVIS Linphone username and password, your phone's Linphone username, and a private 6–8 digit keypad PIN. Leave the default SIP Python path if setup used the default. Choose **Save & connect**. The credentials are stored in Keychain. The status must show registered before trying a call. Keep JARVIS and the Mac awake.
5. In Linphone on iPhone, add `sip:JARVIS_USERNAME@sip.linphone.org` as a contact. Enable notifications and choose SRTP media encryption if necessary. JARVIS requires encrypted audio and certificate-verified TLS signalling. Use basic one-to-one SIP text chat rather than encrypted/group chat features.

## Use it

- **Call JARVIS:** tap the contact's audio-call button, then enter your PIN on the in-call keypad. Speak after the prompt and wait for a pause or press # to finish. JARVIS transcribes with local Whisper, answers with local Ollama, and reads replies using the macOS voice. This is turn-based, not simultaneous full-duplex AI.
- **JARVIS calls you:** say “JARVIS, call me” on the Mac, confirm, and answer in Linphone. Enter your PIN. An accepted SIP call request is not proof your phone rang; iOS notification settings and the provider must cooperate.
- **Message JARVIS:** send `PIN 123456` (replace with your actual PIN) in the basic SIP chat to authorize a one-hour session, then wait for the access confirmation and send ordinary messages. You can send **call me back** after authorizing the chat to request a call to your approved account. This PIN message may remain in your Linphone history, so delete it after authorization. Avoid sensitive information. JARVIS only accepts requests from the exact approved SIP identity.
- **JARVIS sends a message:** type it in Mac phone settings, select Send and confirm. There is no carrier SMS fee. SIP acceptance is not proof of delivery.

## If registration succeeds but calls or messages fail

1. In **Phone calling → Phone connection diagnostics**, look at Incoming, Outgoing, AI, Call and Audio separately. Registration alone is not a delivery or audio test.
2. Open the iPhone Linphone app in the foreground. Use the contact's basic one-to-one SIP chat, not a group or LIME-encrypted chat room. Plain text and unencrypted CPIM-wrapped text are supported; no encrypted-chat downgrade is attempted. Send your PIN, wait for confirmation, then send a short question. An authenticated reply request receives a working acknowledgment. If AI reports an unavailable installed model, select an installed local model in JARVIS's AI settings and reconnect.
3. Make a test call. Choose SRTP audio (not ZRTP), and ensure the iPhone audio output is correct. The app waits for an active audio stream before playing speech. You can enter the keypad PIN during or after the greeting. If both RTP sent and received counters stay at zero, the media stream is not carrying packets. If sent rises but received stays zero, try with both devices on the same network, then separately with Wi-Fi/mobile data; the network or provider may be blocking one direction. A rising counter alone does not guarantee the audio was audible on the iPhone.
4. If Whisper files are missing, use the setup command. The test call can still greet you and explain the missing setup after PIN verification. If system speech generation fails, Call diagnostics show that error. An outgoing call attempt may fail at the provider, or the iPhone may require foreground Linphone or notification permission. Wait ten seconds between outgoing attempts.
5. Reconnect after changing your local AI or voice configuration. Do not share the PIN, password, SIP headers or conversation contents; a screenshot of the status lines without account identifiers is sufficient for troubleshooting.

If voice remains offline, confirm the Whisper model is installed and reconnect. Registration errors can mean incorrect credentials, an inactive account, provider authentication changes, or network/TLS incompatibility. Check that a basic audio call and SIP text between two Linphone accounts work first. This software's third-party SIP interoperability with the public Linphone service and iPhone ringing must still be verified on your actual devices.

No remote desktop commands, private records or files are exposed. The SIP helper uses a loopback-only local control port; do not tunnel or expose it. TLS/SRTP protect transport, but the provider may relay communications and SIP identity is not independently guaranteed. Voice is PIN gated; messaging has short PIN-based authorization. Call recordings are temporary local transcription buffers.

**Migration:** v1.0.6 removes the Twilio and Tailscale web phone features. Old credentials are not used. Cancel any paid Twilio number/plan in Twilio directly if you no longer need it, and disable any previously configured webhook or Tailscale Serve endpoint separately. The battery companion is unchanged.

[Linphone service terms](https://www.linphone.org/en/terms-of-use/) · [PJSIP build instructions](https://docs.pjsip.org/en/latest/pjsua2/building.html)
