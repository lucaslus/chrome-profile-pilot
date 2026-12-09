#!/bin/bash
set -euo pipefail

# Derive both native DMG installers and in-app update ZIPs from one signed Universal app.
app="${1:?usage: package-thin-apps.sh <universal.app> <output-directory>}"
out="${2:?missing output directory}"
repo_root="$(cd "$(dirname "$0")/.." && pwd)"
executable="$app/Contents/MacOS/ChromeProfilePilot"
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")"
lipo "$executable" -verify_arch arm64
lipo "$executable" -verify_arch x86_64
codesign --verify --deep --strict --all-architectures "$app"

mkdir -p "$out"
stage="$(mktemp -d "$out/thin.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
for arch in arm64 x86_64; do
    thin="$stage/$arch/Chrome Profile Pilot.app"
    mkdir -p "$stage/$arch"
    ditto --arch "$arch" "$app" "$thin"
    test "$(lipo -archs "$thin/Contents/MacOS/ChromeProfilePilot")" = "$arch"
    codesign --verify --deep --strict --all-architectures "$thin"
    ditto -c -k --sequesterRsrc --keepParent "$thin" "$stage/ChromeProfilePilot-$version-$arch.zip"
    "$repo_root/scripts/package-dmg.sh" "$thin" "$stage/ChromeProfilePilot-$version-$arch.dmg"
done
mv "$stage/"*.zip "$stage/"*.dmg "$out/"
