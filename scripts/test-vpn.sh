#!/bin/bash
set -euo pipefail
source .build/env.sh
export GOPATH="$ROOT/go-path" GOCACHE="$ROOT/go-cache" GOTOOLCHAIN=local
export PATH="$ROOT/tools/go/bin:$PATH" GOWORK=off GOENV=off
scratch=$(mktemp -d "$ROOT/tmp/vpn-test.XXXXXX")
cleanup_vpn_fixture() {
    if [[ -n "${server:-}" ]];then
        rm -f "$WINVELA_TEST_VPN_PATH"
        wait "$server" || true
    fi
    rm -rf "$scratch"
}
trap cleanup_vpn_fixture EXIT
(cd vpn && go test -mod=readonly -c -o "$scratch/gateway" .)
export WINVELA_TEST_VPN_PATH="$scratch/client.conf"
modes=(0 1)
if [[ "${1:-}" == "--ssh" ]];then
    test -n "$WINVELA_TEST_SSH_PORT"
    modes=(1)
else
    unset WINVELA_TEST_SSH_PORT
fi
if [[ "${2:-}" == "--openvpn" || "${1:-}" == "--openvpn" ]];then
    test -x "$WINVELA_OPENVPN_TEST_SERVER"
    modes=(udp tcp)
    if [[ -n "${WINVELA_TEST_SSH_PORT:-}" ]];then
        case "${WINVELA_OPENVPN_PROTOCOL:-udp}" in
            udp|tcp) modes=("${WINVELA_OPENVPN_PROTOCOL:-udp}") ;;
            *) exit 2 ;;
        esac
    fi
    export WINVELA_TEST_VPN_PATH="$scratch/client.ovpn"
fi
unset WINVELA_TEST_OPENVPN
for mode in "${modes[@]}";do
    if [[ "$mode" == udp || "$mode" == tcp ]];then
        export WINVELA_TEST_OPENVPN="$mode"
        echo "OpenVPN / $mode"
    else
        export WINVELA_TEST_AWG="$mode"
    fi
    "$scratch/gateway" -test.run '^TestLocalGateway$' &
    server=$!
    for i in {1..100};do
        [[ -s "$WINVELA_TEST_VPN_PATH" ]] && break
        kill -0 "$server"
        sleep 0.05
    done
    test -s "$WINVELA_TEST_VPN_PATH"
    if [[ -n "${WINVELA_TEST_SSH_PORT:-}" ]];then
        export CARGO_TARGET_DIR="$ROOT/cargo-target" WINVELA_PREFIX="$ROOT/prefix"
        export DYLD_LIBRARY_PATH="$ROOT/tools/rust/lib"
        cargo test --locked --release --lib ssh_tests -- --nocapture --test-threads=1
    else
        WINVELA_TEST_NLA=1 SERVER_UDP=--udp bash scripts/test.sh
    fi
    rm -f "$WINVELA_TEST_VPN_PATH"
    wait "$server"
    server=""
done
