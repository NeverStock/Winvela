"""Validate translations and packaged language declarations before signing."""
import json
import plistlib
import re
import subprocess
from pathlib import Path

root = Path(__file__).resolve().parent.parent
locales = root / "mac/Locales"
codes = plistlib.loads((root / "scripts/Info.plist").read_bytes())["CFBundleLocalizations"]
menu = re.findall(r'\("([a-z]{2}(?:-Ha\w+)?)","', (root / "mac/Language.swift").read_text())
assert codes == menu, (codes, menu)
assert set(codes) == {p.stem for p in locales.glob('*.lproj')}

def load(code, table="Localizable"):
    path = locales / (code + '.lproj') / (table + '.strings')
    result = json.loads(subprocess.check_output(['plutil','-convert','json','-o','-',str(path)]))
    assert len(result) == len(path.read_text().splitlines()), path
    for key, value in result.items():
        assert value.strip() and not re.search(r'[\u00b7\u2022\u2027\u2219\u22c5\u30fb]', value), (code, key)
        assert '%' not in value.replace('%@',''), (code, key)
    return result

english = load("en")
for code in codes:
    messages = load(code)
    assert messages.keys() == english.keys(), (code, messages.keys() ^ english.keys())
    for key, value in messages.items():
        assert value.count('%@') == english[key].count('%@'), (code, key)
    assert {'NSLocalNetworkUsageDescription','NSMicrophoneUsageDescription'} <= load(code,'InfoPlist').keys()
for path in list((root / 'mac').glob('*.swift')) + list((root / 'src').rglob('*.rs')) + [root / 'native/vault.m']:
    source = path.read_text()
    if path.name == "Preview.swift":
        continue
    assert not re.search(r'[\u00b7\u2022\u2027\u2219\u22c5\u30fb]',source), path
    for key in re.findall(r'(?:\bL\("([^"]+)"|"(error\.\w+))', source):
        assert (key[0] or key[1]) in english, (path, key)
print(f"OK {len(codes)} languages, {len(english)} UI strings and both permission descriptions in each")
