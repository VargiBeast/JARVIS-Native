#!/bin/bash
# Only called on the Mac packaging runner; the full ZIP is always retained.
set -euo pipefail
cd "$(dirname "$0")/.."
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Packaging/Info.plist)"
arch="${JARVIS_TARGET_ARCH:-arm64}"
all="$(mktemp -d)"
trap 'rm -rf "$all"' EXIT
mkdir "$all/new"
ditto -x -k "dist/JARVIS-$version-$arch.zip" "$all/new"

# Small updates from the newest releases, so skipping a few versions doesn't mean fetching the whole app.
bases="$(gh api "repos/$GITHUB_REPOSITORY/releases?per_page=30" --jq '[.[] | select(.draft == false and .prerelease == false) | .tag_name | select(test("^v[0-9]+\\.[0-9]+\\.[0-9]+$"))] | .[0:5] | .[]')"

build_from() (
set -euo pipefail
base="${1#v}"
[[ "$base" != "$version" ]] || exit 0
work="$all/$base"; mkdir "$work"; ln -s "$all/new" "$work/new"; base_tag="v$base"
# Check the previous GitHub release asset's own SHA256 before using it.
old_name="JARVIS-$base-$arch.zip"
digest="$(gh api "repos/$GITHUB_REPOSITORY/releases/tags/$base_tag" --jq ".assets[] | select(.name == \"$old_name\") | .digest")"
[[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "No verified archive for $base; full ZIP available"; exit 0; }
gh release download "$base_tag" --repo "$GITHUB_REPOSITORY" --pattern "$old_name" --dir "$work"
printf '%s  %s\n' "${digest#sha256:}" "$work/$old_name" | shasum -a 256 -c -
mkdir "$work/old"
ditto -x -k "$work/$old_name" "$work/old"
codesign --verify --deep --strict "$work/old/JARVIS.app"
# For signed releases also require the reconstructed notarization ticket and Gatekeeper assessment.
team="$(codesign -dv --verbose=4 "$work/new/JARVIS.app" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
python3 scripts/make-update-delta.py "$work/old/JARVIS.app" "$work/new/JARVIS.app" "$work/delta" "$base" "$version"
delta="dist/JARVIS-$version-$arch-from-$base.delta.zip"
ditto -c -k --sequesterRsrc "$work/delta" "$delta"
# Verify the actual archive by overlaying it onto a copy of the old release.
mkdir "$work/extracted"
ditto -x -k "$delta" "$work/extracted"
ditto "$work/old/JARVIS.app" "$work/reconstructed.app"
python3 - "$work/extracted" "$work/reconstructed.app" "$work/new/JARVIS.app" <<'PY'
import importlib.util, json, pathlib, subprocess, sys
delta, candidate, expected = map(pathlib.Path, sys.argv[1:])
manifest=json.loads((delta/"manifest.json").read_text())
for p in manifest["removed"]:
    (candidate/p).unlink()
for p in manifest["changed"]:
    dest=candidate/p
    if dest.exists(): dest.unlink()
    dest.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(["ditto", str(delta/"files"/p), str(dest)], check=True)
spec=importlib.util.spec_from_file_location("delta", "scripts/make-update-delta.py")
module=importlib.util.module_from_spec(spec); spec.loader.exec_module(module)
assert module.inventory(candidate)==module.inventory(expected), "delta reconstruction differs from signed release"
PY
codesign --verify --deep --strict "$work/reconstructed.app"
if [[ "$team" != "not set" ]]; then
  if ! xcrun stapler validate "$work/reconstructed.app" || ! spctl --assess --type execute "$work/reconstructed.app"; then
    rm "$delta"; echo "Notarized delta ticket not verified; using the full notarized ZIP"; exit 0
  fi
fi
if [[ "$(stat -f %z "$delta")" -ge "$(stat -f %z "dist/JARVIS-$version-$arch.zip")" ]]; then
  rm "$delta"; echo "Full ZIP smaller than delta; omitting delta"; exit 0
fi
(cd dist && shasum -a 256 "$(basename "$delta")" >> "JARVIS-$version-$arch.sha256")
echo "Verified incremental asset: $delta"
rm -rf "$work"
)
for tag in $bases; do
  # A missing shortcut never stops a release. A wrong one is removed.
  build_from "$tag" || { echo "No small update from $tag"; rm -f "dist/JARVIS-$version-$arch-from-${tag#v}.delta.zip"; }
done
