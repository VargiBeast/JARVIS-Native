#!/bin/bash
# Opens the packaged app on each main screen and takes a picture, so layout can be reviewed without a personal Mac.
set -uo pipefail
cd "$(dirname "$0")/.."
out="$1"; mkdir -p "$out"
app="$(ls -dt .build/preview.*/JARVIS.app | head -1)"
picture() {
  local name="$1"; shift
  "$app/Contents/MacOS/JARVIS" -jarvis.cinematicStartup NO "$@" >"$out/$name.log" 2>&1 &
  local id=$!
  sleep 14
  kill -0 "$id" 2>/dev/null && echo "$name: running" || echo "$name: ended early"
  screencapture -x "$out/$name.png"
  kill "$id" 2>/dev/null; wait "$id" 2>/dev/null
}
for section in space chat; do picture "$section" -jarvis.guide.v3 YES -jarvis.start.section "$section"; done
for core in today memory devices missions mind voice; do picture "core-$core" -jarvis.guide.v3 YES -jarvis.start.core "$core"; done
picture guide -jarvis.guide.v3 NO
for group in general voice; do picture "settings-$group" -jarvis.guide.v3 YES -jarvis.start.settings YES -jarvis.settings.group "$group"; done
echo '{"code":"function run(i) { return i.toUpperCase(); }","input":"forge works"}' | "$app/Contents/MacOS/JARVIS" --forge-worker | tee "$out/forge.txt"
