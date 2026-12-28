from pathlib import Path
import sys,json,subprocess
root=Path(sys.argv[1])
metadata=json.loads(subprocess.check_output(['cargo','metadata','--locked','--format-version','1','--filter-platform','aarch64-apple-darwin']))
texts={}
def add(name,p):
    if p.stat().st_size>400000: return
    data=p.read_text(encoding="utf8",errors="replace").strip()
    if data: texts.setdefault(data,[]).append(name)
dst=Path(sys.argv[2])
add("SwiftTerm 1.99.6",root/"swiftterm/LICENSE")
add("OpenSSL 3.5.10",root/"src/openssl-3.5.10/LICENSE.txt")
add("FreeRDP / WinPR 3.35.0",root/"src/freerdp-3.35.0/LICENSE")
add("Go runtime",Path(".build/tools/go/LICENSE"))
for line in (root/"prefix/vpn-modules.txt").read_text().splitlines():
    if not line.strip(): continue
    module, version, folder = line.split(" ",2)
    licenses = [f for f in Path(folder).iterdir() if f.name.upper().startswith(("LICENSE","NOTICE","COPYING")) and f.is_file()]
    if not licenses: raise RuntimeError("Missing license for "+module)
    for f in licenses: add(module+" "+version,f)
with dst.open('w',encoding='utf8') as out:
    version = next(p['version'] for p in metadata['packages'] if p['name'] == 'winvela-rdp')
    print(f'Winvela {version}  /  Third-party software notices', file=out)
    print('FreeRDP and WinPR 3.35.0  https://www.freerdp.com/  Apache-2.0', file=out)
    print('go-openvpn (MPL-2.0) unmodified source and license at https://github.com/n0madic/go-openvpn/tree/33374140ff87', file=out)
    print('SwiftTerm 1.99.6  https://github.com/migueldeicaza/SwiftTerm  MIT', file=out)
    print('OpenSSL 3.5.10  https://openssl-library.org/  Apache-2.0', file=out)
    for p in sorted(metadata["packages"],key=lambda c:c["name"]):
        if not p["source"]: continue
        folder=Path(p['manifest_path']).parent
        name=p['name']+' '+p['version']
        print(name,p['license'] or "",p["repository"] or "",file=out)
        for f in folder.iterdir():
            if f.is_file() and f.name.upper().startswith(('LICENSE','COPYING','NOTICE','UNLICENSE')):
                add(name,f)
        if p['name']=="libssh2-sys":
            add("libssh2",folder/'libssh2'/'COPYING')
        if p['name']=="epaint_default_fonts":
            for f in (folder/'fonts').glob('*.txt'): add(name+' / '+f.name,f)
    for notice,names in texts.items():
        print('\n'+'-'*65+'\n'+', '.join(names)+'\n\n'+notice,file=out)
