# Private phone access to JARVIS (no Twilio)

This uses the same local Ollama model already installed on your Mac. It is an optional alternative to carrier calling and SMS: messages and device speech over a private internet connection, rather than a cellular number. Tailscale's Personal plan is free for personal use under its [current terms](https://tailscale.com/pricing). Normal mobile-data charges may apply. No paid JARVIS API, Twilio account, or Apple developer account is needed.

1. Install [Tailscale](https://tailscale.com/download) on your Mac and iPhone. Sign in to your own private tailnet on both devices.
2. Enable HTTPS certificates for your tailnet if prompted. On the Mac, run `tailscale serve --bg 8766` (see [Tailscale Serve instructions](https://tailscale.com/docs/reference/tailscale-cli/serve)). If the command isn't available, follow the Tailscale macOS CLI setup for your installed variant. Copy the resulting HTTPS address ending in `.ts.net`. Use **Serve, not Funnel**. Never publicly expose the port or Ollama.
3. Open JARVIS → Settings → Phone calling → Private phone. Enter that HTTPS address (no trailing path), confirm your trusted Python 3 executable (for example a locally installed Homebrew Python), and choose **Save & start**. Keep JARVIS and local Ollama running on the awake Mac.
4. On iPhone, connect Tailscale, open the HTTPS address in Safari, and paste the access key from Mac settings into the private web interface. You can add the page to your Home Screen. The key is not saved in the page or URL; enter it again if the page reloads.
5. Type or use iPhone keyboard dictation, send, and tap **Speak latest reply** for device text-to-speech. This is turn-based, not a real phone call or background-ring service. The device/system may choose how dictation or speech synthesis is processed; the submitted prompt goes only to the Mac's local Ollama model.

The Mac service binds to loopback port 8766; the private HTTPS address and high-entropy bearer key must match. The token is stored in Keychain; rotate it if shared, and disable the service when not needed. No public endpoint, carrier network, history storage, remote desktop tools, or private personal-data access is provided. Chat history is kept in the current page's memory; clear it when finished. Local server status does not verify external reachability. Normal Mac sleep, network, and model availability limitations apply.

For an actual phone number and native incoming calls/SMS, the existing [Twilio option](REMOTE-COMMUNICATION.md) is still available and generally has carrier fees.
