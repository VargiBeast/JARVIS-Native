# Build and verify on macOS

Use macOS 14+, Swift 6 and the full Xcode 16+ toolchain. Xcode 26 or newer is preferred for native Liquid Glass. Earlier supported SDK/OS versions use SwiftUI materials. See [verification](docs/VERIFICATION.md) for actual Apple SDK CI results.

## Obtain current main

~~~bash
git clone https://github.com/VargiBeast/JARVIS-Native.git
cd JARVIS-Native
git status --short --branch
git rev-parse HEAD
~~~

For an existing checkout, use `git switch main` and `git pull --ff-only origin main`. Alternatively use a source archive; Git commands apply only to a checkout. Before running the app, quit any existing instance and use a disposable macOS account or back up the existing database. Launch applies a schema migration and 30-day unsaved conversation retention.

~~~bash
db="$HOME/Library/Application Support/JARVIS/jarvis.sqlite"
if test -f "$db"; then
  umask 077
  backup="$(mktemp -d "$HOME/JARVIS-backup.XXXXXXXX")"
  sqlite3 "$db" ".backup '$backup/jarvis.sqlite'"
  sqlite3 "$backup/jarvis.sqlite" 'PRAGMA quick_check;'
fi
~~~

## Automated checks

~~~bash
bash scripts/verify-mac.sh
~~~

The script stops on the first failure. Run the individual commands below to collect independent failures. Check that the filtered run actually names both original tests and that both XCTest and Swift Testing summaries appear in full runs.

~~~bash
sw_vers
xcodebuild -version
swift --version
swift package describe
bash scripts/test-ambient.sh
swift build -Xswiftc -strict-concurrency=complete
swift test --filter 'emptyModelResponseIsReportedAsFailure|applicationCoreReportsProviderErrorsAndMissingModels'
swift test
swift test -c release
swift test --sanitize=thread
python3 -B scripts/test_benchmark.py -v
python3 scripts/check_sqlite.py
bash scripts/package-mac.sh
~~~

The legacy import tests expect /usr/bin/sqlite3. Check all warnings, particularly ConversationsView list and bubble closures, actor-bound callbacks and availability. The packaging script prints a unique .build/preview…/JARVIS.app path. Open that exact bundle with Finder or the following command from the repository.

~~~bash
app="$(ls -dt .build/preview.*/JARVIS.app | head -1)"
codesign --verify --strict --verbose=2 "$app"
plutil -lint "$app/Contents/Info.plist"
open "$app"
~~~

For everyday updates, quit the current app and run `bash scripts/run-m7.sh` instead: it builds and opens the exact fresh bundle. The bundle supplies camera, microphone, speech, Calendar, Automation and local-network usage strings and SwiftPM resources. It is ad hoc signed for development only. Rebuilds may require regranting permissions. Do not issue a release based on these checks alone.

## Acceptance checklist

1. Verify the unified glass chat at large and small window sizes. Check the voice orb, Reduce Motion, scrolling, contrast, keyboard focus, history, settings, inline and floating panels. Verify different AI-generated layouts from the same real source.
2. Configure an installed local model or explicitly choose Gemini. Test missing tags, disconnected services, cancellation, conversation switches, streaming metrics and recovery. Verify contextual private data is not copied into cloud chat.
3. Exercise note approval and revocation, persistence, search, retention and legacy import on a disposable database. Check `PRAGMA user_version; PRAGMA quick_check; PRAGMA foreign_key_check;` after quitting.
4. Deny and grant microphone/speech permissions. Test live listening, Fish/Kokoro/system voice, consent, interruption, double-clap wake, sleep/wake, login and the menu bar with the primary window closed.
5. Deny Screen Recording, then choose a disposable window using the composer attachment. Verify pause, resume, stop, source disappearance and no fallback to full-display capture. Test camera separately using [camera acceptance](docs/CAMERA.md).
6. With **Preview only** enabled, ask “Open Calculator” and “Open YouTube and search for MrBeast”. Confirm no execution. Enable computer control and turn preview off. Confirm app activation, browser search and “Open Google and draw a cat”. The browser canvas is local; its page contents are not verified by the executor.
7. Review a harmless AX button press in chat; exercise approval expiry, changed target, cancellation and emergency stop. Switch to the target during the observation/press countdown. Never retry consequential input merely because verification failed.
8. Connect Gmail and Calendar with synthetic or disposable test records. Test missing permissions, actual source values, private local summaries, generated layouts and truthful missing-provider messages.
9. Follow the [iPhone setup](docs/IPHONE-SETUP.md) for physical enrollment, live reporting, stale expiry, reconnect and revocation. Follow the [Linphone SIP guide](docs/PHONE-CALLING.md) for registration, a real incoming/outgoing call and messaging. See [Mac distribution](docs/MAC-DISTRIBUTION.md) for signed releases.
10. Follow the [performance protocol](docs/PERFORMANCE.md); record exact build, CPU/memory, response and voice latency, acceptance results and any permission failures. Redact private content.

### Native interface audio (v1.2)

Before running a development build, generate the original sound pack:

```sh
python3 scripts/render-soundscape.py
swift run JARVIS
```

The package script generates the same 48 kHz, 24-bit stereo masters and
checks their contents inside the app bundle before signing. Set volumes and
enable/disable sound in Settings → Sound. The soundscape is local and
independent from the voice and AI providers.
