#!/bin/bash
# Optional SSH checks use AsyncSSH and bcrypt in .build/tmp/ssh-test-env
# or in the interpreter provided by WINVELA_SSH_PYTHON.
set -euo pipefail
cd "$(dirname "$0")/.."
source .build/env.sh
python="${WINVELA_SSH_PYTHON:-$ROOT/tmp/ssh-test-env/bin/python}"
if [[ ! -x "$python" ]]; then
    echo "Install asyncssh and bcrypt in .build/tmp/ssh-test-env or set WINVELA_SSH_PYTHON." >&2
    exit 1
fi
if [[ "${1:-}" == "--timing" || "${1:-}" == "--vnc" ]]; then
    export WINVELA_ONLY_SSH=1
    if [[ "$1" == "--timing" ]]; then export WINVELA_TEST_SSH_TIMING=1; fi
    export WINVELA_TEST_SSH_ECHO_MS="${WINVELA_TEST_SSH_ECHO_MS:-26}"
    export WINVELA_TEST_LOCALES="$PWD/mac/Locales"
    bash scripts/swift.sh preview
fi
sandbox="$(mktemp -d "$ROOT/tmp/ssh.XXXXXX")"
"$python" scripts/ssh-fixture.py "$sandbox" &
pid=$!
cleanup_ssh_fixture() {
    if [[ -n "${vnc_pid:-}" ]]; then kill "$vnc_pid" 2>/dev/null || true; fi
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    rm -rf "$sandbox"
}
trap cleanup_ssh_fixture EXIT
for ((n=0; n<200; ++n)); do
    [[ -s "$sandbox/info" ]] && break
    kill -0 "$pid"
    sleep 0.05
done
read -r WINVELA_TEST_SSH_PORT WINVELA_TEST_SSH_FP < "$sandbox/info"
export WINVELA_TEST_SSH_PORT WINVELA_TEST_SSH_FP WINVELA_TEST_SSH_ROOT="$sandbox/remote"
export WINVELA_TEST_SSH_KEY="$sandbox/client" WINVELA_TEST_SSH_LOCKED_KEY="$sandbox/client-locked"
if [[ "${1:-}" == "--vnc" ]]; then
    "$python" scripts/vnc-preview.py "$sandbox/vnc-port" &
    vnc_pid=$!
    for ((n=0; n<100; ++n)); do
        [[ -s "$sandbox/vnc-port" ]] && break
        kill -0 "$vnc_pid"
        sleep 0.05
    done
    WINVELA_TEST_SSH_VNC_PORT="$(cat "$sandbox/vnc-port")"
    export WINVELA_TEST_SSH_VNC_PORT
fi
if [[ "${1:-}" == "--timing" || "${1:-}" == "--vnc" ]]; then
    export WINVELA_PREVIEW_HOME="$sandbox/preview"
    mkdir "$WINVELA_PREVIEW_HOME"
    (cd "$WINVELA_PREVIEW_HOME" && HOME="$WINVELA_PREVIEW_HOME" "$ROOT/winvela-preview")
    if [[ "$1" == "--vnc" ]]; then
        wait "$vnc_pid"
        vnc_pid=""
        test -f "$sandbox/vnc-forwarded"
    fi
elif [[ $# -gt 0 ]]; then
    "$@"
else
    export CARGO_TARGET_DIR="$ROOT/cargo-target" WINVELA_PREFIX="$ROOT/prefix"
    export OPENSSL_DIR="$ROOT/prefix" OPENSSL_STATIC=1
    export DYLD_LIBRARY_PATH="$ROOT/tools/rust/lib"
    export CARGO_ENCODED_RUSTFLAGS="--remap-path-prefix=$ROOT=winvela-build"
    cargo test --locked --release --lib ssh_tests -- --nocapture
fi
