#!/bin/bash
set -euo pipefail

app="${1:?usage: package-dmg.sh <app-path> <output-dmg>}"
out="${2:?missing output dmg path}"
repo_root="$(cd "$(dirname "$0")/.." && pwd)"
volname="Chrome Profile Pilot"
app_name="$(basename "$app")"

codesign --verify --deep --strict --all-architectures "$app"

mkdir -p "$(dirname "$out")"
stage="$(mktemp -d "${TMPDIR:-/tmp}/pilot-dmg.XXXXXX")"
rw_dmg="$stage/rw.dmg"
device=""

cleanup() {
    if [[ -n "$device" ]]; then
        hdiutil detach "$device" -force >/dev/null 2>&1 || true
    fi
    rm -rf "$stage"
}
trap cleanup EXIT

content="$stage/content"
mkdir -p "$content/.background"
ditto "$app" "$content/$app_name"
ln -s /Applications "$content/Applications"
swift "$repo_root/scripts/make-dmg-background.swift" "$content/.background/background.png"
if [[ -f "$app/Contents/Resources/AppIcon.icns" ]]; then
    cp "$app/Contents/Resources/AppIcon.icns" "$content/.VolumeIcon.icns"
fi

# Estimate size with comfortable headroom for HFS+ metadata and .DS_Store.
app_kb="$(du -sk "$content" | awk '{print $1}')"
dmg_mb="$(( (app_kb / 1024) + 32 ))"

hdiutil create -srcfolder "$content" -volname "$volname" -fs HFS+ \
    -fsargs "-c c=64,a=16,e=16" -format UDRW -size "${dmg_mb}m" "$rw_dmg" >/dev/null

# Avoid colliding with any already-mounted volume of the same name.
if [[ -d "/Volumes/$volname" ]]; then
    hdiutil detach "/Volumes/$volname" -force >/dev/null 2>&1 || true
fi

attach_out="$(hdiutil attach -readwrite -noverify -noautoopen "$rw_dmg")"
device="$(printf '%s\n' "$attach_out" | awk '/\/Volumes\// { print $1; exit }')"
mount_point="$(printf '%s\n' "$attach_out" | sed -n 's/.*\(\/Volumes\/.*\)/\1/p' | head -n 1)"
mounted_volname="$(basename "$mount_point")"

if command -v SetFile >/dev/null 2>&1 && [[ -f "$mount_point/.VolumeIcon.icns" ]]; then
    SetFile -a C "$mount_point"
fi

# Apply Finder drag-to-Applications window layout when GUI session allows it.
osascript <<EOF >/dev/null 2>&1 || true
tell application "Finder"
    tell disk "$mounted_volname"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {220, 140, 760, 489}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 112
        set text size of viewOptions to 13
        set background picture of viewOptions to file ".background:background.png"
        set position of item "$app_name" of container window to {148, 142}
        set position of item "Applications" of container window to {392, 142}
        update without registering applications
        delay 1
        close
    end tell
end tell
EOF

rm -rf "$mount_point/.fseventsd" "$mount_point/.Trashes" 2>/dev/null || true
sync
hdiutil detach "$device" >/dev/null
device=""

rm -f "$out"
hdiutil convert "$rw_dmg" -format UDZO -imagekey zlib-level=9 -o "$out" >/dev/null

# Sign the DMG container when a real certificate is available.
sign_identity="${PILOT_SIGN_IDENTITY:-}"
if [[ -z "$sign_identity" ]]; then
    identities="$(security find-identity -v -p codesigning 2>/dev/null || true)"
    for pattern in 'Developer ID Application:' 'Apple Development:' 'Chrome Profile Pilot'; do
        sha="$(printf '%s\n' "$identities" | awk -v pat="$pattern" '$0 ~ pat { print $2; exit }')"
        if [[ -n "$sha" ]]; then
            sign_identity="$sha"
            break
        fi
    done
fi
if [[ -n "$sign_identity" && "$sign_identity" != "-" ]]; then
    dmg_flags=(--force --sign "$sign_identity")
    if security find-identity -v -p codesigning 2>/dev/null | grep -F "$sign_identity" | grep -q 'Developer ID Application:'; then
        dmg_flags+=(--timestamp)
    fi
    codesign "${dmg_flags[@]}" "$out"
fi

printf 'Packaged DMG: %s\n' "$out"
