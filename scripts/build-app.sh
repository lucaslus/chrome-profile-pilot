#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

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
cp Info.plist "$app/Contents/Info.plist"

resolve_sign_identity() {
    if [[ -n "${PILOT_SIGN_IDENTITY:-}" ]]; then
        printf '%s\n' "$PILOT_SIGN_IDENTITY"
        return
    fi
    local identities
    identities="$(security find-identity -v -p codesigning 2>/dev/null || true)"
    for pattern in 'Developer ID Application:' 'Apple Development:' 'Chrome Profile Pilot'; do
        local sha
        sha="$(printf '%s\n' "$identities" | awk -v pat="$pattern" '$0 ~ pat { print $2; exit }')"
        if [[ -n "$sha" ]]; then
            printf '%s\n' "$sha"
            return
        fi
    done
    printf '%s\n' "-"
}

sign_identity="$(resolve_sign_identity)"
if [[ "$sign_identity" == "-" ]]; then
    codesign --force --sign - --identifier com.lucas.ProfileHop "$app"
else
    sign_flags=(--force --options runtime --sign "$sign_identity")
    if security find-identity -v -p codesigning 2>/dev/null | grep -F "$sign_identity" | grep -q 'Developer ID Application:'; then
        sign_flags+=(--timestamp)
    fi
    codesign "${sign_flags[@]}" --identifier com.lucas.ProfileHop "$app"
fi
codesign --verify --deep --strict --all-architectures "$app"
# Replace only the generated product after both slices and the signature validate.
rm -rf "$PWD/dist/Chrome Profile Pilot.app"
mv "$app" "$PWD/dist/"
printf 'Signed with: %s\n' "$sign_identity"
printf 'Built: %s\n' "$PWD/dist/Chrome Profile Pilot.app"
