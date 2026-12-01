#!/usr/bin/env python3
"""Package an existing app for GitHub Releases, without installing or launching."""
import hashlib
import json
import os
import plistlib
import re
import subprocess
import zipfile
from pathlib import Path

root = Path(__file__).resolve().parents[1]
app = root / "dist/额度观察.app"
info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
version = info["CFBundleShortVersionString"]
if not re.fullmatch(r"\d+\.\d+\.\d+(?:[-+][A-Za-z0-9.-]+)?", version):
    raise SystemExit("Invalid app version")
tag = os.environ.get("RELEASE_TAG", f"v{version}")
if tag != f"v{version}":
    raise SystemExit("Tag must match the app version in Resources/Info.plist")
architecture = subprocess.check_output(["/usr/bin/lipo", "-archs", str(app / "Contents/MacOS" / info["CFBundleExecutable"])], text=True).strip()
if architecture != "arm64":
    raise SystemExit("This release channel currently packages Apple Silicon only")
subprocess.run(["/usr/bin/codesign", "--verify", "--deep", "--strict", str(app)], check=True)
if not (app / "Contents/Resources/LICENSE").is_file():
    raise SystemExit("The app must contain the selected project license; rebuild it first")
out = root / "artifacts"
out.mkdir(exist_ok=True)
archive = out / f"AIUsage-{version}-macos-arm64.zip"
subprocess.run(["/usr/bin/ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", str(app), str(archive)], check=True)
with zipfile.ZipFile(archive) as bundle:
    if bundle.testzip() is not None:
        raise SystemExit("ZIP integrity check failed")
digest = hashlib.sha256(archive.read_bytes()).hexdigest()
(out / "SHA256SUMS").write_text(f"{digest}  {archive.name}\n")
(out / "release.json").write_text(json.dumps({"product": "AIUsage", "version": version, "tag": tag, "filename": archive.name, "bytes": archive.stat().st_size, "sha256": digest, "architecture": architecture, "minimumMacOS": info["LSMinimumSystemVersion"], "notarized": False}, indent=2) + "\n")
print(f"Packaged {archive.name}; signature and ZIP verified")
