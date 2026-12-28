#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="${ROOT:-$PWD/.build}"
export WINVELA_PREFIX="$ROOT/prefix"
export CARGO_TARGET_DIR="$ROOT/cargo-target"
export MACOSX_DEPLOYMENT_TARGET=14.0
export CLANG_MODULE_CACHE_PATH="$ROOT/clang-cache"
export SWIFT_MODULECACHE_PATH="$ROOT/swift-cache"
# Fail a package build if either native audio backend was compiled out.
nm "$ROOT/prefix/lib/libfreerdp-client3.a" > "$ROOT/audio-symbols.txt"
for channel in audin rdpsnd; do
  grep -q " _mac_freerdp_${channel}_client_subsystem_entry$" "$ROOT/audio-symbols.txt" || {
    echo "Missing native macOS audio backend for $channel" >&2
    exit 1
  }
done
cargo build --locked --release
if [[ "${1:-}" == check ]]; then
    # This tree never enters dist or the signing path, even on a developer Mac.
    scratch="$(mktemp -d "$ROOT/tmp/check.XXXXXX")"
    trap 'rm -rf "$scratch"' EXIT
    app="$scratch/Winvela.app"
else
    app="$ROOT/dist/Winvela.app"
    if [ -e "$app" ];then mv "$app" "$ROOT/dist/previous-$(date +%s).app";fi
fi
bundle="$app/Contents"
mkdir -p "$bundle"/{Resources,MacOS}
cp scripts/Info.plist "$bundle/"
plutil -lint "$bundle/Info.plist"
bash scripts/swift.sh release "$ROOT"
cp "$ROOT/winvela-release" "$bundle/MacOS/Winvela"
strip -x "$bundle/MacOS/Winvela"
xcrun swiftc scripts/Icon.swift -o "$ROOT/icon-tool"
iconset="$(mktemp -d "$ROOT/tmp/icons.XXXXXX")/Winvela.iconset"
"$ROOT/icon-tool" mac/Assets/Winvela.png "$iconset"
iconutil -c icns "$iconset" -o "$bundle/Resources/Winvela.icns"
python3 scripts/notices.py "$ROOT" "$bundle/Resources/Notices.txt"
cp docs/guide.md "$bundle/Resources/README.md"
cp docs/mcp.md docs/vpn.md "$bundle/Resources/"
cp LICENSE "$bundle/Resources/"
python3 scripts/check-locales.py
cp -R mac/Locales/*.lproj "$bundle/Resources/"
if [[ "${1:-}" == check ]]; then
    service="$bundle/XPCServices/local.winvela.rdp.access.xpc"
    bash scripts/compile-access.sh "$service"
    for binary in "$bundle/MacOS/Winvela" "$service/Contents/MacOS/Winvela Access"; do
        test -x "$binary"
        xcrun lipo "$binary" -verify_arch arm64
    done
    test -s "$bundle/Resources/Winvela.icns"
    test -s "$bundle/Resources/Notices.txt"
    echo "Checked Winvela and Winvela Access (arm64) without a signing identity."
    exit 0
fi
bash scripts/sign-macos.sh "$app"
echo "$app"
