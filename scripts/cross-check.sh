#!/bin/bash
# Intel CI runs the loopback suite natively. Build a separate arm64 dependency
# tree for the app so no Intel library can satisfy the release link check.
set -euo pipefail
mkdir -p .build/arm64/{src,prefix,tmp,downloads}
cp scripts/native/*.sh scripts/native/assistance.py scripts/native/vpn.py .build/arm64/
(
  cd .build/arm64
  [[ -L tools ]] || ln -s ../tools tools
  # Keep separate extracted source trees. Only the verified archives are shared.
  cp ../downloads/*.tar.gz downloads/
  if [[ ! -f prefix/.ssl-portable-3.5.10 || ! -f prefix/lib/libssl.a || ! -d src/freerdp-3.35.0 ]]; then
    bash deps.sh arm64
  fi
  bash rdplib.sh -DCMAKE_SYSTEM_NAME=Darwin -DCMAKE_SYSTEM_PROCESSOR=arm64 -DCMAKE_OSX_ARCHITECTURES=arm64
)
source .build/arm64/env.sh
export CARGO_BUILD_TARGET=aarch64-apple-darwin
bash scripts/package.sh check
