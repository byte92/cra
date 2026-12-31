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
    # Ordinary syncs must keep working even if the optional workflow token expires.
    env = os.environ.copy()
    token = env.pop("CRA_SYNC_TOKEN", "").strip()
    try:
        data = subprocess.check_output(args, text=True, env=env, stderr=subprocess.PIPE)
    except subprocess.CalledProcessError as error:
        message = error.stderr or ""
        # Only retry an explicit workflow-permission refusal. Never retry an
        # ambiguous network error, a merge conflict, or a read with a stronger token.
        if path not in ("merge-upstream", "merges") or "without `workflows` permission" not in message:
            sys.exit(message.strip() or f"GitHub request failed: {path}")
        if not token:
            sys.exit("Workflow changes require CRA_SYNC_TOKEN in the max-updates environment.")
        print("GitHub requires workflow write permission. Retrying with CRA_SYNC_TOKEN.", flush=True)
        data = subprocess.check_output(args, text=True, env={**env, "GH_TOKEN": token})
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
                     commit_message=f"[max-sync] Merge crabrowser/cra through {mirror[:10]} into Max")
        head = result["sha"] if result else api(f"git/ref/heads/{BRANCH}")["object"]["sha"]
    return head


def next_build(head):
    releases = api("releases?per_page=100")
    # A failed upload can leave a draft without a Git tag. Reserve its number
    # without treating it as a published update or overwriting its files.
    versions = {int(m[1]): r for r in releases
                if (m := re.fullmatch(r"max-v1\.0\.(\d+)", r["tag_name"]))}
    published = [v for v, r in versions.items() if not r.get("draft") and not r.get("prerelease")]
    if published:
        tag = versions[max(published)]["tag_name"]
        if api(f"git/ref/tags/{tag}")["object"]["sha"] == head:
            return None
    if os.environ.get("MAX_AUTOMATIC") == "true":
        # A broken commit should not consume another macOS runner every five minutes.
        statuses = api(f"commits/{head}/status")["statuses"]
        if any(s["context"] == CONTEXT and s["state"] == "failure" for s in statuses):
            print("Last build failed. Retry with Run workflow or push a fix.")
            return None
    return max(versions, default=0) + 1


if __name__ == "__main__":
    if os.environ.get("GITHUB_REPOSITORY") != REPO or os.environ.get("GITHUB_REF") != f"refs/heads/{BRANCH}":
        sys.exit("Wrong repository or branch")
    if sys.argv[1:] == ["--plan"]:
        sha = api(f"git/ref/heads/{BRANCH}")["object"]["sha"]
    elif len(sys.argv) == 1:
        sha = sync()
    else:
        sys.exit("Usage: sync.py [--plan]")
    number = next_build(sha)
    print(f"Max at {sha}, next build: {number}")
    if number:
        with open(os.environ["GITHUB_OUTPUT"], "a") as output:
            print(f"sha={sha}\nnumber={number}", file=output)
