#!/usr/bin/env bash
# Puts libghostty-vt, the terminal emulator (MIT), into Vendor/ before XcodeGen writes the project. project.yml calls it.
# Usage: scripts/fetch-ghostty-vt.sh VERSION SHA256
set -euo pipefail
cd "$(dirname "$0")/.."
version=$1 sum=$2
[[ "$(cat Vendor/ghostty-vt.version 2>/dev/null)" != "$sum" ]] || exit 0

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
curl -fsSL --retry 3 --max-time 300 -o "$work/vt.zip" \
  "https://release.files.ghostty.org/libghostty-vt/$version/ghostty-vt-$version.xcframework.zip"
[[ "$(python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$work/vt.zip")" == "$sum" ]] \
  || { echo "ghostty-vt-$version.xcframework.zip does not have the expected checksum" >&2; exit 1; }
rm -rf Vendor/ghostty-vt.xcframework Vendor/ghostty-vt.version
mkdir -p Vendor
unzip -q "$work/vt.zip" -d Vendor
python3 scripts/lib/drop-xpac.py Vendor/ghostty-vt.xcframework/ios-arm64-simulator/libghostty-vt-fat.a
echo "$sum" > Vendor/ghostty-vt.version
