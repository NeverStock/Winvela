#!/bin/bash
set -e
source .build/env.sh
export CARGO_TARGET_DIR="$ROOT/cargo-target" WINVELA_PREFIX="$ROOT/prefix"
export DYLD_LIBRARY_PATH="$ROOT/prefix/lib:$ROOT/tools/rust/lib"
export HOME="$ROOT/test/home"
mkdir -p "$HOME"
export TEST_CERT=$(openssl x509 -in "$ROOT/test/cert.pem" -outform DER | shasum -a 256 | cut -d' ' -f1)
(cd "$ROOT/test"; exec "$ROOT/rdp/server/Sample/sfreerdp-server" --port=33967 --cert=cert.pem --key=key.pem ${SERVER_UDP---udp}) > "$ROOT/test/server.log" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
sleep 1
kill -0 "$pid"
lsof -nP -p "$pid" -a -iTCP || true
if [[ -n "$WINVELA_TEST_VPN_PATH" ]];then
    cargo test --release --locked session::tests::loopback -- --exact --ignored --nocapture --test-threads=1
    grep -m1 'verified mouse' "$ROOT/test/server.log"
    exit 0
fi
if [[ -n "$WINVELA_AUDIO_PROBE" ]]; then
    cargo test --release --locked --features audio-probe session::tests::loopback -- --exact --ignored --nocapture --test-threads=1
    for expected in 'playback=1 microphone=1' 'playback=0 microphone=1' 'playback=1 microphone=0' 'playback=0 microphone=0' 'RDPSND confirmed' 'AUDIN synthetic PCM'; do
        grep -m1 -F "verified $expected" "$ROOT/test/server.log"
    done
    # Two ordinary sessions and one initially muted live session negotiate each direction.
    test "$(grep -c 'silent output sent' "$ROOT/test/server.log")" -eq 3
    test "$(grep -c 'verified AUDIN synthetic PCM' "$ROOT/test/server.log")" -eq 4
    exit 0
fi
if [[ -n "$WINVELA_NO_DISP" ]]; then
    cargo test --release --locked live_resize -- --ignored --nocapture
    if grep -q "verified layout" "$ROOT/test/server.log";then exit 1;fi
    exit 0
fi
cargo test --release --locked -- --include-ignored --nocapture --test-threads=1 --skip keychain_live --skip local_export
for settings in '1024x768 scale=125 device=100' '1280x800 scale=150 device=100' '1280x800 scale=100 device=100';do
 grep -m 1 -F "verified display $settings" "$ROOT/test/server.log"
done
for requested in 1462x898 3024x1898 912x640; do
 grep -m1 -F "verified layout $requested scale=150 device=100" "$ROOT/test/server.log"
done
