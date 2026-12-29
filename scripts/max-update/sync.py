#!/usr/bin/env python3
"""Fast-forward the mirror, merge into Max and select the next unsigned build."""
import json
import os
import re
import subprocess
import sys

REPO = "byte92/cra"
BRANCH = "feat/max-openai-compatible"
CONTEXT = "Max / release"


def api(path, **fields):
    args = ["gh", "api", f"repos/{REPO}/{path}"]
    for key, value in fields.items():
        args.extend(["-f", f"{key}={value}"])
    data = subprocess.check_output(args, text=True)
    return json.loads(data) if data else None


def sync():
    # Never reset a diverged mirror or overwrite the user's commits.
    comparison = api("compare/main...crabrowser:main?per_page=1")
    if comparison["behind_by"]:
        sys.exit("The mirror has local commits. Inspect main before syncing.")
    if comparison["ahead_by"]:
        print(f"Syncing {comparison['ahead_by']} upstream commits.", flush=True)
        api("merge-upstream", branch="main")
    mirror = api("git/ref/heads/main")["object"]["sha"]
    head = api(f"git/ref/heads/{BRANCH}")["object"]["sha"]
    if api(f"compare/{head}...{mirror}?per_page=1")["ahead_by"]:
        # GitHub returns 409 on a conflict. No partial merge or force push.
        print(f"Merging {mirror} into {BRANCH}.", flush=True)
        result = api("merges", base=BRANCH, head=mirror,
                     commit_message=f"Merge crabrowser/cra through {mirror[:10]} into Max")
        head = result["sha"] if result else api(f"git/ref/heads/{BRANCH}")["object"]["sha"]
    return head


def next_build(head):
    releases = api("releases?per_page=100")
    versions = [int(m[1]) for r in releases
                if (m := re.fullmatch(r"max-v1\.0\.(\d+)", r["tag_name"]))]
    version = max(versions, default=0)
    if version:
        tag = f"max-v1.0.{version}"
        if api(f"git/ref/tags/{tag}")["object"]["sha"] == head:
            return None
    if os.environ.get("GITHUB_EVENT_NAME") == "schedule":
        # A broken commit should not consume another macOS runner every five minutes.
        statuses = api(f"commits/{head}/status")["statuses"]
        if any(s["context"] == CONTEXT and s["state"] == "failure" for s in statuses):
            print("Last build failed. Retry with Run workflow or push a fix.")
            return None
    return version + 1


if __name__ == "__main__":
    if os.environ.get("GITHUB_REPOSITORY") != REPO or os.environ.get("GITHUB_REF") != f"refs/heads/{BRANCH}":
        sys.exit("Wrong repository or branch")
    sha = sync()
    number = next_build(sha)
    print(f"Max at {sha}, next build: {number}")
    if number:
        with open(os.environ["GITHUB_OUTPUT"], "a") as output:
            print(f"sha={sha}\nnumber={number}", file=output)
