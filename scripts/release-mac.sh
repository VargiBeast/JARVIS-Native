#!/bin/bash
# Called by the main-branch publisher. Only this step receives signing inputs.
set -euo pipefail
cd "$(dirname "$0")/.."
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Packaging/Info.plist)"
channel=preview
if [[ "$(cat Packaging/public-version)" == "$version" ]]; then channel=public; fi
signing=adhoc
if [[ -n "${APPLE_CERTIFICATE_BASE64:-}${APPLE_CERTIFICATE_PASSWORD:-}${APPLE_ID:-}${APPLE_TEAM_ID:-}${APPLE_APP_PASSWORD:-}" ]]; then
  : "${APPLE_CERTIFICATE_BASE64:?Missing exported Developer ID Application certificate}"
  : "${APPLE_CERTIFICATE_PASSWORD:?Missing certificate password}"
  : "${APPLE_ID:?Missing Apple ID}"
  : "${APPLE_TEAM_ID:?Missing team ID}"
  : "${APPLE_APP_PASSWORD:?Missing app-specific password}"
  umask 077
  work="$(mktemp -d)"
  keychain="$work/release.keychain-db"
  password="$(openssl rand -hex 32)"
  cleanup() {
    security delete-keychain "$keychain" >/dev/null 2>&1 || true
    rm -rf "$work"
  }
  trap cleanup EXIT
  printf '%s' "$APPLE_CERTIFICATE_BASE64" | /usr/bin/base64 -D > "$work/signing.p12"
  security create-keychain -p "$password" "$keychain"
  security set-keychain-settings -lut 7200 "$keychain"
  security unlock-keychain -p "$password" "$keychain"
  security import "$work/signing.p12" -k "$keychain" -P "$APPLE_CERTIFICATE_PASSWORD" -T /usr/bin/codesign
  rm "$work/signing.p12"
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" >/dev/null
  security list-keychains -d user -s "$keychain" "$HOME/Library/Keychains/login.keychain-db"
  identity="$(security find-identity -v -p codesigning "$keychain" | awk -v team="($APPLE_TEAM_ID)" '/Developer ID Application:/ && index($0, team) {print $2; exit}')"
  [[ "$identity" =~ ^[a-fA-F0-9]{40}$ ]] || { echo 'No valid matching Developer ID Application identity.' >&2; exit 1; }
  xcrun notarytool store-credentials jarvis-ci --apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" --password "$APPLE_APP_PASSWORD" --keychain "$keychain"
  export JARVIS_SIGN_IDENTITY="$identity" JARVIS_NOTARY_PROFILE=jarvis-ci JARVIS_NOTARY_KEYCHAIN="$keychain"
  signing=notarized
  umask 022
elif [[ -n "${JARVIS_SIGNING_P12_BASE64:-}" && -n "${JARVIS_SIGNING_P12_PASSWORD:-}" ]]; then
  # Assign first: `eval "$(...)"` would hide a failed import and ship an ad-hoc
  # build labelled as signed.
  signing_env="$(bash scripts/import-signing-identity.sh)"
  eval "$signing_env"
  [[ "${JARVIS_SELFSIGN_IDENTITY:-}" =~ ^[a-fA-F0-9]{40}$ ]] || { echo 'Persistent signing identity was not imported.' >&2; exit 1; }
  export JARVIS_SELFSIGN_IDENTITY JARVIS_SIGNING_KEYCHAIN
  signing=selfsigned
  echo '::notice::Using the persistent JARVIS signing identity so updates keep the same designated requirement.'
else
  echo '::warning::No stable signing identity configured. This build is ad-hoc signed, so macOS may treat the next update as a new app and ask for permissions again.'
fi
unset APPLE_CERTIFICATE_BASE64 APPLE_CERTIFICATE_PASSWORD APPLE_ID APPLE_TEAM_ID APPLE_APP_PASSWORD
unset JARVIS_SIGNING_P12_BASE64 JARVIS_SIGNING_P12_PASSWORD
bash scripts/distribute-mac.sh
echo "signing=$signing" >> "$GITHUB_OUTPUT"
echo "channel=$channel" >> "$GITHUB_OUTPUT"
