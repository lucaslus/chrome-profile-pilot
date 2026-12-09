#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/build-app.sh
app="$PWD/dist/Chrome Profile Pilot.app"
plist="$app/Contents/Info.plist"
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$plist")"
release_root="${PILOT_RELEASE_DIR:-$PWD/dist/releases}"
out="$release_root/v$version"
mkdir -p "$release_root"
stage="$(mktemp -d "$release_root/stage.XXXXXX")"
trap 'rm -rf "$stage"' EXIT

# Package Universal DMG + ZIP, plus thin arm64 and x86_64 DMGs + ZIPs for GitHub Releases.
ditto -c -k --sequesterRsrc --keepParent "$app" "$stage/ChromeProfilePilot-$version-universal.zip"
./scripts/package-dmg.sh "$app" "$stage/ChromeProfilePilot-$version-universal.dmg"
./scripts/package-thin-apps.sh "$app" "$stage"

(
    cd "$stage"
    shasum -a 256 -- *.dmg *.zip > SHA256SUMS.txt
)
test -s "$stage/SHA256SUMS.txt"

rm -rf "$out"
mkdir -p "$out"
mv "$stage/"*.dmg "$stage/"*.zip "$stage/SHA256SUMS.txt" "$out/"
printf 'Release assets: %s\n' "$out"
