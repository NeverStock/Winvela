#!/bin/bash
set -eu
source ./env.sh
python3 -m venv tools/py
tools/py/bin/python3 -m pip install --disable-pip-version-check --only-binary=:all: --require-hashes -r requirements.txt
cd downloads
python3 - <<'PY'
from pathlib import Path
import hashlib,subprocess
components={
  'cargo':'cac3f5071773bce283547d7077c6503762d416f30eaf6cfdb0fca7664bd1887f',
  'rust-std':'8095a1b29a4ea8cc9233515a47aacc7708c2ff79a5b9b914242ce4dff1627b84',
  'rustc':'48a4996564c1abca4cc127fb6c4a074fa3f30a5a4e28541352410507dd994201'
}
for name,digest in components.items():
    folder=name+'-1.100.1-aarch64-apple-darwin'
    f=Path(folder+'.tar.xz')
    if not f.is_file():
        subprocess.run(['curl','-fSL','--retry','2','-o',f,'https://static.rust-lang.org/dist/2026-11-27/'+str(f)],check=True)
    if hashlib.sha256(f.read_bytes()).hexdigest()!=digest: raise SystemExit('SHA-256 check failed: '+str(f))
    subprocess.run(['tar','-xf',f],check=True)
    subprocess.run(['./'+folder+'/install.sh','--disable-ldconfig','--prefix='+str(Path('../tools/rust').resolve())],check=True)
PY
ln -sf ../../../libLLVM.dylib ../tools/rust/lib/rustlib/aarch64-apple-darwin/lib/libLLVM.dylib
cargo -V; rustc -V; cmake --version; ninja --version
