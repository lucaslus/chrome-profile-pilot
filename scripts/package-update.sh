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
out="$PWD/dist/releases/v$version"
mkdir -p "$PWD/dist/releases"
stage="$(mktemp -d "$PWD/dist/releases/stage.XXXXXX")"
trap 'rm -rf "$stage"' EXIT

archive="$stage/ChromeProfilePilot-$version.zip"
ditto -c -k --keepParent --norsrc "$app" "$archive"
"$bin/generate_appcast" --account "$account" --maximum-deltas 0 \
    --download-url-prefix "https://github.com/lucaslus/chrome-profile-pilot/releases/download/v$version/" \
    --full-release-notes-url "https://github.com/lucaslus/chrome-profile-pilot/releases/tag/v$version" \
    "$stage"
test -s "$stage/appcast.xml"
mkdir -p "$out"
mv "$archive" "$stage/appcast.xml" "$out/"
printf 'Release assets: %s\n' "$out"
