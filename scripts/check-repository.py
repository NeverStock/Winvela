"""Check the source tree before building from a Git checkout or a ZIP."""
import os
import plistlib
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
os.chdir(ROOT)


def source_files():
    if Path(".git").exists():
        # Include new sources and linked guides when checking a worktree
        # before the first commit of a feature. Keep all tracked files.
        paths = subprocess.check_output([
            "git", "ls-files", "--cached", "--others", "--exclude-standard", "-z"
        ])
        return {Path(os.fsdecode(p)) for p in paths.split(b"\0") if p}
    files = set()
    for directory, dirs, names in os.walk("."):
        dirs[:] = [d for d in dirs if d not in {".build", "target", "__pycache__"}]
        files.update(Path(directory) / name for name in names)
    return files


files = source_files()
# Keep private material and build products out of the published tree. Never
# print a matched value, which could otherwise appear in a public CI log.
private_path = re.compile(
    r"(^|/)(\.build|target|dist|qa|[^/]*\.app)(/|$)|"
    r"(^|/)(\.env(\..*)?|design-qa\.md|[^/]*-v\d+\.json)$|"
    r"\.(rdp|conf|ovpn|msrcincident|pem|p12|pfx|cer|key|crt|der|keychain(-db)?|sam|pcap(ng)?|"
    r"mobileprovision|provisionprofile|dmg|pkg|zip|log)$", re.I
)
private_text = re.compile(
    rb"-----BEGIN [A-Z ]*PRIVATE KEY-----|/Users" rb"/[^/\s]+/|"
    rb"\b(gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{40,})\b"
)
links = re.compile(r'(?:\]\(|(?:src|srcset|href)=")([^")\s]+)')
for path in sorted(files):
    if private_path.search(str(path)) or path.is_symlink() or not path.is_file():
        raise SystemExit(f"Unexpected source entry: {path}")
    data = path.read_bytes()
    if private_text.search(data):
        raise SystemExit(f"Possible credential or local home path in {path}")
    if path.suffix == ".md":
        for link in links.findall(data.decode("utf-8")):
            target = link.split("#")[0]
            if target and "://" not in target:
                dest = Path(os.path.normpath(path.parent / target))
                if dest not in files:
                    raise SystemExit(f"Missing relative link in {path}: {target}")

info = plistlib.loads(Path("scripts/Info.plist").read_bytes())
version = info["CFBundleShortVersionString"]
manifest = Path("Cargo.toml").read_text()
lock = Path("Cargo.lock").read_text()
if (f'version = "{version}"' not in manifest.split("[lib]")[0].splitlines()
        or f'name = "winvela-rdp"\nversion = "{version}"' not in lock):
    raise SystemExit("Align the versions in Cargo.toml, Cargo.lock and scripts/Info.plist")
print(f"Checked {len(files)} source entries, documentation links and Winvela {version}.")
