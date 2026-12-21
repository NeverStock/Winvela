#!/bin/bash
# Build the same XPC service for an isolated check and for first-time signing.
set -euo pipefail
target=${1:?Expected an empty XPC service path}
sources="$(cd "$(dirname "$0")/../native/keychain" && pwd)"
[[ ! -e "$target" && ! -L "$target" ]] || { echo "Service already exists" >&2; exit 1; }
mkdir -p "$target/Contents/"{MacOS,Resources}
cp "$sources/Info.plist" "$target/Contents/"
plutil -lint "$target/Contents/Info.plist"
(cd "$sources" && shasum -a 256 Access.m Info.plist Protocol.h | shasum -a 256 | awk '{print $1}') \
    > "$target/Contents/Resources/source.sha256"
xcrun clang -target arm64-apple-macosx14.0 -fobjc-arc -Os -Wall -Werror -Wno-deprecated-declarations \
    "$sources/Access.m" -framework Foundation -framework Security \
    -o "$target/Contents/MacOS/Winvela Access"
