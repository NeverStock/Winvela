export ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export CARGO_HOME="$ROOT/tools/cargo" RUSTUP_HOME="$ROOT/tools/rustup"
export PATH="$CARGO_HOME/bin:$ROOT/tools/py/bin:$ROOT/prefix/bin:$ROOT/tools/rust/bin:$PATH"
export MACOSX_DEPLOYMENT_TARGET=14.0
export OPENSSL_DIR="$ROOT/prefix" OPENSSL_STATIC=1
export PKG_CONFIG_PATH="$ROOT/prefix/lib/pkgconfig"
export PIP_CACHE_DIR="$ROOT/tools/pip"
export CMAKE_PREFIX_PATH="$ROOT/prefix"
export TMPDIR="$ROOT/tmp"
mkdir -p "$TMPDIR"
