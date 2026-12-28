#!/bin/bash
# Isolated, checksummed Go toolchain for the userspace tunnel only.
set -euo pipefail
cd "$(dirname "$0")/.."
base="$PWD/.build"
case "$(uname -m)" in
  arm64) host=arm64; sum=8b4ad658d0e26c675a8ea1577dd19720e0abaa71d1b74745fb780e271889674d ;;
  x86_64) host=amd64; sum=2fe7122cfcb50fd1e41e804402900c9ff142bd00aa9e4ffaa0de4f0340b0b5e6 ;;
  *) exit 1 ;;
esac
export GOPATH="$base/go-path" GOCACHE="$base/go-cache" GOTOOLCHAIN=local
export GOROOT="$base/tools/go" GOENV=off GOWORK=off GOFLAGS=-mod=readonly
export PATH="$GOROOT/bin:$PATH" MACOSX_DEPLOYMENT_TARGET=14.0
version=go1.26.12
if [[ ! -f "$GOROOT/VERSION" || "$(head -1 "$GOROOT/VERSION")" != "$version" ]]; then
    archive="$version.darwin-$host.tar.gz"
    mkdir -p "$base/downloads" "$base/tools"
    curl --retry 3 --fail --location "https://dl.google.com/go/$archive" -o "$base/downloads/$archive"
    echo "$sum  $base/downloads/$archive" | shasum -a 256 -c -
    if [[ -d "$GOROOT" ]];then mv "$GOROOT" "$GOROOT.old-$(date +%s)";fi
    tar -xzf "$base/downloads/$archive" -C "$base/tools"
fi
cd vpn
if [[ "$1" == test ]];then
    go test -count=1 -timeout 60s ./...
    go mod verify
    exit
fi
case "$1" in
  aarch64) export GOARCH=arm64; arch=arm64 ;;
  x86_64) export GOARCH=amd64; arch=x86_64 ;;
  *) exit 1;;
esac
export CGO_ENABLED=1 CC=clang CGO_CFLAGS="-arch $arch -O2" CGO_LDFLAGS="-arch $arch"
go build -buildvcs=false -trimpath -buildmode=c-archive -o "$2/libwvpn.a" .
go list -deps -f '{{with .Module}}{{if not .Main}}{{.Path}} {{.Version}} {{.Dir}}{{end}}{{end}}' . | sort -u > "$WINVELA_PREFIX/vpn-modules.txt"
