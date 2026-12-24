#!/bin/bash
# Runs outside the application bundle after the old process exits.
# Whatever happens, the user ends up with a running JARVIS: the new one, or the old one with the reason.
set -euo pipefail
[[ $# -eq 4 ]] || exit 2
target="$1"; stage="$2"; old_pid="$3"; token="$4"
parent="$(dirname "$target")"
[[ "$token" =~ ^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$ ]] || exit 2
[[ "$old_pid" =~ ^[0-9]+$ && "$old_pid" -gt 1 ]] || exit 2
[[ "$parent" == /Applications || "$parent" == "$HOME/Applications" ]] || exit 2
[[ "$target" == "$parent/JARVIS.app" && "$stage" == "$parent/.jarvis-update-$token" ]] || exit 2
[[ -d "$target" && ! -L "$target" && -d "$stage" && ! -L "$stage" && -O "$stage" ]] || exit 2
[[ "$(/usr/bin/stat -f '%Lp' "$stage")" == 700 ]] || exit 2
exec >>"$stage/install.log" 2>&1
new="$stage/JARVIS.app"; backup="$stage/backup.app"
wait_quit="${JARVIS_UPDATE_WAIT:-20}"; wait_launch="${JARVIS_UPDATE_LAUNCH_WAIT:-60}"

# The app itself, not its closed-off tool worker.
running() { /bin/ps -axo pid=,args= | /usr/bin/awk -v path="$target/Contents/MacOS/JARVIS" 'index($0, path) && !index($0, "--forge-worker") && !index($0, "awk") { found = 1 } END { exit !found }'; }

finished=0; reason=damaged
leave() {
  local status=$?
  [[ $finished -eq 1 ]] && return
  echo "Update stopped: $reason ($status)."
  if [[ ! -d "$target" && -d "$backup" ]]; then mv "$backup" "$target" || true; fi
  if [[ -d "$target" ]] && ! running; then /usr/bin/open -n "$target" --args --jarvis-update-failed "$reason" || true; fi
}
trap leave EXIT

echo "Waiting for JARVIS to quit."
reason=quit
for ((i=0; i<wait_quit; i++)); do kill -0 "$old_pid" 2>/dev/null || break; sleep 1; done
if kill -0 "$old_pid" 2>/dev/null; then
  # It already saved everything before starting this helper.
  kill -TERM "$old_pid" 2>/dev/null || true
  for ((i=0; i<10; i++)); do kill -0 "$old_pid" 2>/dev/null || break; sleep 1; done
fi
if kill -0 "$old_pid" 2>/dev/null; then echo "Unable to quit; old app unchanged."; exit 1; fi
if running; then reason=running; echo "Another JARVIS is running; old app unchanged."; exit 1; fi

reason=damaged
[[ -d "$new" && ! -L "$new" && ! -e "$backup" ]] || exit 1
expected="$(cat "$stage/expected-version")"
[[ "$expected" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 1
[[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$new/Contents/Info.plist")" == "$expected" ]] || exit 1
[[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$new/Contents/Info.plist")" == 'com.jarvis.native' ]] || exit 1
/usr/bin/codesign --verify --deep --strict "$new"
/usr/bin/xattr -dr com.apple.quarantine "$new" >/dev/null 2>&1 || true

# Both moves are on the same filesystem. Keep the backup until launch receipt.
reason=replace
mv "$target" "$backup"
mv "$new" "$target"
echo "Launching JARVIS $expected."
reason=launch
if /usr/bin/open -n "$target" --args --jarvis-update-token "$token"; then
  for ((i=0; i<wait_launch; i++)); do
    if [[ -f "$stage/launch-ok" && "$(cat "$stage/launch-ok")" == OK ]]; then
      finished=1
      # Only remove our private staging directory once the app reports launch.
      rm -rf "$stage"
      exit 0
    fi
    sleep 1
  done
fi
if running; then
  # It runs but is slow to say so. A live app is never swapped out.
  finished=1
  echo "Launch wasn't confirmed, but JARVIS is running. Backup kept at $backup."
  exit 1
fi
echo "The new version didn't start. Putting the old one back."
mv "$target" "$stage/failed.app"
mv "$backup" "$target"
exit 1
