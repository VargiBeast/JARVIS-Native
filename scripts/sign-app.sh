#!/bin/bash
# Sign JARVIS.app with a stable identity when one is configured.
# Priority: Developer ID (JARVIS_SIGN_IDENTITY) → persistent self-signed
# keychain identity → ad-hoc. Ad-hoc changes the designated requirement every
# build, so TCC treats the update as a new app.
set -euo pipefail
app="${1:?app bundle}"
entitlements="${2:-}"
sign_args=(--force --sign)
if [[ -n "${JARVIS_SIGN_IDENTITY:-}" ]]; then
  sign_args+=("$JARVIS_SIGN_IDENTITY" --options runtime --timestamp)
elif [[ -n "${JARVIS_SELFSIGN_IDENTITY:-}" ]]; then
  sign_args+=("$JARVIS_SELFSIGN_IDENTITY")
else
  sign_args+=("-")
fi
if [[ -n "$entitlements" ]]; then
  sign_args+=(--entitlements "$entitlements")
fi
codesign "${sign_args[@]}" "$app"
codesign --verify --strict --verbose=2 "$app"
