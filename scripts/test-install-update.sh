#!/bin/bash
# Replaces and restarts a real copy of the app, the way an update does it, and breaks it on purpose.
set -uo pipefail
app="$1"; parent="$HOME/Applications"; target="$parent/JARVIS.app"; binary="$target/Contents/MacOS/JARVIS"
[ -e "$target" ] && { echo "There is already a JARVIS in $parent; not touching it."; exit 1; }
mkdir -p "$parent"; failed=0; stage=/nonexistent
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")"
count() { ps -axo args= | grep -F "$binary" | grep -v "grep" | wc -l | tr -d ' '; }
flags() { ps -axo args= | grep -F "$binary" | grep -v "grep" | head -1; }
stop() { pkill -f "$binary" 2>/dev/null; for _ in $(seq 1 20); do [ "$(count)" = 0 ] && break; sleep 0.5; done; }
stage() {
  token="$(uuidgen)"; stage="$parent/.jarvis-update-$token"
  mkdir -m 700 "$stage"; ditto "$app" "$stage/JARVIS.app"; printf '%s' "$version" > "$stage/expected-version"
  cp "$(dirname "$0")/../Packaging/install-update.sh" "$stage/install-update.sh"
}
check() { if [ "$2" = "$3" ]; then echo "ok: $1"; else echo "WRONG: $1: expected $3, got $2"; failed=1; cat "$stage/install.log" 2>/dev/null; fi; }

ditto "$app" "$target"
/usr/bin/open -n "$target" --args -jarvis.cinematicStartup NO; sleep 8
check "the old app runs" "$(count)" 1

echo "== downloading ahead of time"
stop; cache="$HOME/Library/Caches/com.jarvis.native/Updates"; rm -rf "$cache"
said="$(mktemp)"
"$binary" -jarvis.cinematicStartup NO -jarvis.start.pretendVersion 3.1.0 -jarvis.start.trace YES 2>"$said" &
for _ in $(seq 1 60); do [ -n "$(ls "$cache" 2>/dev/null)" ] && break; sleep 2; done
ls -l "$cache"; grep "^update" "$said"
# GitHub limits how often shared test machines may ask. That says nothing about the app, so it is reported and not counted.
if grep -qE "serviceStatus\((403|429)\)" "$said"; then echo "NOT CHECKED: GitHub refused this machine, so downloading ahead was not tried"
else check "a verified update is ready" "$(ls "$cache" 2>/dev/null | grep -c '^JARVIS-3.*zip$')" 1; fi
rm -rf "$cache"

echo "== a normal update, with an old app that will not quit by itself"
stage; pid="$(pgrep -f "$binary" | head -1)"
JARVIS_UPDATE_WAIT=3 bash "$stage/install-update.sh" "$target" "$stage" "$pid" "$token"; check "helper reports success" $? 0
check "exactly one app runs" "$(count)" 1
check "it is the new process" "$(flags | grep -c -- "--jarvis-update-token $token")" 1
check "nothing is left behind" "$(ls -d "$parent"/.jarvis-update-* 2>/dev/null | wc -l | tr -d ' ')" 0
stop

echo "== a damaged update"
stage; echo broken >> "$stage/JARVIS.app/Contents/Info.plist"; sleep 0 & gone=$!; wait $gone
bash "$stage/install-update.sh" "$target" "$stage" "$gone" "$token"; sleep 6
check "the old app is back" "$(count)" 1
check "and knows why" "$(flags | grep -c -- "--jarvis-update-failed damaged")" 1
codesign --verify --deep --strict "$target"; check "the old app is untouched" $? 0
stop; rm -rf "$stage"

echo "== a new version that does not start"
stage; bad="$stage/JARVIS.app"; printf '#!/bin/bash\nexit 1\n' > "$bad/Contents/MacOS/JARVIS"; codesign --force --deep --sign - "$bad" >/dev/null 2>&1; sleep 0 & gone=$!; wait $gone
JARVIS_UPDATE_LAUNCH_WAIT=5 bash "$stage/install-update.sh" "$target" "$stage" "$gone" "$token"; sleep 6
check "the old app is put back and runs" "$(count)" 1
check "and knows why" "$(flags | grep -c -- "--jarvis-update-failed launch")" 1
stop; rm -rf "$stage" "$target"
exit $failed
