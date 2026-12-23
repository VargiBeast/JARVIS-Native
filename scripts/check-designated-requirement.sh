#!/bin/bash
# Sign two consecutive dummy bundles with the same identity and require an
# identical designated requirement. Used by CI to prove TCC identity stability.
set -euo pipefail
[[ "$(uname -s)" == Darwin ]] || { echo "macOS required" >&2; exit 1; }
identity="${1:-}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
make_app() {
  local dest="$1" version="$2"
  mkdir -p "$dest/Contents/MacOS"
  cat > "$dest/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.jarvis.native</string>
<key>CFBundleExecutable</key><string>JARVIS</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
</dict></plist>
EOF
  printf '#!/bin/bash\necho %s\n' "$version" > "$dest/Contents/MacOS/JARVIS"
  chmod +x "$dest/Contents/MacOS/JARVIS"
}
make_app "$work/one.app" "1.3.0"
make_app "$work/two.app" "1.3.1"
if [[ -n "$identity" ]]; then
  codesign --force --sign "$identity" "$work/one.app"
  codesign --force --sign "$identity" "$work/two.app"
else
  codesign --force --sign - "$work/one.app"
  codesign --force --sign - "$work/two.app"
fi
dr1="$(codesign -d -r- "$work/one.app" 2>/dev/null | sed -n 's/^designated => //p')"
dr2="$(codesign -d -r- "$work/two.app" 2>/dev/null | sed -n 's/^designated => //p')"
echo "DR1=$dr1"
echo "DR2=$dr2"
if [[ -n "$identity" ]]; then
  [[ -n "$dr1" && "$dr1" == "$dr2" ]] || { echo "Designated requirement changed across consecutive signed builds." >&2; exit 1; }
  echo "Stable designated requirement verified."
else
  # Ad-hoc identities are expected to differ; this branch only documents that.
  echo "Ad-hoc signing does not keep a stable designated requirement."
fi
