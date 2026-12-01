"""Keep notices for installed production dependencies alongside the public site."""
import json
from pathlib import Path

site = Path(__file__).resolve().parents[1]
lock = json.loads((site / "package-lock.json").read_text())
notices = [(site / "THIRD_PARTY_NOTICES.md").read_text()]
for relative, info in sorted(lock["packages"].items()):
    if not relative or info.get("dev"):
        continue
    package = site / relative
    notice_files = sorted(p for p in package.iterdir() if p.is_file() and p.name.lower().split(".")[0] in {"license", "licence", "notice", "copying"})
    if not notice_files and relative == "node_modules/react-remove-scroll-bar":
        notice_files = [site / "third-party/react-remove-scroll-bar.LICENSE"]
    if not notice_files:
        raise SystemExit(f"Missing license notice: {relative}")
    notices.append(f"\n{'=' * 72}\n{relative.removeprefix('node_modules/')} {info['version']}\nLicense: {info.get('license', 'see notice')}\n")
    for notice in notice_files:
        notices.append(notice.read_text())
(site / "public/THIRD_PARTY_NOTICES.txt").write_text("\n".join(notices))
(site / "public/LICENSE.txt").write_bytes((site.parent / "LICENSE").read_bytes())
(site / "public/NOTICE.txt").write_bytes((site.parent / "NOTICE").read_bytes())
print("Generated public third-party license notices")
