#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -s)" == Darwin ]] || { echo "macOS required" >&2; exit 1; }
target="${JARVIS_TARGET_ARCH:-$(uname -m)}"
case "$target" in arm64|x86_64) ;; *) echo "Unsupported target architecture: $target" >&2; exit 1 ;; esac
# Render original source-controlled score before SwiftPM collects resources.
python3 scripts/render-soundscape.py Sources/JARVIS/Resources/Soundscape
# Cross-compile in a separate scratch directory to keep native tools/tests isolated.
build_args=(-c release)
if [[ "$target" != "$(uname -m)" ]]; then
  build_args+=(--triple "$target-apple-macosx" --scratch-path "$PWD/.build/cross-$target")
fi
swift build "${build_args[@]}" --product JARVIS --jobs "${JARVIS_BUILD_JOBS:-2}"
bin="$(swift build "${build_args[@]}" --show-bin-path)"
[[ "$(lipo -archs "$bin/JARVIS")" == "$target" ]] || { echo "Unexpected executable architecture" >&2; exit 1; }
out="$(mktemp -d "$PWD/.build/preview.XXXXXXXX")"
app="$out/JARVIS.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Packaging/Info.plist "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
cp "$bin/JARVIS" "$app/Contents/MacOS/"
cp Remote/sip_bridge.py Remote/sip_core.py "$app/Contents/Resources/"
cp scripts/setup-sip.sh scripts/setup-phone-voice.sh "$app/Contents/Resources/"
cp Packaging/install-update.sh "$app/Contents/Resources/install-update.sh"
chmod 700 "$app/Contents/Resources/install-update.sh"
bash -n "$app/Contents/Resources/install-update.sh"
ditto "$bin/JARVIS_JARVIS.bundle" "$app/Contents/Resources/JARVIS_JARVIS.bundle"
find "$app/Contents/Resources" -name earth-day.jpg | grep -q .
python3 scripts/test-soundscape.py "$app/Contents/Resources/JARVIS_JARVIS.bundle"
# Verify Apple's actual audio decoder recognizes every packaged master.
while IFS= read -r asset; do afinfo "$asset" >/dev/null; done < <(find "$app/Contents/Resources/JARVIS_JARVIS.bundle" -name '*.wav')
# Validate the exact runtime resolver against the final app layout, along
# with AVAudioPlayer creation. Compile host-native even when app is arm64.
swiftc Sources/JARVISCore/InterfaceSound.swift scripts/verify-sound-pack.swift -o "$out/verify-sound-pack"
"$out/verify-sound-pack" "$app"
rm "$out/verify-sound-pack"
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
