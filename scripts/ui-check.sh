#!/bin/bash
set -eu
source .build/env.sh
export WINVELA_TEST_LOCALES="$PWD/mac/Locales"
bash scripts/swift.sh preview
export DYLD_LIBRARY_PATH="$ROOT/prefix/lib:$ROOT/tools/rust/lib"
cd "$ROOT/test"
export HOME="$ROOT/test/home"
mkdir -p "$HOME"
export WINVELA_PREVIEW_HOME="$(mktemp -d "$ROOT/test/preview.XXXXXX")"
export TEST_CERT=$(openssl x509 -in cert.pem -outform DER | shasum -a 256 | cut -d' ' -f1)
WINVELA_TEST_CLIP=1 WINVELA_TEST_NLA=1 "$ROOT/rdp/server/Sample/sfreerdp-server" --port=33967 --cert=cert.pem --key=key.pem --udp > ui-server.log 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
sleep 1
kill -0 "$pid"
"$ROOT/winvela-preview"
# One press in the main window and one in a detached desktop.
for state in down up; do
    test "$(grep -Fc "verified Ctrl+F $state" ui-server.log)" -eq 2
done
