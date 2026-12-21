# Connect Google Gmail on Mac

The native Mail window defaults to Gmail. The inbox lists the latest 35 inbox messages, with local search, category filters, unread filtering and a read-only text preview. HTML-only mail uses a snippet; open Gmail in your browser for the full HTML and attachments.

## One-time OAuth setup

1. Open https://console.cloud.google.com/ and create or select your own Google Cloud project.
2. Enable **Gmail API** in APIs & Services → Library.
3. In Google Auth Platform, configure Branding and Audience. For a personal development app use External / Testing and add your Google account under Test users.
4. Under Clients (or Credentials → Create credentials → OAuth client ID), create a **Desktop app** client.
5. Copy its client ID and client secret locally into JARVIS's Mail connection panel. Do not put them in source code, GitHub, or chat.
6. Say “Open Gmail”, choose Connect Google account, and approve read-only access in your browser. The browser returns to a temporary localhost callback and JARVIS stores credentials in macOS Keychain.
7. Google testing-mode refresh tokens may expire after seven days. Reconnect if needed; public distribution of an app with restricted Gmail scopes may require Google verification.

No email password is collected. Access is limited to the read-only Gmail scope; JARVIS does not send, delete, mark read, or execute email content. No email contents are forwarded to the AI. Local disconnect removes the saved tokens; revoke the grant separately from the Google Account connections page, available in the panel menu.

The OAuth callback uses a random loopback port, a cryptographically random state and PKCE. Google login is done in the system browser, not an embedded password form. The provider's responses are rendered as plain text, never executable markup.

## Verify

Run `swift test` and `swift build`, then package the app using `./scripts/package-mac.sh`. Open Gmail from the workspace menu or say “Open Gmail”. A real Google account and client are required for end-to-end sign-in; CI cannot substitute for that check.
