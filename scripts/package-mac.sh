#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -s)" == Darwin ]] || { echo "macOS required" >&2; exit 1; }
swift build -c release --product JARVIS
bin="$(swift build -c release --show-bin-path)"
out="$(mktemp -d "$PWD/.build/preview.XXXXXXXX")"
app="$out/JARVIS.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Packaging/Info.plist "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
cp "$bin/JARVIS" "$app/Contents/MacOS/"
ditto "$bin/JARVIS_JARVIS.bundle" "$app/Contents/Resources/JARVIS_JARVIS.bundle"
find "$app/Contents/Resources" -name earth-day.jpg | grep -q .
codesign --force --sign - "$app"
codesign --verify --strict --verbose=2 "$app"
printf 'Local development bundle at %s\n' "$app"
