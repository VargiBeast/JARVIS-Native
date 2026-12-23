#!/bin/bash
# Create a persistent self-signed codesigning identity for JARVIS.
# The private key never belongs in git. Store the printed secret values in
# GitHub Actions secrets; do not paste them into chat.
set -euo pipefail
out="${1:-$PWD/jarvis-signing}"
mkdir -p "$out"
chmod 700 "$out"
password="$(openssl rand -hex 24)"
# LibreSSL on macOS does not accept -addext, so the extension lives in a config.
cat > "$out/openssl.cnf" <<'EOF'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = JARVIS Native Signing
O = JARVIS Native
C = NO
[ext]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = codeSigning
EOF
openssl req -new -newkey rsa:2048 -days 3650 -nodes -x509 \
  -config "$out/openssl.cnf" \
  -keyout "$out/jarvis-signing.key" \
  -out "$out/jarvis-signing.crt"
rm -f "$out/openssl.cnf"
# macOS `security import` cannot read the newer OpenSSL 3 default container.
openssl pkcs12 -export -inkey "$out/jarvis-signing.key" -in "$out/jarvis-signing.crt" \
  -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 \
  -out "$out/jarvis-signing.p12" -passout "pass:$password"
chmod 600 "$out/jarvis-signing.key" "$out/jarvis-signing.p12"
echo "Created $out/jarvis-signing.p12"
echo "Add these GitHub Actions secrets (Settings → Secrets and variables → Actions):"
echo "  JARVIS_SIGNING_P12_BASE64 = base64 of jarvis-signing.p12"
echo "  JARVIS_SIGNING_P12_PASSWORD = the export password printed below"
echo "PASSWORD=$password"
echo "Keep the .p12 and password offline. Losing them changes the designated requirement and macOS will treat the next build as a new app."
