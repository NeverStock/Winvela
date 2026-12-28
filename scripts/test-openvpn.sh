#!/bin/bash
# Optional live interoperability test. Unmodified OpenVPN, loopback, a private
# socket pair in place of a TUN, synthetic CA and client, no sudo or system VPN.
set -euo pipefail
cd "$(dirname "$0")/.."
source .build/env.sh
prefix="$ROOT/prefix"
test -f "$prefix/lib/libssl.a" || { echo "Run bash build-macos.sh check first" >&2; exit 1; }
export PATH="$ROOT/tools/go/bin:$PATH" GOPATH="$ROOT/go-path" GOCACHE="$ROOT/go-cache"
export GOTOOLCHAIN=local GOWORK=off GOENV=off
export CARGO_ENCODED_RUSTFLAGS="--remap-path-prefix=$ROOT=winvela-build"
export DYLD_LIBRARY_PATH="$ROOT/tools/rust/lib"
version=2.6.24
archive="openvpn-$version.tar.gz"
sha=159bd402bac1dfba4aafb021bf788be6a18b2238d1214d60fdc6713a72cf1f32
target="$ROOT/tmp/openvpn-test-$version"
mkdir -p "$target"
export WINVELA_OPENVPN_TEST_SERVER="$target/openvpn-$version/src/openvpn/openvpn"
if [[ ! -x "$WINVELA_OPENVPN_TEST_SERVER" ]]; then
    (
        cd "$target"
        curl --fail --retry 3 --location "https://build.openvpn.net/downloads/releases/$archive" -o "$archive"
        echo "$sha  $archive" | shasum -a 256 -c -
        tar xzf "$archive"
        cd "openvpn-$version"
        export OPENSSL_CFLAGS="-I$prefix/include"
        export OPENSSL_LIBS="$prefix/lib/libssl.a $prefix/lib/libcrypto.a -framework CoreFoundation -framework Security"
        ./configure --disable-lzo --disable-lz4 --disable-plugins --disable-plugin-auth-pam \
            --disable-plugin-down-root --disable-dco --disable-dependency-tracking --disable-pkcs11
        make -j4
    )
fi
(cd vpn && go test -mod=readonly -count=1 -timeout=60s -run '^TestOpen' -v .)
bash scripts/test-vpn.sh --openvpn
if [[ "${1:-}" == --ssh ]]; then
    for proto in udp tcp; do
        WINVELA_OPENVPN_PROTOCOL="$proto" bash scripts/test-ssh.sh bash scripts/test-vpn.sh --ssh --openvpn
    done
fi
