#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Release assets run natively on both Apple Silicon and Intel Macs.
mkdir -p dist
stage="$(mktemp -d "$PWD/dist/build.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/Chrome Profile Pilot.app"
mkdir -p "$app/Contents/"{MacOS,Resources,Frameworks}

binaries=()
for arch in arm64 x86_64; do
    args=(-c release --arch "$arch" --product ChromeProfilePilot
          -Xlinker -rpath -Xlinker '@executable_path/../Frameworks')
    swift build "${args[@]}"
    bin_dir="$(swift build -c release --arch "$arch" --show-bin-path)"
    binaries+=("$bin_dir/ChromeProfilePilot")
done
lipo -create "${binaries[@]}" -output "$app/Contents/MacOS/ChromeProfilePilot"
strip -S "$app/Contents/MacOS/ChromeProfilePilot"

sparkle="$PWD/.build/artifacts/sparkle/Sparkle"
ditto "$sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
cp "$sparkle/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE"
swift scripts/make-icon.swift "$stage/ChromeProfilePilot.iconset"
iconutil -c icns "$stage/ChromeProfilePilot.iconset" -o "$app/Contents/Resources/AppIcon.icns"
for localization in Sources/ProfileCore/Resources/*.lproj; do
    ditto "$localization" "$app/Contents/Resources/${localization##*/}"
done
cp Info.plist "$app/Contents/Info.plist"
codesign --force --sign - --identifier com.lucas.ProfileHop "$app"
codesign --verify --deep --strict "$app"
# Replace only the generated product after both slices and the signature validate.
rm -rf "$PWD/dist/Chrome Profile Pilot.app"
mv "$app" "$PWD/dist/"
printf 'Built: %s\n' "$PWD/dist/Chrome Profile Pilot.app"
