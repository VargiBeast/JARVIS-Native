#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -s)" == Darwin ]] || { echo "macOS required" >&2; exit 1; }
output="$(bash scripts/package-mac.sh)"
printf '%s\n' "$output"
app="$(printf '%s\n' "$output" | sed -n 's/^Local development bundle at //p' | tail -1)"
[[ -x "$app/Contents/MacOS/JARVIS" ]]
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")"
arch="$(uname -m)"
dist="$PWD/dist"
mkdir -p "$dist"
prefix="$dist/JARVIS-$version-$arch"
staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT
ditto "$app" "$staging/JARVIS.app"
ln -s /Applications "$staging/Applications"
if [[ -n "${JARVIS_NOTARY_PROFILE:-}" ]]; then
  [[ -n "${JARVIS_SIGN_IDENTITY:-}" ]] || { echo "Notarization needs a Developer ID signing identity" >&2; exit 1; }
  ditto -c -k --keepParent "$staging/JARVIS.app" "$staging/notary.zip"
  xcrun notarytool submit "$staging/notary.zip" --keychain-profile "$JARVIS_NOTARY_PROFILE" --wait
  rm "$staging/notary.zip"
  xcrun stapler staple "$staging/JARVIS.app"
  xcrun stapler validate "$staging/JARVIS.app"
fi
rm -f "$prefix.zip" "$prefix.dmg"
ditto -c -k --sequesterRsrc --keepParent "$staging/JARVIS.app" "$prefix.zip"
hdiutil create -volname "JARVIS $version" -srcfolder "$staging" -format UDZO "$prefix.dmg"
hdiutil verify "$prefix.dmg"
codesign --verify --strict --verbose=2 "$staging/JARVIS.app"
(cd "$dist" && shasum -a 256 "$(basename "$prefix.zip")" "$(basename "$prefix.dmg")" > "$(basename "$prefix").sha256")
printf 'Installers: %s.zip and %s.dmg\n' "$prefix" "$prefix"
