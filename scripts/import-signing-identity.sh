#!/bin/bash
# Prints only shell assignments on stdout; callers evaluate that output.
# Import a persistent signing identity into a temporary keychain for CI.
set -euo pipefail
if [[ -n "${APPLE_CERTIFICATE_BASE64:-}" ]]; then
  echo "Developer ID inputs present; release-mac.sh owns that path." >&2
  exit 0
fi
if [[ -z "${JARVIS_SIGNING_P12_BASE64:-}" || -z "${JARVIS_SIGNING_P12_PASSWORD:-}" ]]; then
  echo "No persistent signing identity configured." >&2
  exit 0
fi
work="$(mktemp -d)"
keychain="$work/jarvis-signing.keychain-db"
password="$(openssl rand -hex 16)"
printf '%s' "$JARVIS_SIGNING_P12_BASE64" | /usr/bin/base64 -D > "$work/signing.p12"
security create-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 7200 "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import "$work/signing.p12" -k "$keychain" -P "$JARVIS_SIGNING_P12_PASSWORD" -T /usr/bin/codesign >&2
rm "$work/signing.p12"
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain" "$HOME/Library/Keychains/login.keychain-db"
identity="$(security find-identity -p codesigning "$keychain" | awk '/JARVIS Native Signing/ {print $2; exit}')"
[[ "$identity" =~ ^[a-fA-F0-9]{40}$ ]] || { echo "Imported identity was not usable." >&2; exit 1; }
echo "JARVIS_SELFSIGN_IDENTITY=$identity"
echo "JARVIS_SIGNING_KEYCHAIN=$keychain"
