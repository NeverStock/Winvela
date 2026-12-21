#!/bin/bash
# This optional integration test uses one throwaway login and a random test profile.
# The Rust test process needs its own signed bundle for private XPC service discovery.
set -euo pipefail
cd "$(dirname "$0")/.."
source .build/env.sh
export CARGO_TARGET_DIR="$ROOT/cargo-target" WINVELA_PREFIX="$ROOT/prefix"
stage=$(mktemp -d "$ROOT/tmp/test-access.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/Winvela.app"
binary="$app/Contents/MacOS/Winvela"
testbin=$(DYLD_LIBRARY_PATH="$ROOT/tools/rust/lib" cargo test --lib --no-run --locked --release --message-format=json |
    python3 -c 'import json,sys; files=[x["executable"] for x in map(json.loads,sys.stdin) if x.get("executable")]; assert len(files)==1; print(files[0])')
ditto --norsrc --noextattr "$ROOT/dist/Winvela.app" "$app"
cp "$testbin" "$binary"
bash scripts/sign-macos.sh "$app"
unset DYLD_LIBRARY_PATH
run_case() {
    "$binary" "library::tests::$1" --exact --ignored --test-threads=1 | tee "$stage/result"
    grep -q "test library::tests::$1 ... ok" "$stage/result"
}
run_case keychain_live
# The same signer alone must not let an unrelated identifier call the service.
fingerprint=$(codesign -d -r- "$app" 2>&1 | sed -n 's/^designated => .*leaf = H"\([0-9a-fA-F]*\)"$/\1/p')
[[ "$fingerprint" =~ ^[0-9a-fA-F]{40}$ ]]
codesign --force --options runtime --timestamp=none --identifier local.winvela.access.negative-test \
    --sign "$fingerprint" "$app"
run_case keychain_live_wrong_peer
# Conversely, even a service with the correct bundle identifier is rejected
# when it lacks the signing certificate. Change only the disposable test bundle.
codesign --force --sign - "$app/Contents/XPCServices/local.winvela.rdp.access.xpc"
codesign --force --options runtime --timestamp=none --identifier local.winvela.rdp \
    --sign "$fingerprint" "$app"
run_case keychain_live_wrong_peer
