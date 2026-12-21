# J.A.R.V.I.S. Native — Voice System

## TTS routing

1. **Primary:** Fish Audio S3 Pro (`primaryTTS = .fishAudio`)
2. **Configured fallback only:** Kokoro by default (`fallbackTTS`)
3. **System (AVSpeech)** is used **only** if you set Fallback TTS to System — never as a silent third tier.

When Fish fails, the UI shows the real `[Fish Audio] …` error. If Kokoro also fails, speech stops and both errors are shown — Apple does not speak automatically.

## Fish Audio API key

### Preferred: Keychain (Settings)

1. Open **Settings → VOICE**
2. Paste the API key into **Fish Audio API key**
3. Click **Save to Keychain**

Stored as:
- Service: `JARVIS-FISH-API-KEY`
- Account: `JARVIS`

The app also probes other account names and any item under that service so older installs still resolve.

### Alternative: environment

```bash
export FISH_API_KEY="your_key"
cd ~/JARVIS-Native && swift run
```

### Verify

After a spoken reply, the status chip should show **Fish Audio S3 Pro** (not System).
Console (Console.app / Xcode): `TTS engine used: Fish Audio S3 Pro (primary)`.

Settings pill:
- `Fish key (Keychain)` or `Fish key (env)` = key resolved
- `Fish key missing` = Fish cannot run

## Selected voice

`reference_id` = `05b36da8574341d0803391491850db20`

## Build

```bash
cd ~/JARVIS-Native
git pull origin main
swift build
swift test --filter VoiceTests
swift run
```
