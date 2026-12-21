#!/bin/bash
set -eu
source ./env.sh
sample=src/freerdp-3.35.0/server/Sample/sfreerdp.c
# The upstream sample's --local-only flag uses a Unix socket. Use a loopback TCP listener instead.
sed -i '' 's/instance->Open(instance, nullptr, (UINT16)port)/instance->Open(instance, "127.0.0.1", (UINT16)port)/' "$sample"
grep -q 'instance->Open(instance, "127.0.0.1"' "$sample"
python3 instrument.py
cmake --build rdp -j 6
mkdir -p test
# The sample peer also looks in its working directory for the desktop icon.
cp prefix/share/FreeRDP/images/test_icon.bmp test/
cd test
openssl req -x509 -nodes -days 1 -newkey rsa:2048 -keyout key.pem -out cert.pem -subj "/CN=winvela.test" > cert.log 2>&1
chmod 600 key.pem
DYLD_LIBRARY_PATH="$ROOT/prefix/lib" "$ROOT/prefix/bin/winpr-hash" -u unit -p sample -f sam > test.sam
chmod 600 test.sam
