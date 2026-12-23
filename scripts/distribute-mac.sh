#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -s)" == Darwin ]] || { echo "macOS required" >&2; exit 1; }
log="$(mktemp)"
staging="$(mktemp -d)"
trap 'rm -f "$log"; rm -rf "$staging"' EXIT
# Keep compiler output visible even if the package step fails.
bash scripts/package-mac.sh | tee "$log"
app="$(sed -n 's/^Local development bundle at //p' "$log" | tail -1)"
[[ -x "$app/Contents/MacOS/JARVIS" ]]
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")"
arch="$(lipo -archs "$app/Contents/MacOS/JARVIS")"
case "$arch" in arm64|x86_64) ;; *) echo "Unexpected executable architecture: $arch" >&2; exit 1 ;; esac
[[ "$arch" == "${JARVIS_TARGET_ARCH:-$(uname -m)}" ]]
dist="$PWD/dist"
mkdir -p "$dist"
prefix="$dist/JARVIS-$version-$arch"
ditto "$app" "$staging/JARVIS.app"
ln -s /Applications "$staging/Applications"
notarize() {
  local item="$1"
  local args=(--keychain-profile "$JARVIS_NOTARY_PROFILE")
  if [[ -n "${JARVIS_NOTARY_KEYCHAIN:-}" ]]; then args+=(--keychain "$JARVIS_NOTARY_KEYCHAIN"); fi
  xcrun notarytool submit "$item" "${args[@]}" --wait
}
if [[ -n "${JARVIS_NOTARY_PROFILE:-}" ]]; then
  [[ -n "${JARVIS_SIGN_IDENTITY:-}" ]] || { echo "Notarization needs a Developer ID signing identity" >&2; exit 1; }
  ditto -c -k --keepParent "$staging/JARVIS.app" "$staging/notary.zip"
  notarize "$staging/notary.zip"
  rm "$staging/notary.zip"
  xcrun stapler staple "$staging/JARVIS.app"
  xcrun stapler validate "$staging/JARVIS.app"
  spctl --assess --type execute --verbose=2 "$staging/JARVIS.app"
fi
rm -f "$prefix.zip" "$prefix.dmg"
ditto -c -k --sequesterRsrc --keepParent "$staging/JARVIS.app" "$prefix.zip"
hdiutil create -volname "JARVIS $version" -srcfolder "$staging" -format UDZO "$prefix.dmg"
if [[ -n "${JARVIS_NOTARY_PROFILE:-}" ]]; then
  codesign --force --sign "$JARVIS_SIGN_IDENTITY" --timestamp "$prefix.dmg"
  notarize "$prefix.dmg"
  xcrun stapler staple "$prefix.dmg"
  xcrun stapler validate "$prefix.dmg"
  spctl --assess --type open --context context:primary-signature --verbose=2 "$prefix.dmg"
fi
hdiutil verify "$prefix.dmg"
unzip -tq "$prefix.zip"
codesign --verify --strict --verbose=2 "$staging/JARVIS.app"
(cd "$dist" && shasum -a 256 "$(basename "$prefix.zip")" "$(basename "$prefix.dmg")" > "$(basename "$prefix").sha256")
# Provide the exact same original masters as an independently listenable
# GitHub release asset. No additional assets are needed to run JARVIS.
audio="$dist/JARVIS-$version-soundscape.zip"
mkdir "$staging/soundscape"
while IFS= read -r asset; do cp "$asset" "$staging/soundscape/"; done < <(find "$app/Contents/Resources/JARVIS_JARVIS.bundle" -name '*.wav')
python3 scripts/test-soundscape.py "$staging/soundscape"
ditto -c -k --keepParent "$staging/soundscape" "$audio"
unzip -tq "$audio"
(cd "$dist" && shasum -a 256 "$(basename "$audio")" > "$(basename "$audio").sha256")
printf 'Installers: %s.zip and %s.dmg\n' "$prefix" "$prefix"
