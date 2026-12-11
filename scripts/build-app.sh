#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

source scripts/signing.sh
configure_signing

# Release assets run natively on both Apple Silicon and Intel Macs.
mkdir -p dist
stage="$(mktemp -d "$PWD/dist/build.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/Chrome Profile Pilot.app"
mkdir -p "$app/Contents/"{MacOS,Resources}

binaries=()
for arch in arm64 x86_64; do
    swift build -c release --arch "$arch" --product ChromeProfilePilot
    bin_dir="$(swift build -c release --arch "$arch" --show-bin-path)"
    # Swift 6.3+ swiftbuild reuses .build/out/Products/Release across architectures.
    slice="$stage/ChromeProfilePilot-$arch"
    cp "$bin_dir/ChromeProfilePilot" "$slice"
    test "$(lipo -archs "$slice")" = "$arch"
    binaries+=("$slice")
done
lipo -create "${binaries[@]}" -output "$app/Contents/MacOS/ChromeProfilePilot"
strip -S "$app/Contents/MacOS/ChromeProfilePilot"

swift scripts/make-icon.swift "$stage/ChromeProfilePilot.iconset"
iconutil -c icns "$stage/ChromeProfilePilot.iconset" -o "$app/Contents/Resources/AppIcon.icns"
for localization in Sources/ProfileCore/Resources/*.lproj; do
    ditto "$localization" "$app/Contents/Resources/${localization##*/}"
done
install -m 755 cli/chrome-profile-pilot "$app/Contents/Resources/chrome-profile-pilot"
cp Info.plist "$app/Contents/Info.plist"

codesign "${sign_flags[@]}" --options runtime --identifier com.lucas.ProfileHop "$app"
codesign --verify --deep --strict --all-architectures -R="$signer_requirement" "$app"
# Replace only the generated product after both slices and the signature validate.
rm -rf "$PWD/dist/Chrome Profile Pilot.app"
mv "$app" "$PWD/dist/"
printf 'Signed with: %s\n' "$sign_identity"
printf 'Built: %s\n' "$PWD/dist/Chrome Profile Pilot.app"
