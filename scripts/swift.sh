#!/bin/bash
set -eu
source .build/env.sh
export CLANG_MODULE_CACHE_PATH="$ROOT/clang-cache" SWIFT_MODULECACHE_PATH="$ROOT/swift-cache"
args=(-swift-version 5 -target arm64-apple-macosx14.0 -parse-as-library -import-objc-header mac/Bridge.h -module-name Winvela)
sdk_version=$(xcrun --show-sdk-version)
if (( ${sdk_version%%.*} >= 27 )); then args+=(-D WINVELA_SDK_27_OR_NEWER); fi
if [[ "${1:-}" == check ]];then
   xcrun swiftc "${args[@]}" -typecheck mac/*.swift
   exit
fi
mode=(-O -whole-module-optimization)
if [[ "${1:-}" == preview ]];then mode=(-D PREVIEW); fi
xcrun swiftc "${args[@]}" "${mode[@]}" mac/*.swift "$ROOT/cargo-target/release/libwinvela_rdp.a" \
 -framework Security -framework AVFoundation -framework Metal -framework IOKit -framework Carbon \
 -framework VideoToolbox -framework CoreMedia -framework CoreVideo -framework CoreAudio \
 -framework AudioToolbox -framework AVFAudio -o "$ROOT/winvela-${1:-release}"
