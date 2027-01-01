"""Max's notification timing around Cra's own Chromium release check.

Use the trusted checker shipped with this monitor. A published checkout contributes
only its pinned engine and patch data, never executable Python or shell code.
"""
from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime
import hashlib
import importlib.util
from pathlib import Path
import re
import sys
import time


class CheckError(Exception):
    """No reliable assessment. The caller must retry or fail closed and alert."""


@dataclass(frozen=True)
class Decision:
    engine: str
    stable: str
    since: int | None
    blocked: bool
    alert: bool
    severity: str
    key: str
    message: str


def _load_checker(path):
    spec = importlib.util.spec_from_file_location("_oru_engine_security", path)
    checker = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = checker  # dataclasses resolve their defining module
    spec.loader.exec_module(checker)
    return checker


def _inputs(checkout):
    root = Path(checkout).resolve(strict=True)

    def local(path, parent):
        if path.resolve(strict=True) != path or not path.is_file() or not path.is_relative_to(parent):
            raise CheckError("内核版本或补丁清单指向了检出目录以外的文件")
        return path

    fetch = local(root / "scripts/fetch-engine.sh", root).read_text()
    pins = re.findall(r'^ENGINE_VERSION="\$\{ENGINE_VERSION:-(\d+\.\d+\.\d+\.\d+)\}"$', fetch, re.M)
    if len(pins) != 1:
        raise CheckError("无法识别 Cra 的 Chromium 固定版本")
    patches = root / "engine/chromium/patches"
    for line in local(patches / "series", patches).read_text().splitlines():
        name = line.strip()
        if name and not name.startswith("#"):
            local(patches / name, patches)
    return pins[0], patches


def _lag_start(rows, stable, wide, previous, now):
    # Only an active wide rollout counts. With no usable start time, preserve the
    # first observation across runs and successive stable bumps until caught up.
    dates = [now]
    if previous is not None and 0 < previous <= now:
        dates.append(previous)
    for row in rows:
        serving = row.get("serving", {})
        if row["version"] != stable or serving.get("endTime") or float(row.get("fraction", 0)) < wide:
            continue
        try:
            start = datetime.fromisoformat(serving["startTime"].replace("Z", "+00:00"))
            if start.tzinfo and 0 < start.timestamp() <= now:
                dates.append(int(start.timestamp()))
        except (KeyError, ValueError, AttributeError):
            pass
    return min(dates)


def _checked_posts(checker, data):
    posts = []
    for entry in data.get("feed", {}).get("entry", []):
        title = entry.get("title", {}).get("$t", "")
        if not re.search(r"\bStable\b.*\bDesktop\b", title) or "Extended" in title:
            continue
        # Check each bulletin separately. An older parseable post must not hide
        # a new format. Counts can include embargoed fixes with no published ID.
        text = checker.text_of(entry.get("content", {}).get("$t", ""))
        announced = set(re.findall(r"\bCVE-\d{4}-\d+\b", text.upper()))
        parsed = checker.parse_feed({"feed": {"entry": [entry]}})
        missing = announced - {f.cve for post in parsed for f in post.fixes}
        if missing:
            raise CheckError(f"Chrome 稳定版公告中有 {len(missing)} 项公开修复未能解析，包括 {min(missing)}")
        posts.extend(parsed)
    if not any(p.fixes for p in posts):
        raise CheckError("Chrome 稳定版公告缺少可验证的安全修复记录")
    return posts


def _decide(checker, report, rows, previous, now):
    engine, stable = checker.show(report.engine), checker.show(report.stable)
    since = (_lag_start(rows, stable, checker.WIDE, previous, now)
             if report.stable > report.engine else None)
    level = "ok"
    message = f"Oru Chromium {engine}，Chrome Mac 稳定版 {stable}。"
    fixes = sorted(report.open_fixes, key=lambda f: (
        not f.in_the_wild, checker.SEVERITIES.index(f.severity), f.cve))
    if fixes:
        missing = [f for f in fixes if f.status == checker.MISSING]
        urgent = any(f.in_the_wild or f.severity in ("Critical", "High") for f in missing)
        level = "critical" if urgent else "unknown" if len(missing) < len(fixes) else "warning"
        message += f"缺少 {len(missing)} 项安全修复，另有 {len(fixes) - len(missing)} 项无法确认。"
        message += "、".join(f"{f.cve} ({f.severity}{'，已遭利用' if f.in_the_wild else ''})" for f in fixes[:4])
        if len(fixes) > 4:
            message += " 等"
    elif since is not None:
        hours = (now - since) // 3600
        level = "warning" if hours >= 24 else "pending"
        message += f"普通版本更新已落后 {hours} 小时。"
    if report.target:
        message += f" 建议升级到 {checker.show(report.target)}。"
    # Rollout age and feed order must not generate fresh notifications.
    identities = sorted((f.cve, f.severity, f.status, f.in_the_wild) for f in fixes)
    digest = hashlib.sha256(repr(identities).encode()).hexdigest()[:16]
    key = f"{engine}/{stable}/{level}/{digest}"
    # Exactly the predicate used by engine-security.py --check, even during the 24h grace.
    return Decision(engine, stable, since, report.behind, level not in ("pending", "ok"), level, key, message)


def evaluate(checkout: Path, *, previous_since: int | None = None, now: int | None = None,
             checker_file: Path | None = None) -> Decision:
    """Read the same sources once for both the release gate and alert decision."""
    try:
        pin, patches = _inputs(checkout)
        checker = _load_checker(checker_file or Path(__file__).resolve().parents[1] / "engine-security.py")

        class Source(checker.Source):
            # Upstream consumes the fractions but not the start times. Keep both
            # from the same response, so a rollout change cannot split the decision.
            def _get(self, url, name, what):
                data = super()._get(url, name, what)
                if url == checker.RELEASES:
                    self.rows = data["releases"]
                return data

            def posts(self):
                data = self._get(checker.FEED, "feed.json", "the Chrome Releases feed")
                return _checked_posts(checker, data)

        source = Source()
        report = checker.assess(source, checker.version(pin), checker.patched_bugs(patches))
        return _decide(checker, report, source.rows, previous_since, int(time.time()) if now is None else now)
    except CheckError:
        raise
    except Exception as error:
        # Don't include command lines, HTTP responses or local paths in notifications.
        raise CheckError(f"无法核实 Chromium 版本和安全修复（{type(error).__name__}）") from error
