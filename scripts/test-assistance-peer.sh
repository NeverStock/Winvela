#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source .build/env.sh
export HOME="$ROOT/test/home"
mkdir -p "$HOME"
export DYLD_LIBRARY_PATH="$ROOT/prefix/lib"
testdir="$(mktemp -d "$ROOT/tmp/assistance-peer.XXXXXX")"
pid=""
cleanup(){
  if [[ -n "$pid" ]]; then
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
  fi
  rm -rf "$testdir"
}
trap cleanup EXIT
xcrun clang -std=c17 -DWV_CONTROL_TIMEOUT_MS=600 -I"$ROOT/prefix/include/freerdp3" -I"$ROOT/prefix/include/winpr3" \
  -I"$ROOT/prefix/include" native/assistance_view.c scripts/test-assistance-peer.c \
  -L"$ROOT/prefix/lib" -L"$ROOT/prefix/lib/freerdp3" \
  -lfreerdp-client3 -lremdesk-common -lrdpsnd-common -lfreerdp3 -lwinpr3 -lssl -lcrypto \
  -framework IOKit -framework Carbon -framework VideoToolbox -framework CoreMedia -framework CoreVideo \
  -framework CoreAudio -framework AudioToolbox -framework AVFoundation -framework AVFAudio -framework AppKit -framework Security \
  -o "$testdir/probe"
# Build the expected PublicKeyBlob independently from the ephemeral sample peer's
# own RSA-2048 test certificate, without obtaining a pin from the connection.
pin=$(openssl x509 -in "$ROOT/test/cert.pem" -noout -modulus | python3 -c '
import hashlib,struct,base64,sys
n=bytes.fromhex(sys.stdin.read().strip().split("=")[1])[::-1]
assert len(n)==256
blob=struct.pack("<4sIIII",b"RSA1",264,2048,255,65537)+n+bytes(8)
print("SHA256:"+base64.b64encode(hashlib.sha256(blob).digest()).decode())')
if [[ "${1:-}" == --ui || "${1:-}" == --mcp ]]; then
  export WINVELA_TEST_LOCALES="$PWD/mac/Locales"
  export WINVELA_PREVIEW_HOME="$testdir/preview"
  mkdir "$WINVELA_PREVIEW_HOME"
  (cd "$ROOT/test"; export WINVELA_TEST_ASSISTANCE=rc-ui; exec "$ROOT/rdp/server/Sample/sfreerdp-server" --port=33968 --cert=cert.pem --key=key.pem) >"$testdir/server.log" 2>&1 &
  pid=$!
  sleep 0.4
  kill -0 "$pid"
  if [[ "$1" == --mcp ]]; then
    WINVELA_RA_PREVIEW_PIN="$pin" python3 scripts/test-mcp.py
    [[ $(grep -c 'verified keyboard' "$testdir/server.log") == 2 ]]
    [[ $(grep -c 'verified unicode_keyboard' "$testdir/server.log") == 2 ]]
  else
    (cd "$ROOT/test"; WINVELA_RA_PREVIEW_PIN="$pin" WINVELA_ONLY_INVITATION=1 WINVELA_RA_TEST_CONTROL=1 "$ROOT/winvela-preview")
  fi
  grep -q 'verified end control' "$testdir/server.log"
  [[ $(awk '/^assistance pointer /{print $3,$4,$5}' "$testdir/server.log" | xargs) == '9000 640 400 1000 640 400' ]]
  exit 0
fi
for mode in key early earlygrant deny mismatch invalid expired wait password other pending unconfirmed windows accept update revoke withdraw \
  rc-end rc-take rc-esc rc-view rc-pause rc-reject rc-deny rc-malformed rc-silent rc-late rc-flags rc-foreign rc-drop rc-disconnect; do
  expected="$pin"
  if [[ "$mode" == key ]]; then expected="SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="; fi
  (cd "$ROOT/test"; export WINVELA_TEST_ASSISTANCE="$mode"; exec "$ROOT/rdp/server/Sample/sfreerdp-server" --port=33968 --cert=cert.pem --key=key.pem) >"$testdir/server.log" 2>&1 &
  pid=$!
  sleep 0.35
  kill -0 "$pid"
  "$testdir/probe" "$mode" "$expected" || { tail -15 "$testdir/server.log"; exit 1; }
  kill "$pid"
  wait "$pid" 2>/dev/null || true
  pid=""
  if [[ "$mode" == rc-* ]]; then
    grep -q 'verified control request' "$testdir/server.log"
    case "$mode" in
      rc-end|rc-take|rc-esc|rc-view|rc-pause|rc-disconnect)
        keys='30 down 30 up'
        pointer='0800 9000 1000 a000 2000 0278'
        if [[ "$mode" == rc-end ]]; then
          keys+=' 42 down 42 up'
          pointer+=' 9000 1000'
        fi
        [[ $(awk '/^assistance key /{print $3,$4}' "$testdir/server.log" | xargs) == "$keys" ]]
        [[ $(awk '/^assistance pointer /{print $3}' "$testdir/server.log" | xargs) == "$pointer" ]]
        ! grep '^assistance pointer ' "$testdir/server.log" | grep -vq ' 234 125$' || exit 1 ;;
      *) ! grep -Eq '^assistance (key|pointer) ' "$testdir/server.log" || exit 1 ;;
    esac
    case "$mode" in
      rc-end|rc-malformed|rc-silent|rc-late|rc-flags|rc-foreign) grep -q 'verified end control' "$testdir/server.log" ;;
    esac
  fi
  if [[ "$mode" == key ]]; then
    ! grep -q 'verified display' "$testdir/server.log" || exit 1
  else
    if [[ "$mode" != early && "$mode" != earlygrant ]]; then grep -q 'verified assistance v2 exchange' "$testdir/server.log"; fi
    grep -q 'verified assistance channel isolation' "$testdir/server.log" || { tail -12 "$testdir/server.log"; exit 1; }
  fi
done
