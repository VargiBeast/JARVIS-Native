#!/bin/bash
# Opens the packaged app on each main screen, takes a picture, reads the text on it and notes load and crashes.
set -uo pipefail
cd "$(dirname "$0")/.."
out="$1"; mkdir -p "$out"
app="$(ls -dt .build/preview.*/JARVIS.app | head -1)"
swiftc -O scripts/read-ui.swift -o "$out/read-ui" || exit 1
crashes() { ls "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | grep -c '^JARVIS' || true; }
before="$(crashes)"
failed=0
shot() { screencapture -x "$out/$1.png"; echo "=== $1"; "$out/read-ui" "$out/$1.png" | tee "$out/$1.txt"; }
# The top bar and the message field belong on every main screen. Nothing may cover them.
lacks() { for words in "assistant" "Ask J" "Chat"; do grep -qi "$words" "$out/$1.txt" || echo "$words"; done; }
framed() {
  local gone; gone="$(lacks "$1")"
  [ -z "$gone" ] && return
  echo "=== $1 lacks: $(echo $gone). Looking again."
  "$out/read-ui" "$out/$1.png" light
  sleep 4; shot "$1-again"
  gone="$(lacks "$1-again")"
  if [ -n "$gone" ]; then echo "=== $1 IS MISSING: $(echo $gone)"; "$out/read-ui" "$out/$1-again.png" light; failed=1; fi
}
picture() {
  local name="$1"; shift
  "$app/Contents/MacOS/JARVIS" -jarvis.cinematicStartup NO "$@" >"$out/$name.log" 2>&1 &
  local id=$!
  sleep 14
  if ! kill -0 "$id" 2>/dev/null; then echo "=== $name ENDED EARLY"; tail -5 "$out/$name.log"; failed=1; return; fi
  shot "$name"
  case "$name" in space*|core-*|graphics|flat-deck) framed "$name";; esac
  ps -o %cpu=,rss=,time= -p "$id" | awk -v n="$name" '{printf "load %s cpu %s%% memory %d MB time %s\n", n, $1, $2/1024, $3}'
  kill "$id" 2>/dev/null; wait "$id" 2>/dev/null
}
# The test Mac starts with animations off. This one is thrown away afterwards, so turn them on.
defaults write com.apple.universalaccess reduceMotion -bool false 2>&1 | head -2
killall cfprefsd 2>/dev/null; sleep 1; echo "reduce motion is $(defaults read com.apple.universalaccess reduceMotion 2>/dev/null || echo unset)"
osascript -e 'tell application "Finder" to get bounds of window of desktop' 2>/dev/null || true
for section in space chat; do picture "$section" -jarvis.guide.v3 YES -jarvis.start.section "$section"; done
picture "flat-deck" -jarvis.guide.v3 YES -jarvis.space3d NO
for core in today memory devices missions mind voice; do picture "core-$core" -jarvis.guide.v3 YES -jarvis.start.core "$core"; done
picture guide -jarvis.guide.v3 NO
picture palette -jarvis.guide.v3 YES -jarvis.start.palette YES
picture update -jarvis.guide.v3 YES -jarvis.start.update YES
picture update-news -jarvis.guide.v3 YES -jarvis.start.update YES -jarvis.start.pretendVersion 2.0.1
picture graphics -jarvis.guide.v3 YES -jarvis.start.graphics YES
for preset in classic low medium ultra; do picture "space-$preset" -jarvis.guide.v3 YES -jarvis.start.graphicsPreset "$preset"; done
for group in general today memory devices missions mind voice; do picture "settings-$group" -jarvis.guide.v3 YES -jarvis.start.settings YES -jarvis.settings.group "$group"; done
# The whole startup, from the movie to the interface.
"$app/Contents/MacOS/JARVIS" -jarvis.cinematicStartup YES -jarvis.guide.v3 YES -jarvis.start.trace YES >"$out/intro.log" 2>&1 &
id=$!; began=$(date +%s)
for second in $(seq 1 24); do sleep 0.9; screencapture -x "$out/intro-$second.png"; echo "intro $second taken at $(( $(date +%s) - began )) s"; done
grep "startup movie" "$out/intro.log" || echo "startup movie: no report"; tail -3 "$out/intro.log"
for second in $(seq 1 24); do echo "=== intro $second"; "$out/read-ui" "$out/intro-$second.png" | awk '$2 > 170 && $2 < 860' | cut -c1-70 | head -12; done

if kill -0 "$id" 2>/dev/null; then shot intro-done; else echo "=== intro ENDED EARLY"; tail -5 "$out/intro.log"; failed=1; fi
kill "$id" 2>/dev/null; wait "$id" 2>/dev/null
echo "=== tool worker"
echo '{"code":"function run(i) { return i.toUpperCase(); }","input":"forge works"}' | "$app/Contents/MacOS/JARVIS" --forge-worker | tee "$out/forge.txt"; echo
grep -q "FORGE WORKS" "$out/forge.txt" || failed=1
start=$(date +%s)
echo '{"code":"function run(i) { while (true) {} }","input":""}' | "$app/Contents/MacOS/JARVIS" --forge-worker >/dev/null 2>&1
echo "endless loop ended after $(( $(date +%s) - start )) s"
after="$(crashes)"; echo "=== crash reports before $before, after $after"
rm -f "$out/read-ui"
exit $failed
