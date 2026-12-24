#!/bin/bash
set -e
source ./env.sh
cd downloads
download(){
 local f=${1##*/}
 if [[ ! -f "$f" ]];then curl -fLsS --retry 2 -o "$f" "$1"; fi
 echo "$2  $f" | shasum -a 256 -c -
 if [[ ! -d "../src/${f%.tar.gz}" ]]; then tar xf "$f" -C ../src;fi
}
download https://pub.freerdp.com/releases/freerdp-3.35.0.tar.gz 573106e98d0a5cc74d7321ac0966bc0a73a5e02f2c0acca72a2de30fbe39acb8 &
pid=$!
download https://github.com/openssl/openssl/releases/download/openssl-3.5.10/openssl-3.5.10.tar.gz 809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03
wait "$pid"
cd ../src/openssl-3.5.10
# Keep runtime defaults independent of the checkout and its temporary files.
./Configure "darwin64-${1:-arm64}-cc" --prefix=/Library/Winvela --openssldir=/etc/ssl no-shared no-tests no-apps no-module no-engine no-docs > "$ROOT/ssl.log" 2>&1
make -j10 install_sw DESTDIR="$ROOT/ssl-stage" >> "$ROOT/ssl.log" 2>&1
ditto "$ROOT/ssl-stage/Library/Winvela" "$ROOT/prefix"
touch "$ROOT/prefix/.ssl-portable-3.5.10"
