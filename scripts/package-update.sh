#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/build-app.sh
app="$PWD/dist/Chrome Profile Pilot.app"
plist="$app/Contents/Info.plist"
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$plist")"
account=com.lucas.ProfileHop.updates
bin="$PWD/.build/artifacts/sparkle/Sparkle/bin"
if [[ "$("$bin/generate_keys" --account "$account" -p)" != "$(/usr/libexec/PlistBuddy -c 'Print SUPublicEDKey' "$plist")" ]]; then
    echo "The release signing key must match SUPublicEDKey in Info.plist." >&2
    exit 1
fi
release_root="${PILOT_RELEASE_DIR:-$PWD/dist/releases}"
out="$release_root/v$version"
mkdir -p "$release_root"
stage="$(mktemp -d "$release_root/stage.XXXXXX")"
trap 'rm -rf "$stage"' EXIT

archive="$stage/ChromeProfilePilot-$version-universal.zip"
ditto -c -k --keepParent --norsrc "$app" "$archive"
"$bin/generate_appcast" --account "$account" --maximum-deltas 0 \
    --download-url-prefix "https://github.com/lucaslus/chrome-profile-pilot/releases/download/v$version/" \
    --full-release-notes-url "https://github.com/lucaslus/chrome-profile-pilot/releases/tag/v$version" \
    "$stage"
test -s "$stage/appcast.xml"
# Sparkle serves one Universal update to all three installations.
./scripts/package-thin-apps.sh "$app" "$stage"
mkdir -p "$out"
mv "$stage/"*.zip "$stage/appcast.xml" "$out/"
printf 'Release assets: %s\n' "$out"
