#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -s)" == Darwin ]] || { echo 'macOS required' >&2; exit 1; }
if pgrep -x JARVIS >/dev/null; then
    echo 'Quit the running JARVIS app (Cmd-Q) first so an older bundle cannot be reused.' >&2
    exit 1
fi
echo "Building JARVIS from $(git rev-parse --short HEAD)"
output="$(bash scripts/package-mac.sh)"
printf '%s\n' "$output"
app="$(printf '%s\n' "$output" | sed -n 's/^Local development bundle at //p' | tail -1)"
[[ -x "$app/Contents/MacOS/JARVIS" ]] || { echo 'Fresh app was not found' >&2; exit 1; }
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")"
echo "Launching fresh JARVIS $version: $app"
open "$app"
