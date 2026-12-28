#!/bin/bash
# Exercise the FreeRDP invitation reader with upstream's fixed examples only.
# No user file, password prompt, network connection or Keychain operation.
set -euo pipefail
cd "$(dirname "$0")/.."
source .build/env.sh
testdir="$(mktemp -d "$ROOT/tmp/assistance.XXXXXX")"
trap 'rm -rf "$testdir"' EXIT
xcrun clang -std=c17 -I"$ROOT/prefix/include/freerdp3" -I"$ROOT/prefix/include/winpr3" \
  -I"$ROOT/prefix/include" -I"$ROOT/src/freerdp-3.35.0/libfreerdp/common/test" \
  -c scripts/test-assistance.c -o "$testdir/probe.o"
xcrun swiftc -swift-version 5 -import-objc-header mac/Bridge.h mac/AssistanceInvitation.swift scripts/test-assistance.swift scripts/assistance-policy.swift "$testdir/probe.o" \
  -L"$ROOT/prefix/lib" -L"$ROOT/prefix/lib/freerdp3" \
  -lfreerdp-client3 -lremdesk-common -lrdpsnd-common -lfreerdp3 -lwinpr3 -lssl -lcrypto \
  -framework IOKit -framework Carbon -framework VideoToolbox -framework CoreMedia -framework CoreVideo \
  -framework CoreAudio -framework AudioToolbox -framework AVFAudio -framework AppKit -framework Security \
  -o "$testdir/assistance"
"$testdir/assistance"
