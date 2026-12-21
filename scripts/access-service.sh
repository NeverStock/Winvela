#!/bin/bash
# Sourced by sign-macos.sh. Only a deliberate service change may rotate its CDHash.
set -euo pipefail
service_id="local.winvela.rdp.access"
relative="Contents/XPCServices/$service_id.xpc"
old="$installed/$relative"
target="$app/$relative"
sources="$(cd "$(dirname "${BASH_SOURCE[0]}")/../native/keychain" && pwd)"
service_rule="identifier \"$service_id\" and certificate leaf = H\"$fingerprint\""
recipe=$(cd "$sources" && shasum -a 256 Access.m Info.plist Protocol.h | shasum -a 256 | awk '{print $1}')
check_service() {
    [[ -d "$1" && ! -L "$1" ]] || die "Missing or linked Winvela Access service."
    /usr/bin/codesign --verify --strict -R="$service_rule" "$1" || die "Winvela Access signature mismatch."
    [[ "$(cat "$1/Contents/Resources/source.sha256")" == "$recipe" ]] ||
        die "Access sources changed. Review the service changes and use WINVELA_REBUILD_ACCESS=1 to rotate it."
}
[[ ! -L "$app/Contents/XPCServices" && ! -L "$target" ]] || die "Linked XPC service path."
mkdir -p "$app/Contents/XPCServices"
if [[ -d "$old" && "${WINVELA_REBUILD_ACCESS:-0}" != 1 ]];then
    check_service "$old"
    if [[ ! -e "$target" ]];then
        /usr/bin/ditto --norsrc --noextattr "$old" "$target"
    fi
    /usr/bin/diff -qr "$old" "$target" || die "Winvela Access must match the installed service."
    echo "Reused signed Winvela Access"
elif [[ ! -e "$target" ]];then
    bash "$(dirname "${BASH_SOURCE[0]}")/compile-access.sh" "$target"
    /usr/bin/codesign --keychain "$keychain" --sign "$fingerprint" --options runtime --timestamp=none "$target"
    echo "Created signed Winvela Access"
fi
check_service "$target"
