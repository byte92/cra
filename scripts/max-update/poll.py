"""The Mac mini checks GitHub refs. Only the Actions workflow can merge or publish."""
import argparse
import json
import logging
from logging.handlers import RotatingFileHandler
from pathlib import Path
import subprocess
import sys
import time

REPO = "byte92/cra"
BRANCH = "feat/max-openai-compatible"
WORKFLOW = "max-updates.yml"
HOME = Path.home() / "Library/Application Support/CraMaxSync"

# One read per idle tick. Also detect a mirror that was updated separately from Max.
QUERY = """
query {
  upstream: repository(owner: "crabrowser", name: "cra") {
    ref(qualifiedName: "refs/heads/main") { target { oid } }
  }
  fork: repository(owner: "byte92", name: "cra") {
    mirror: ref(qualifiedName: "refs/heads/main") { target { oid } }
    max: ref(qualifiedName: "refs/heads/feat/max-openai-compatible") {
      target {
        oid
        ... on Commit { status { context(name: "Max / release") { state } } }
      }
      compare(headRef: "main") { aheadBy }
    }
    latestRelease { tagName tagCommit { oid } }
  }
}
"""


def gh(*args):
    # The user's gh session is available to launchd. Never copy it to the runner.
    return subprocess.check_output(
        ["/opt/homebrew/bin/gh", *args], text=True, timeout=45,
        stdin=subprocess.DEVNULL, stderr=subprocess.PIPE,
    ).strip()


def poll(state, *, dispatch=False):
    data = json.loads(gh("api", "graphql", "-f", "query=" + QUERY))["data"]
    upstream = data["upstream"]["ref"]["target"]["oid"]
    fork = data["fork"]
    mirror = fork["mirror"]["target"]["oid"]
    target = fork["max"]["target"]
    head = target["oid"]
    label = f"upstream={upstream[:10]} main={mirror[:10]} max={head[:10]}"
    pending = upstream != mirror or fork["max"]["compare"]["aheadBy"] > 0
    pair = f"{upstream} {head}"
    if pending:
        # A merge conflict may leave main updated but Max unchanged. Back off on
        # that pair only. New commits on either side are checked immediately.
        if (state.exists() and state.read_text() == pair
                and time.time() - state.stat().st_mtime < 3600):
            return f"waiting after sync request {label}"
    else:
        latest = fork["latestRelease"]
        if latest and latest["tagName"].startswith("max-v") and latest["tagCommit"]["oid"] == head:
            return f"up to date {label}"
        status = (target["status"] or {}).get("context")
        if status and status["state"] == "FAILURE":
            return f"failed build awaits manual retry {label}"

    # Do not enqueue the same build at every tick. New upstream commits can
    # still sync while a previous merge is being built on the runner.
    runs = json.loads(gh("api", f"repos/{REPO}/actions/workflows/{WORKFLOW}/runs"
                         f"?branch={BRANCH}&per_page=20"))["workflow_runs"]
    for run in runs:
        if run["status"] != "completed" and (not pending or run["head_sha"] == head):
            return f"already running {run['id']} {label}"
    if not dispatch:
        return f"would dispatch {label}"

    result = gh("workflow", "run", WORKFLOW, "--repo", REPO, "--ref", BRANCH,
                "-f", "automatic=true")
    if pending:
        temp = state.with_suffix(".tmp")
        temp.write_text(pair)
        temp.replace(state)
    return f"dispatched {label} {result}"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dispatch", action="store_true", help="send a workflow request when needed")
    args = parser.parse_args()
    handler = (RotatingFileHandler(HOME / "poll.log", maxBytes=512 * 1024, backupCount=2)
               if args.dispatch else logging.StreamHandler())
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s",
                        handlers=[handler])
    try:
        logging.info(poll(HOME / "last-sync", dispatch=args.dispatch))
    except (subprocess.SubprocessError, OSError, ValueError, KeyError, TypeError) as error:
        logging.error("Check failed (%s). Will check again next interval.", type(error).__name__)
        sys.exit(1)
