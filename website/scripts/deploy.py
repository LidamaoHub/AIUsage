"""Publish the built static site using a token supplied outside the repository."""
import json
import os
import subprocess
import urllib.error
import urllib.request
from pathlib import Path

site = Path(__file__).resolve().parents[1]
token = os.environ.get("CLOUDFLARE_API_TOKEN", "").strip()
if not token:
    token_file = Path(os.environ.get("CF_TOKEN_FILE", str(site.parent.parent / ".cloudflare-api-token")))
    token = token_file.read_text().strip()
if not token or "\n" in token:
    raise SystemExit("Expected a single Cloudflare API token")
base = "https://api.cloudflare.com/client/v4"
headers = {"Authorization": f"Bearer {token}", "Content-Type": "application/json"}
def get(path):
    try:
        with urllib.request.urlopen(urllib.request.Request(base + path, headers=headers), timeout=30) as response:
            data = json.load(response)
    except urllib.error.HTTPError as error:
        if error.code == 404:
            return None
        raise SystemExit(f"Cloudflare request failed (HTTP {error.code}); check token permissions") from None
    if not data.get("success"):
        raise SystemExit("Cloudflare API reported a failure")
    return data["result"]
account = os.environ.get("CLOUDFLARE_ACCOUNT_ID", "")
if not account:
    accounts = get("/accounts")
    if len(accounts) != 1:
        raise SystemExit("Set CLOUDFLARE_ACCOUNT_ID to choose an account")
    account = accounts[0]["id"]
project = "quota-observer"
env = {**os.environ, "CLOUDFLARE_API_TOKEN": token, "CLOUDFLARE_ACCOUNT_ID": account,
       "WRANGLER_SEND_METRICS": "false", "CI": "true"}
wrangler = str(site / "node_modules/.bin/wrangler")
def run(*args):
    subprocess.run([wrangler, *args], cwd=site, env=env, check=True)
if not (site / "dist/index.html").is_file():
    raise SystemExit("Run npm run build first")
if get(f"/accounts/{account}/pages/projects/{project}") is None:
    # Current Wrangler delegates new agent-created sites to Workers by default.
    # Use the documented flag only during creation to retain Pages hosting.
    run("pages", "project", "create", project, "--production-branch", "main", "--force")
run("pages", "deploy", "dist", "--project-name", project, "--branch", "main")
