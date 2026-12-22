#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -s)" == Darwin ]] || { echo "macOS required" >&2; exit 1; }
swift build -c release --product JARVIS --jobs "${JARVIS_BUILD_JOBS:-2}"
bin="$(swift build -c release --show-bin-path)"
out="$(mktemp -d "$PWD/.build/preview.XXXXXXXX")"
app="$out/JARVIS.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Packaging/Info.plist "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
cp "$bin/JARVIS" "$app/Contents/MacOS/"
ditto "$bin/JARVIS_JARVIS.bundle" "$app/Contents/Resources/JARVIS_JARVIS.bundle"
find "$app/Contents/Resources" -name earth-day.jpg | grep -q .
iconset="$out/JARVIS.iconset"
mkdir "$iconset"
swift scripts/make-icon.swift "$out/icon.png"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" "$out/icon.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z "$double" "$double" "$out/icon.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/JARVIS.icns"
rm -rf "$iconset" "$out/icon.png"
if [[ -n "${JARVIS_SIGN_IDENTITY:-}" ]]; then
  plutil -lint Packaging/HardenedRuntime.entitlements
  codesign --force --sign "$JARVIS_SIGN_IDENTITY" --options runtime --timestamp --entitlements Packaging/HardenedRuntime.entitlements "$app"
else
  codesign --force --sign - "$app"
fi
codesign --verify --strict --verbose=2 "$app"
printf 'Local development bundle at %s\n' "$app"
