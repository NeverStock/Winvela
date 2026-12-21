#!/bin/bash
# Sign only the final staged application, including resource-only updates.
set -euo pipefail
die() { printf '%s\n' "$*" >&2; exit 1; }
[[ $# == 1 ]] || die "Usage: bash scripts/sign-macos.sh /path/to/staged/Winvela.app"
app=$1
installed=/Applications/Winvela.app
identifier=local.winvela.rdp
keychain="$HOME/Library/Keychains/login.keychain-db"
name='Winvela Local Code Signing'
[[ -d "$app" && ! "$app" -ef "$installed" ]] || die "Sign a staging copy, not the installed application."
[[ $(/usr/bin/plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist") == "$identifier" ]] ||
    die "Wrong Winvela bundle identifier."

# A local self-signed identity need not be a system trust anchor. Resolve its
# exact name to one certificate fingerprint and use that fingerprint throughout.
[[ -f "$keychain" ]] || die "Missing login keychain."
fingerprint=$(/usr/bin/security find-identity -p codesigning "$keychain" |
    /usr/bin/awk -F '"' -v name="$name" '$2 == name {split($1, parts, " "); print parts[2]}' |
    /usr/bin/sort -u)
[[ "$fingerprint" =~ ^[0-9a-fA-F]{40}$ ]] ||
    die "Expected one '$name' identity in the login keychain. Signing stopped."
requirement="identifier \"$identifier\" and certificate leaf = H\"$fingerprint\""
if [[ -d "$installed" ]]; then
    # Allow a first upgrade from the original ad hoc build. Once signed, a
    # replacement certificate, even with the same name, must not silently pass.
    info=$(/usr/bin/codesign -dv "$installed" 2>&1)
    if ! /usr/bin/grep -qx 'Signature=adhoc' <<< "$info"; then
        /usr/bin/codesign --verify --deep --strict -R="$requirement" "$installed" ||
            die "The installed Winvela uses a different signing identity or is damaged."
    fi
fi
source "$(dirname "$0")/access-service.sh"
# Do not deep-sign nested code. Preserve the exact signature of Winvela Access.
# Restrict loader environment variables even with a local signing certificate.
/usr/bin/codesign --force --options runtime --keychain "$keychain" --sign "$fingerprint" --timestamp=none "$app"
/usr/bin/codesign --verify --deep --strict "$app"
/usr/bin/codesign --verify --strict -R="$requirement" "$app"
