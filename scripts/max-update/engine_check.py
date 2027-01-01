"""Oru's release gate. Run on the exact candidate tree without any signing credentials."""
import argparse
import os
from pathlib import Path
import plistlib
import re
import sys
import time
import zipfile

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import engine_policy as policy


def checker():
    # launchd gets a reviewed copy next to this script, separate from the Actions runner.
    bundled = HERE / "engine-security.py"
    return bundled if bundled.is_file() else HERE.parent / "engine-security.py"


def pin(tree):
    script = Path(tree) / "scripts/fetch-engine.sh"
    if script.is_symlink() or not script.is_file():
        raise policy.CheckError("缺少内核版本清单")
    return parse_pin(script.read_text())


def parse_pin(text):
    matches = re.findall(r'^PINNED_RELEASE="engine-(\d+\.\d+\.\d+\.\d+)-(\d+)"$', text, re.M)
    if len(matches) != 1:
        raise policy.CheckError("无法确认 Cra 内核修订号")
    return matches[0]


def assess(tree, previous=None):
    version, revision = pin(tree)
    for delay in (5, 20, None):
        try:
            decision = policy.evaluate(tree, previous_since=previous, checker_file=checker())
            if version != decision.engine:
                raise policy.CheckError("下载地址和 Chromium 版本不一致")
            return decision, f"engine-{version}-{revision}"
        except policy.CheckError as error:
            if delay is None:
                raise
            print(f"{error}，{delay} 秒后重试。", flush=True)
            time.sleep(delay)


def verify_archive(tree, archive):
    """Check the exact ZIP handed to the signing job, not a leftover build directory."""
    version, revision = pin(tree)
    expected = f"https://github.com/crabrowser/cra/releases/download/engine-{version}-{revision}/cra_framework_arm64.tar.xz"
    prefix = "Oru.app/Contents/"
    base = prefix + "Frameworks/Cra Framework.framework/Versions/"
    with zipfile.ZipFile(archive) as z:
        def read(name):
            entries = [info for info in z.infolist() if info.filename == name]
            if len(entries) != 1 or entries[0].file_size > 1024 * 1024:
                raise policy.CheckError("压缩包中的内核信息不完整")
            return z.read(entries[0])

        marker = read(prefix + "Resources/.engine-source").decode().strip()
        link = read(base + "Current").decode().rstrip("/")
        info = plistlib.loads(read(base + version + "/Resources/Info.plist"))
        if marker != expected or link != version or info.get("CFBundleShortVersionString") != version:
            raise policy.CheckError("压缩包的内核版本或来源与待发布提交不符")
    print(f"Verified Oru.zip engine {version}-{revision} (arm64)")


def emit(name, value):
    if os.getenv("GITHUB_OUTPUT"):
        with open(os.environ["GITHUB_OUTPUT"], "a") as out:
            print(f"{name}={value}", file=out)


def show(message, failed=False):
    if os.getenv("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as out:
            print(message, file=out)
    print(("::error::" if failed else "") + message)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--archive", type=Path)
    args = parser.parse_args()
    if args.archive:
        verify_archive(Path.cwd(), args.archive)
        return 0
    try:
        decision, release = assess(Path.cwd())
    except policy.CheckError as error:
        emit("unavailable", "true")
        show(f"内核检查不可用，已暂停发布。{error}", True)
        return 2
    show(f"{release} · {decision.message}", decision.blocked)
    return int(decision.blocked)


if __name__ == "__main__":
    sys.exit(main())
