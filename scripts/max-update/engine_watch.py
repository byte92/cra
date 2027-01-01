"""Check the shipping Oru release independently of the sync and build queue."""
import argparse
from dataclasses import replace
import json
import logging
from logging.handlers import RotatingFileHandler
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import engine_check as check
from engine_policy import CheckError, Decision

REPO = "byte92/cra"
BRANCH = "feat/max-openai-compatible"
HOME = Path.home() / "Library/Application Support/OruEngineWatch"
DAY = 24 * 3600


def run(*args, timeout=90):
    return subprocess.check_output(args, text=True, timeout=timeout, stdin=subprocess.DEVNULL,
                                   stderr=subprocess.PIPE).strip()


def release_tree(root):
    data = json.loads(run("gh", "api", f"repos/{REPO}/releases/latest"))
    tag, sha = data["tag_name"], data["target_commitish"]
    assets = {a["name"] for a in data["assets"] if a["state"] == "uploaded" and a["size"] > 0}
    if (not re.fullmatch(r"max-v1\.0\.\d+", tag) or not re.fullmatch("[0-9a-f]{40}", sha)
            or data["draft"] or data["prerelease"]
            or not {"appcast.xml", "Oru.zip", "SHA256SUMS.txt"} <= assets):
        raise CheckError("Latest 缺少完整的 Oru 正式版、更新清单或发布提交")
    run("git", "clone", "-q", "--filter=blob:none", "--depth=1", "--no-checkout",
        "--branch", tag, "--single-branch", f"https://github.com/{REPO}.git", str(root))
    if run("git", "-C", str(root), "rev-parse", "HEAD") != sha:
        raise CheckError("Oru 发布标签与发布提交不一致")
    # A path checkout on a partial clone fetches every patch separately.
    # A sparse tree checkout prefetches all the needed blobs together.
    run("git", "-C", str(root), "sparse-checkout", "set", "--no-cone",
        "/scripts/fetch-engine.sh", "/engine/chromium/patches/")
    run("git", "-C", str(root), "checkout", "-q", "--detach", "HEAD")
    return tag


def inspect(state, now):
    with tempfile.TemporaryDirectory() as folder:
        root = Path(folder)
        for delay in (5, None):
            try:
                tree = root / ("first" if delay else "retry")
                tag = release_tree(tree)
                break
            except (OSError, subprocess.SubprocessError, ValueError, KeyError, TypeError):
                if not delay:
                    raise CheckError("无法读取 GitHub 上的 Oru 正式版和补丁清单") from None
                time.sleep(delay)
        result, release = check.assess(tree, state.get("since"))
        current = check.pin(tree)
    result = replace(result, message=f"{tag} · {release} · {result.message}")
    # A Cra-only rebuild (same Chromium, new framework revision) can also get
    # stuck behind a merge conflict. Never let a second lookup mask a CVE.
    if result.severity != "ok":
        return result, None
    script = run("gh", "api", "repos/crabrowser/cra/contents/scripts/fetch-engine.sh?ref=main",
                 "-H", "Accept: application/vnd.github.raw+json")
    target = check.parse_pin(script)
    def version(pin):
        return tuple(map(int, pin[0].split("."))) + (int(pin[1]),)

    if version(target) <= version(current):
        return result, None
    since = state.get("cra_since") or now
    late = now - since >= DAY
    target_name = f"engine-{target[0]}-{target[1]}"
    return replace(result, severity="warning" if late else "pending", alert=late,
                   key=f"{release}/{target_name}", message=result.message +
                   f" Cra 上游已升到 {target_name}，发布滞后 {(now - since) // 3600} 小时。"), since


def notify(result):
    try:
        run("/usr/bin/osascript", "-e", "on run argv", "-e",
            'display notification (item 1 of argv) with title "Oru 内核监控"',
            "-e", "end run", result.message, timeout=15)
    except (OSError, subprocess.SubprocessError):
        logging.warning("无法显示 Mac mini 通知")
    # The fork has Issues disabled. Dispatch a read-only Actions check; GitHub
    # handles delivery according to the owner's Actions notification settings.
    run("gh", "workflow", "run", "max-engine.yml", "--repo", REPO, "--ref", BRANCH,
        "-f", f"reason={result.severity}")


def tick(path, now):
    try:
        state = json.loads(path.read_text()) if path.exists() else {}
        if not isinstance(state, dict) or any(type(state[k]) is not int for k in
                ("since", "cra_since", "sent") if k in state):
            raise ValueError
    except (ValueError, OSError):
        logging.warning("监控状态不可读，重新记录")
        state = {}
    try:
        result, cra_since = inspect(state, now)
        state = {k: v for k, v in dict(state, since=result.since, cra_since=cra_since).items()
                 if v is not None}
    except Exception as error:
        detail = str(error) if isinstance(error, CheckError) else type(error).__name__
        result = Decision("", "", None, True, True, "unknown", "unavailable",
                          f"无法核实 Oru 内核安全状态。{detail}")
    logging.info("%s %s", result.severity, result.message)
    state.update(checked=now, status=result.severity, message=result.message)
    if not result.alert:
        state.pop("sent", None)
        state.pop("key", None)
    elif state.get("key") != result.key or now - state.get("sent", 0) >= DAY:
        try:
            notify(result)
            state.update(key=result.key, sent=now)
        except (OSError, subprocess.SubprocessError):
            logging.error("GitHub 告警触发失败，下个周期重试")
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(state, ensure_ascii=False) + "\n")
    tmp.replace(path)
    return int(result.alert)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_mutually_exclusive_group(required=True)
    modes.add_argument("--check-only", action="store_true")
    modes.add_argument("--ci", action="store_true")
    modes.add_argument("--notify", action="store_true")
    args = parser.parse_args()
    now = int(time.time())
    if args.notify:
        os.umask(0o077)
        HOME.mkdir(parents=True, exist_ok=True)
        os.environ["CRA_CHROMIUM_LOG_CACHE"] = str(HOME / "chromium-log.git")
        log = RotatingFileHandler(HOME / "watch.log", maxBytes=512000, backupCount=2)
        logging.basicConfig(level=logging.INFO, format="%(asctime)s %(message)s", handlers=[log])
        return tick(HOME / "state.json", now)
    try:
        result, _ = inspect({}, now)
    except Exception as error:
        detail = str(error) if isinstance(error, CheckError) else type(error).__name__
        check.show(f"内核监控不可用。{detail}", True)
        return 2
    # A repeat check may see a newer release, or lack the mini's local lag history.
    reason = os.environ.get("WATCH_REASON", "manual")
    alarm = args.ci and (result.alert or reason != "manual")
    if args.ci and reason != "manual":
        check.show(f"Mac mini 报告内核告警（{reason}），下方为 GitHub 独立复查结果。")
    check.show(result.message, alarm)
    return int(alarm)


if __name__ == "__main__":
    sys.exit(main())
