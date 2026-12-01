"""HTTP/artifact checks only. This is not browser or visual acceptance."""
import concurrent.futures
import hashlib
import json
import re
import urllib.error
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

site = Path(__file__).resolve().parents[1]
base = "https://quota-observer.pages.dev"
release = json.loads((site / "public/downloads/release.json").read_text())
def fetch(path):
    request = urllib.request.Request(base + path, headers={"User-Agent": "QuotaObserver-ReleaseCheck/0.3"})
    try:
        with urllib.request.urlopen(request, timeout=45) as response:
            return response.status, {key.lower(): value for key, value in response.headers.items()}, response.read(), response.url
    except urllib.error.HTTPError as error:
        return error.code, {key.lower(): value for key, value in error.headers.items()}, error.read(), error.url

paths = ["/", "/favicon.png", "/LICENSE.txt", "/NOTICE.txt", "/THIRD_PARTY_NOTICES.txt", "/downloads/release.json", "/downloads/SHA256SUMS", "/download",
         "/downloads/definitely-not-a-release.zip", "/not-a-page"]
paths += ["/" + str(p.relative_to(site / "dist")) for p in (site / "dist/assets").glob("*")]
paths += ["/images/" + p.name for p in (site / "public/images").glob("*")]
results = {}
with concurrent.futures.ThreadPoolExecutor(max_workers=5) as executor:
    for path, result in zip(paths, executor.map(fetch, paths)):
        status, headers, body, url = result
        expected = 404 if path in {"/downloads/definitely-not-a-release.zip", "/not-a-page"} else 200
        assert status == expected, f"{path}: HTTP {status}, expected {expected}"
        if path == "/download":
            assert hashlib.sha256(body).hexdigest() == release["sha256"], "Remote download differs from packaged release"
            assert "attachment" in headers.get("content-disposition", ""), "Missing download header"
            assert headers.get("content-type", "").startswith("application/zip")
        if path == "/":
            assert "额度观察" in body.decode()
            assert headers.get("x-content-type-options") == "nosniff"
            assert headers.get("content-security-policy")
            assert not re.search(rb"cloudflareinsights|google-analytics", body)
            expected_assets = re.findall(rb'(?:src|href)="(/assets/[^"]+)"', (site / "dist/index.html").read_bytes())
            assert all(asset in body for asset in expected_assets), "Homepage references a previous build"
        if path.startswith("/assets/"):
            local = (site / "dist" / path.lstrip("/")).read_bytes()
            assert hashlib.sha256(body).digest() == hashlib.sha256(local).digest(), f"Published asset differs: {path}"
        results[path] = {"status": status, "bytes": len(body), "contentType": headers.get("content-type"), "resolvedURL": url}
report = {"site": base, "verifiedAt": datetime.now(timezone.utc).isoformat(), "version": release["version"],
          "downloadSHA256": release["sha256"], "checks": results, "visualAcceptance": "user pending; no browser used"}
(site / "deployment-report.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
print(f"Verified {len(results)} public responses, download SHA-256, attachment headers and genuine 404s.")
