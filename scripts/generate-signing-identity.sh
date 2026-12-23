#!/bin/bash
# Create a persistent self-signed codesigning identity for JARVIS.
# The private key never belongs in git. Store the printed secret values in
# GitHub Actions secrets; do not paste them into chat.
set -euo pipefail
out="${1:-$PWD/jarvis-signing}"
mkdir -p "$out"
chmod 700 "$out"
password="$(openssl rand -hex 24)"
openssl req -new -newkey rsa:2048 -days 3650 -nodes -x509 \
  -subj "/CN=JARVIS Native Signing/O=JARVIS Native/C=NO" \
  -addext "extendedKeyUsage=codeSigning" \
  -keyout "$out/jarvis-signing.key" \
  -out "$out/jarvis-signing.crt"
openssl pkcs12 -export -inkey "$out/jarvis-signing.key" -in "$out/jarvis-signing.crt" \
  -out "$out/jarvis-signing.p12" -passout "pass:$password"
chmod 600 "$out/jarvis-signing.key" "$out/jarvis-signing.p12"
echo "Created $out/jarvis-signing.p12"
echo "Add these GitHub Actions secrets (Settings → Secrets and variables → Actions):"
echo "  JARVIS_SIGNING_P12_BASE64 = base64 of jarvis-signing.p12"
echo "  JARVIS_SIGNING_P12_PASSWORD = the export password printed below"
echo "PASSWORD=$password"
echo "Keep the .p12 and password offline. Losing them changes the designated requirement and macOS will treat the next build as a new app."
