#!/bin/bash
# Compile the pinned AppKit library directly. SwiftPM's extra executables and
# non-Apple image codecs are unnecessary and do not enter this dependency graph.
set -euo pipefail
: "${ROOT:?Source the build environment first}"
revision=2ac12e98beadedc67cd56e622285a38f369075b8 # SwiftTerm v1.99.6
digest=74d6ddfedc234daae0b2c72eb3ddbb93a6a9e058d21f3e69e7e070faff0114fa
archive="$ROOT/downloads/SwiftTerm-$revision.tar.gz"
dest="$ROOT/swiftterm"
frame_api="$(cd "$(dirname "$0")" && pwd)/SwiftTermFrame.swift"
mkdir -p "$ROOT/downloads" "$ROOT/tmp" "$dest"
scratch=$(mktemp -d "$ROOT/tmp/swiftterm.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
if [[ ! -f "$archive" ]]; then
    curl -fsSL --retry 2 "https://codeload.github.com/migueldeicaza/SwiftTerm/tar.gz/$revision" -o "$scratch/archive"
    mv "$scratch/archive" "$archive"
fi
[[ $(shasum -a 256 "$archive" | cut -d' ' -f1) == "$digest" ]] || {
    echo "SwiftTerm archive checksum mismatch." >&2
    exit 1
}
stamp=$( { cat "$0" "$frame_api"; xcrun swiftc --version 2>&1; xcrun --sdk macosx --show-sdk-build-version; } | shasum -a 256 | cut -d' ' -f1)
if [[ -s "$dest/libSwiftTerm.a" && -s "$dest/SwiftTerm.swiftmodule" && -s "$dest/LICENSE" &&
      -f "$dest/stamp" && $(cat "$dest/stamp") == "$stamp" ]]; then
    exit 0
fi
cd "$scratch"
tar -xzf "$archive" --strip-components=1 "SwiftTerm-$revision/Sources/SwiftTerm" \
    "SwiftTerm-$revision/Sources/SwiftTermBuildInfoGenerator" "SwiftTerm-$revision/swifterm-terminfo" "SwiftTerm-$revision/LICENSE"
# The generator runs on the host, including on Intel CI. The resulting Swift
# sources and the rest of the terminal module always target Apple silicon.
xcrun swiftc -swift-version 6 -parse-as-library Sources/SwiftTermBuildInfoGenerator/*.swift -o generator
SWIFTTERM_BUILD_TAG=v1.99.6 SWIFTTERM_BUILD_BRANCH=v1.99.6 SWIFTTERM_BUILD_DIRTY=false SWIFTTERM_BUILD_COMMIT="$revision" \
    ./generator . Generated/BuildInfo.swift Generated/Capabilities.swift
cp "$frame_api" Generated/
find Sources/SwiftTerm Generated -name '*.swift' -type f | LC_ALL=C sort > sources.txt
xcrun swiftc -swift-version 6 -target arm64-apple-macosx14.0 -parse-as-library \
    -O -whole-module-optimization -emit-library -static -module-name SwiftTerm \
    -emit-module -emit-module-path SwiftTerm.swiftmodule @sources.txt -o libSwiftTerm.a
xcrun lipo libSwiftTerm.a -verify_arch arm64
cp SwiftTerm.swiftmodule libSwiftTerm.a LICENSE "$dest/"
echo "$stamp" > "$dest/stamp"
