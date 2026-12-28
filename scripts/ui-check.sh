#!/bin/bash
set -eu
source .build/env.sh
vnc_fixture="$PWD/scripts/vnc-preview.py"
export WINVELA_TEST_LOCALES="$PWD/mac/Locales"
bash scripts/swift.sh preview
bash scripts/test-assistance-peer.sh --ui
bash scripts/test-assistance-peer.sh --mcp
export DYLD_LIBRARY_PATH="$ROOT/prefix/lib:$ROOT/tools/rust/lib"
cd "$ROOT/test"
export HOME="$ROOT/test/home"
mkdir -p "$HOME"
export WINVELA_PREVIEW_HOME="$(mktemp -d "$ROOT/test/preview.XXXXXX")"
export TEST_CERT=$(openssl x509 -in cert.pem -outform DER | shasum -a 256 | cut -d' ' -f1)
WINVELA_TEST_CLIP=1 WINVELA_TEST_NLA=1 "$ROOT/rdp/server/Sample/sfreerdp-server" --port=33967 --cert=cert.pem --key=key.pem --udp > ui-server.log 2>&1 &
pid=$!
port_file="$WINVELA_PREVIEW_HOME/vnc.port"
python3 "$vnc_fixture" "$port_file" &
vnc_pid=$!
cleanup_preview_servers() {
    kill "$pid" 2>/dev/null || true
    if [[ -n "$vnc_pid" ]]; then kill "$vnc_pid" 2>/dev/null || true; fi
}
trap cleanup_preview_servers EXIT
sleep 1
kill -0 "$pid" "$vnc_pid"
WINVELA_TEST_VNC_PORT="$(cat "$port_file")"
export WINVELA_TEST_VNC_PORT
"$ROOT/winvela-preview"
wait "$vnc_pid"
vnc_pid=""
# One press in the main window and one in a detached desktop.
for state in down up; do
    test "$(grep -Fc "verified Ctrl+F $state" ui-server.log)" -eq 2
done
test "$(grep -Fc "verified file relayed between desktops" ui-server.log)" -eq 1
