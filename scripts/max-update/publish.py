"""Publish the signed Max directory. Every retry reconciles the GitHub draft first."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time

REPO = "byte92/cra"
FILES = {"Oru.zip": "application/zip", "appcast.xml": "application/xml", "SHA256SUMS.txt": "text/plain"}
DELAYS = (5, 15, 45)


class Retry(Exception):
    """Only transient failures are retried. Never log response bodies or request headers."""


def api(method, path, *, fields=None, upload=None):
    token = os.environ.get("GH_TOKEN", "").strip()
    if not token or "\n" in token or "\r" in token:
        sys.exit("Missing or invalid release token")
    # Match the runner's proxy/TLS configuration. No redirects, user curl config or tokens in argv.
    host = "uploads.github.com" if upload else "api.github.com"
    args = ["curl", "-q", "-sS", "--header", "@-", "--request", method, "--write-out", "\n%{http_code}",
            "--connect-timeout", "12", "--max-time", "220" if upload else "25",
            f"https://{host}/repos/{REPO}/{path}"]
    if upload:
        args += ["--header", "Content-Type: " + FILES[upload.name], "--upload-file", str(upload)]
    elif fields:
        args += ["--header", "Content-Type: application/json", "--data-binary", json.dumps(fields)]
    result = subprocess.run(args, input=f"Authorization: Bearer {token}\n".encode(), capture_output=True,
                            env={k: v for k, v in os.environ.items() if k != "GH_TOKEN"})
    body, _, code = result.stdout.rpartition(b"\n")
    if result.returncode:
        if result.returncode in (5, 6, 7, 16, 18, 28, 35, 52, 55, 56, 92):
            raise Retry(f"curl {result.returncode}")
        sys.exit(f"Release request failed (curl {result.returncode})")
    status = int(code)
    if status in (408, 429) or 500 <= status < 600:
        raise Retry(f"HTTP {status}")
    if not 200 <= status < 300:
        sys.exit(f"Release request failed (HTTP {status})")
    if status != 204:
        try:
            return json.loads(body)
        except ValueError:
            raise Retry("incomplete GitHub reply") from None


def fingerprints(directory):
    expected = {}
    for name in FILES:
        path = directory / name
        if path.is_symlink() or not path.is_file() or not path.stat().st_size:
            sys.exit(f"Missing or invalid {name}")
        digest = hashlib.sha256()
        with path.open("rb") as stream:
            for chunk in iter(lambda: stream.read(1024 * 1024), b""):
                digest.update(chunk)
        expected[name] = (path.stat().st_size, "sha256:" + digest.hexdigest())
    lines = [expected[name][1][7:] + "  " + name for name in ("Oru.zip", "appcast.xml")]
    if (directory / "SHA256SUMS.txt").read_text().splitlines() != lines:
        sys.exit("Local release files disagree with SHA256SUMS.txt")
    return expected


def inspect_assets(release, expected):
    missing = dict(expected)
    empty = []
    seen = set()
    for asset in release["assets"]:
        name = asset["name"]
        if name not in expected or name in seen:
            sys.exit("Unexpected or duplicate release asset")
        seen.add(name)
        if release["draft"] and asset["state"] == "starter" and asset["size"] == 0:
            # GitHub sometimes leaves this empty placeholder after an upload returns 502.
            empty.append(int(asset["id"]))
        elif asset["state"] != "uploaded" or (asset["size"], asset.get("digest")) != expected[name]:
            sys.exit(f"Refusing to replace mismatched {name}")
        else:
            del missing[name]
    if not release["draft"] and missing:
        sys.exit("Already published release is incomplete")
    return missing, empty


def check_tag(metadata):
    tag = metadata["tag_name"]
    refs = api("GET", f"git/matching-refs/tags/{tag}")
    if any(r["ref"] == f"refs/tags/{tag}" and r["object"]["sha"] != metadata["target_commitish"] for r in refs):
        sys.exit("Release tag points to a different commit")


def reconcile(directory, metadata, expected):
    tag = metadata["tag_name"]
    releases = api("GET", "releases?per_page=100")
    matches = [r for r in releases if r["tag_name"] == tag]
    newer = any(not r["draft"] and int(m[1]) > int(tag.split(".")[-1])
                for r in releases if (m := re.fullmatch(r"max-v1\.0\.(\d+)", r["tag_name"])))
    if len(matches) > 1 or newer:
        sys.exit("Ambiguous release or a newer Max version is already published")
    check_tag(metadata)
    if matches:
        release = matches[0]
    else:
        release = api("POST", "releases", fields={**metadata, "draft": True})
    if any(release.get(key) != value for key, value in metadata.items()):
        sys.exit("Refusing to modify a different release")
    missing, empty = inspect_assets(release, expected)
    if not release["draft"]:
        return
    release_id = int(release["id"])
    for asset_id in empty:
        api("DELETE", f"releases/assets/{asset_id}")
    for name in missing:
        print(f"Uploading {name}", flush=True)
        api("POST", f"releases/{release_id}/assets?name={name}", upload=directory / name)
    # Re-read all three digests, including the archives that a previous attempt uploaded.
    fresh = api("GET", f"releases/{release_id}")
    if fresh["id"] != release_id or any(fresh.get(key) != value for key, value in metadata.items()):
        sys.exit("Release changed during upload")
    if any(inspect_assets(fresh, expected)):
        raise Retry("upload not yet complete")
    if fresh["draft"]:
        check_tag(metadata)
        live = api("PATCH", f"releases/{release_id}", fields={"draft": False, "make_latest": "true"})
        if live["draft"]:
            raise Retry("release is still a draft")


def publish(directory, number, sha):
    if not re.fullmatch("[1-9][0-9]*", number) or not re.fullmatch("[0-9a-f]{40}", sha):
        sys.exit("Invalid release version or SHA")
    version = f"1.0.{number}"
    metadata = {
        "tag_name": f"max-v{version}", "target_commitish": sha, "name": f"Oru {version}", "prerelease": False,
        "body": "Apple Silicon · macOS 14+ · Max 自定义 OpenAI 兼容接口。首次安装请解压 Oru.zip，"
                f"此后由浏览器检查签名更新。个人构建使用本地签名，未经 Apple 公证。源代码 {sha}",
    }
    expected = fingerprints(directory)
    for delay in (*DELAYS, None):
        try:
            reconcile(directory, metadata, expected)
            print(f"Published Oru {version} for {sha}")
            return
        except Retry as error:
            if delay is None:
                sys.exit(f"Release retries exhausted ({error}). Inspect the draft before retrying.")
            print(f"Release interrupted ({error}). Rechecking in {delay}s.", flush=True)
            time.sleep(delay)


if __name__ == "__main__":
    publish(Path(sys.argv[1]), os.environ["MAX_BUILD_NUMBER"], os.environ["MAX_SHA"])
