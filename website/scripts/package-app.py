"""Package the existing development app; never build, install or launch it."""
import hashlib
import json
import plistlib
import subprocess
import zipfile
from datetime import datetime, timezone
from pathlib import Path

site = Path(__file__).resolve().parents[1]
app = site.parent / "dist" / "额度观察.app"
info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
version = info["CFBundleShortVersionString"]
binary = app / "Contents/MacOS" / info["CFBundleExecutable"]
architecture = subprocess.check_output(["/usr/bin/lipo", "-archs", str(binary)], text=True).strip()
if architecture != "arm64":
    raise SystemExit(f"Expected arm64 app, found {architecture}")
subprocess.run(["/usr/bin/codesign", "--verify", "--deep", "--strict", str(app)], check=True)
for p in app.rglob("*"):
    if p.name in {".env", ".cloudflare-api-token", "auth.json"} or p.suffix in {".sqlite", ".db", ".log"}:
        raise SystemExit("Unexpected private data in app bundle")
out = site / "public/downloads"
out.mkdir(parents=True, exist_ok=True)
filename = f"quota-observer-{version}-macos-arm64.zip"
archive = out / filename
subprocess.run(["/usr/bin/ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", str(app), str(archive)], check=True)
with zipfile.ZipFile(archive) as z:
    if z.testzip() is not None:
        raise SystemExit("Invalid ZIP")
digest = hashlib.sha256(archive.read_bytes()).hexdigest()
manifest = {"version": version, "filename": filename, "bytes": archive.stat().st_size,
            "sha256": digest, "architecture": architecture, "minimumMacOS": info["LSMinimumSystemVersion"],
            "releaseDate": datetime.now(timezone.utc).date().isoformat(), "channel": "preview", "notarized": False,
            "license": "AGPL-3.0-only", "sourceURL": f"https://github.com/LidamaoHub/AIUsage/tree/v{version}"}
(out / "release.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
(out / "SHA256SUMS").write_text(f"{digest}  {filename}\n")
(site / "public/_redirects").write_text(f"/download /downloads/{filename} 302\n")
print(f"Packaged {filename}: {archive.stat().st_size} bytes; signature and ZIP integrity verified")
