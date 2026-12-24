#!/bin/bash
# From the project root, run bash build-macos.sh [check|test|preview].
set -euo pipefail
cd "$(dirname "$0")"
[[ "$(uname -m)" == arm64 && "$(uname -s)" == Darwin ]] || { echo "Requires macOS on arm64"; exit 1; }
mode="${1:-build}"
case "$mode" in
  check) python3 scripts/check-repository.py ;;
  build|test|preview) ;;
  *) echo "Usage: bash build-macos.sh [check|test|preview]" >&2; exit 2 ;;
esac
mkdir -p .build/{src,tools,downloads,prefix,tmp}
cp scripts/native/*.{sh,py,h,c,txt} .build/
source .build/env.sh
# Strip developer paths from Rust source locations in distributed binaries.
if [[ -z "${CARGO_ENCODED_RUSTFLAGS:-}" && -z "${RUSTFLAGS:-}" ]]; then
  export CARGO_ENCODED_RUSTFLAGS="--remap-path-prefix=$ROOT=winvela-build"
fi
export CARGO_BUILD_JOBS=8 CARGO_TARGET_DIR="$ROOT/cargo-target" WINVELA_PREFIX="$ROOT/prefix"
(
  cd .build
  if [[ ! -x tools/rust/bin/rustc || ! -x tools/py/bin/cmake ]]; then bash tools.sh; fi
  if [[ ! -f prefix/.ssl-portable-3.5.10 || ! -f prefix/lib/libssl.a || ! -d src/freerdp-3.35.0 ]]; then bash deps.sh; fi
  bash rdplib.sh
)
export DYLD_LIBRARY_PATH="$ROOT/tools/rust/lib"
bash scripts/package.sh "$mode"
if [[ "$mode" != build ]]; then
  xcrun swiftc -swift-version 5 mac/UpdateFeed.swift scripts/test-updates.swift -o "$ROOT/test-updates"
  "$ROOT/test-updates"
  (cd .build && bash prepare-test.sh)
  WINVELA_TEST_NLA=1 SERVER_UDP=--udp bash scripts/test.sh
  for kind in mouse keyboard unicode_keyboard;do grep -q "verified $kind" "$ROOT/test/server.log";done
  WINVELA_TEST_NLA=1 SERVER_UDP='' bash scripts/test.sh
  WINVELA_TEST_NLA=1 WINVELA_NO_DISP=1 SERVER_UDP='' bash scripts/test.sh
  WINVELA_TEST_NLA=1 WINVELA_AUDIO_PROBE=1 SERVER_UDP="" bash scripts/test.sh
  if [[ "$mode" == preview ]];then bash scripts/ui-check.sh;fi
fi
