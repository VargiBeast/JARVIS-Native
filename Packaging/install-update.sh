#!/bin/bash
# Runs outside the application bundle after the old process exits.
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
echo "Waiting for JARVIS to quit..."
for ((i=0; i<60; i++)); do
  if ! kill -0 "$old_pid" 2>/dev/null; then break; fi
  sleep 1
done
if kill -0 "$old_pid" 2>/dev/null; then echo "Unable to quit; old app unchanged."; exit 1; fi
# Refuse a second instance rather than replacing an executable in use.
if /usr/bin/pgrep -x JARVIS >/dev/null; then echo "Another JARVIS instance is running; old app unchanged."; exit 1; fi
new="$stage/JARVIS.app"; backup="$stage/backup.app"
[[ -d "$new" && ! -L "$new" && ! -e "$backup" ]] || exit 2
expected="$(cat "$stage/expected-version")"
[[ "$expected" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 2
[[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$new/Contents/Info.plist")" == "$expected" ]] || exit 2
[[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$new/Contents/Info.plist")" == 'com.jarvis.native' ]] || exit 2
/usr/bin/codesign --verify --deep --strict "$new"
/usr/bin/xattr -dr com.apple.quarantine "$new" >/dev/null 2>&1 || true
# Both moves are on the same filesystem. Keep the backup until launch receipt.
mv "$target" "$backup"
if ! mv "$new" "$target"; then
  mv "$backup" "$target"
  /usr/bin/open "$target" || true
  exit 1
fi
echo "Launching JARVIS $expected."
if /usr/bin/open -n "$target" --args --jarvis-update-token "$token"; then
  for ((i=0; i<60; i++)); do
    if [[ -f "$stage/launch-ok" && "$(cat "$stage/launch-ok")" == OK ]]; then
      # Only remove our private staging directory once the app reports launch.
      rm -rf "$stage"
      exit 0
    fi
    sleep 1
  done
fi
echo "Launch wasn't confirmed. Keeping the old application."
if /usr/bin/pgrep -x JARVIS >/dev/null; then
  echo "A JARVIS process is still running. Backup retained at $backup; do not replace a live app."
  exit 1
fi
mv "$target" "$stage/failed.app"
if ! mv "$backup" "$target"; then
  echo "Restore failed. Your original app is at $backup."
  exit 1
fi
/usr/bin/open "$target" || true
echo "Rolled back to the original app."
exit 1
