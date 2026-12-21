# Build and verify on macOS

Use macOS 14+, Swift 6 and the full Xcode 16+ toolchain. Xcode 26 is preferred for native Liquid Glass. The fallback uses SwiftUI materials. No Swift or Xcode installation was attempted on Linux.

## Obtain the development branch

~~~bash
git clone --branch codex/development --single-branch https://github.com/VargiBeast/JARVIS-Native.git JARVIS-Native-review
cd JARVIS-Native-review
git status --short --branch
git rev-parse HEAD
~~~

Alternatively unzip the delivered archive and enter its JARVIS-Native folder. Git commands only apply to the checkout. Before running the app, quit any existing instance and use a disposable macOS account or back up the existing database. Launch applies a schema migration and 30-day unsaved conversation retention.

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

The bundle supplies microphone and speech usage strings and SwiftPM resources. It is ad hoc signed for development only. Rebuilds may require regranting permissions. Do not issue a release based on these checks alone.

## Acceptance checklist

1. Verify Home at 1440×900 and a smaller window. Check scrolling, globe texture, Reduce Motion, live metrics, activity timestamps, contrast, keyboard focus and Shift-Command-J. Confirm the HUD hides output by default and shares conversation state.
2. Run ollama list and ollama ps. Configure a loopback endpoint and an installed chat tag. Verify a missing tag, an unused local port, recovery after correcting the endpoint, and optional short routing. Submit a long reply, cancel it, start a new one and switch conversations. Confirm partial text, stopped timer, no stale chunks, no replay and final metrics after restart.
3. Create a synthetic note from a completed reply. Confirm no recall until approval. Test a matching and unrelated prompt. Edit it and verify revocation. Relaunch and verify note persistence with recall off. Delete the note and search for it. Import a disposable legacy fixture twice. Confirm unchanged thread counts, FTS deletion, saved-thread retention and an interrupted turn reopening as cancelled.
4. Deny and then grant microphone access. Test press, release, silence, short taps, long speech, interruption and cancellation. Test on-device Apple Speech, missing CLI, system voice and cached Kokoro when available. Leave Fish disabled unless intentionally testing an authorized account. Verify no old answer plays after a failed turn.
5. Deny Screen Recording, then choose a disposable window. Verify preview, layout counts, pause, resume, stop and closing that source. Confirm no switch to another window or entire display. Navigate away and verify capture stops.
6. Preview Open Calculator with control off. Enable it explicitly and verify Calculator becomes frontmost. Repeat with Calculator already foreground via the three-second Computer switch window. Test a missing app, a negated instruction, unsupported compound goal and an ordinary conversation mentioning Safari. No unrelated input should occur.
7. Use a harmless disposable test window with one Apply button that disables itself. Grant Accessibility only to the tested app. Switch to the target during both countdowns. Check preview, approval expiry, wrong window, moved or obscured button, approval replay, emergency stop and explicit reset. A failed verification must never repeat the press. Test Suggest with local model and confirm it only edits the draft.
8. Follow [performance protocol](docs/PERFORMANCE.md). Inspect the database after quitting with sqlite3 "$db" 'PRAGMA user_version; PRAGMA quick_check; PRAGMA foreign_key_check;'. Expect 2, ok and no foreign-key rows. Record exact build, suite counts, permission failures and timings. Redact personal content.
