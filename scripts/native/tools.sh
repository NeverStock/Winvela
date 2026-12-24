#!/bin/bash
set -eu
source ./env.sh
python3 -m venv tools/py
tools/py/bin/python3 -m pip install --disable-pip-version-check --only-binary=:all: --require-hashes -r requirements.txt
cd downloads
python3 - <<'PY'
from pathlib import Path
import hashlib,platform,subprocess
host = {'arm64':'aarch64', 'x86_64':'x86_64'}[platform.machine()]
tools = {
    'aarch64': {
        'cargo':'cac3f5071773bce283547d7077c6503762d416f30eaf6cfdb0fca7664bd1887f',
        'rustc':'48a4996564c1abca4cc127fb6c4a074fa3f30a5a4e28541352410507dd994201',
    },
    'x86_64': {
        'cargo':'fdca44fb047b4a105cdf507c5698fa880990d7130edeb7ba21dcf017c4c560ba',
        'rustc':'443b5a764d1d9ab3ccd3b21d21a9fb24068efa5165eb6e202c6b53277b50db7b',
        'rust-std':'c3e882195d02fc6af0444a67e2929431f041d867ca1018a853acb61052108c4c',
    }
}
# The client always targets Apple silicon. Tests also need the host standard library.
components = [('rust-std','aarch64','8095a1b29a4ea8cc9233515a47aacc7708c2ff79a5b9b914242ce4dff1627b84')]
components += [(name, host, digest) for name, digest in tools[host].items()]
for name,arch,digest in components:
    folder=f'{name}-1.100.1-{arch}-apple-darwin'
    f=Path(folder+'.tar.xz')
    if not f.is_file():
        subprocess.run(['curl','-fSL','--retry','2','-o',f,'https://static.rust-lang.org/dist/2026-11-27/'+str(f)],check=True)
    if hashlib.sha256(f.read_bytes()).hexdigest()!=digest: raise SystemExit('SHA-256 check failed: '+str(f))
    subprocess.run(['tar','-xf',f],check=True)
    subprocess.run(['./'+folder+'/install.sh','--disable-ldconfig','--prefix='+str(Path('../tools/rust').resolve())],check=True)
PY
for lib in ../tools/rust/lib/rustlib/*-apple-darwin/lib; do
    ln -sf ../../../libLLVM.dylib "$lib/libLLVM.dylib"
done
cargo -V; rustc -V; cmake --version; ninja --version
