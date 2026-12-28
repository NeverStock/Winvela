#!/bin/bash
set -eu
source ./env.sh
python3 assistance.py
python3 vpn.py
# A second context must not reset the process-wide audio provider while
# another session is loading its devices. Keep an explicitly installed provider.
client=src/freerdp-3.35.0/client/common/client.c
if ! grep -q 'if (!freerdp_get_current_addin_provider() &&' "$client"; then
  sed -i '' 's/if (freerdp_register_addin_provider(freerdp_channels_load_static_addin_entry/if (!freerdp_get_current_addin_provider() \&\& freerdp_register_addin_provider(freerdp_channels_load_static_addin_entry/' "$client"
fi
grep -q 'if (!freerdp_get_current_addin_provider() &&' "$client"
cmake -S src/freerdp-3.35.0 -B rdp -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/Library/Winvela -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 -DOPENSSL_ROOT_DIR="$ROOT/prefix" -DOPENSSL_USE_STATIC_LIBS=ON -DWITH_RDPEUDP=ON -DWITH_RDPEUDP_SERVER=ON -DWITH_APPLE_VIDEOTOOLBOX=ON -DWITH_CLIENT=OFF -DWITH_CLIENT_COMMON=ON -DWITH_CLIENT_CHANNELS=ON -DWITH_SERVER=ON -DWITH_SAMPLE=ON -DCHANNEL_URBDRC=OFF -DWITH_SHADOW=OFF -DWITH_PROXY=OFF -DWITH_FFMPEG=OFF -DWITH_SWSCALE=OFF -DWITH_X11=OFF -DWITH_MANPAGES=OFF -DWITH_CUPS=OFF -DWITH_PCSC=OFF -DWITH_MACAUDIO=ON -DWITH_WEBVIEW=OFF -DWITH_JSON_DISABLED=ON -DWITH_KRB5=OFF -DWITH_AAD=OFF -DWITH_ICU=OFF -DBUILD_SHARED_LIBS=OFF -DWITH_CAIRO=OFF -DWITH_FUSE=OFF -DWITH_CJSON_REQUIRED=OFF -DWITH_BINARY_VERSIONING=OFF -DWITH_LIBSYSTEMD=OFF -DWITH_WAYLAND=OFF -DWITH_SMARTCARD_EMULATE=OFF -DWITH_GSSAPI=OFF -DWITH_SERVER_INTERFACE=OFF -DWITH_URIPARSER=OFF -DWITH_DEBUG_ALL=OFF "$@" >rdp-config.log 2>&1 || { tail -46 rdp-config.log; exit 1; }
cmake --build rdp -j 9 >rdp-build.log 2>&1 || { grep -A6 -B2 'error:' rdp-build.log | head -32; tail -8 rdp-build.log; exit 1; }
# Stage the compiled-in system prefix under .build, including absolute install paths.
DESTDIR="$ROOT/rdp-stage" cmake --install rdp >rdp-install.log 2>&1
ditto "$ROOT/rdp-stage/Library/Winvela" "$ROOT/prefix"
