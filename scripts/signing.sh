# Sourced by build-app.sh and package-dmg.sh.
configure_signing() {
    local pin_file="$HOME/Library/Application Support/Chrome Profile Pilot/signing-identity"
    local pin="" requested="${PILOT_SIGN_IDENTITY:-}" identity

    if [[ -f "$pin_file" ]]; then
        pin="$(cat "$pin_file")" || return 1
        if ! [[ "$pin" =~ ^[[:xdigit:]]{40}$ ]]; then
            echo "Invalid signing fingerprint in $pin_file." >&2
            return 1
        fi
    fi

    sign_identity="$(printf '%s' "${pin:-$requested}" | tr '[:lower:]' '[:upper:]')"
    if ! [[ "$sign_identity" =~ ^[[:xdigit:]]{40}$ ]]; then
        echo "Set a certificate SHA-1 fingerprint in $pin_file or PILOT_SIGN_IDENTITY." >&2
        return 1
    fi
    if [[ -n "$requested" && "$(printf '%s' "$requested" | tr '[:lower:]' '[:upper:]')" != "$sign_identity" ]]; then
        echo "PILOT_SIGN_IDENTITY conflicts with the pinned certificate in $pin_file." >&2
        return 1
    fi

    # A local self-signed identity can sign code without adding a trusted root.
    identity="$(security find-identity -p codesigning | awk -v fp="$sign_identity" '$2 == fp && !found {print; found=1}')"
    if [[ -z "$identity" ]]; then
        echo "Pinned signing identity $sign_identity is missing from the keychain." >&2
        return 1
    fi
    sign_flags=(--force --sign "$sign_identity")
    if [[ "$identity" == *'"Developer ID Application:'* ]]; then
        sign_flags+=(--timestamp)
    else
        sign_flags+=(--timestamp=none)
    fi
    signer_requirement="certificate leaf = H\"$sign_identity\""
}
