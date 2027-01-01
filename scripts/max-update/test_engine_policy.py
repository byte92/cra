"""Offline policy tests, plus Cra's recorded Chrome/Chromium data in a full checkout."""
from datetime import datetime, timezone
from pathlib import Path
from types import SimpleNamespace
import tempfile
import unittest
from unittest.mock import patch

import engine_policy as policy

ROOT = Path(__file__).resolve().parents[2]
FIXTURES = ROOT / "Tests/Fixtures/EngineSecurity"
CHECKER = ROOT / "scripts/engine-security.py"
NOW = 1_800_000_000
DAY = 24 * 3600


def release(age, share=1, ended=False, version="159.0.1.8"):
    start = datetime.fromtimestamp(NOW - age, timezone.utc).isoformat().replace("+00:00", "Z")
    return {"version": version, "fraction": share, "serving": {
        "startTime": start, **({"endTime": start} if ended else {})}}


def decide(*fixes, rows=(), since=None, current=False, now=NOW):
    checker = SimpleNamespace(show=str, MISSING="missing", WIDE=0.1, SEVERITIES=["Critical", "High", "Medium", "Low"])
    report = SimpleNamespace(engine="159.0.1.8" if current else "159.0.1.7", stable="159.0.1.8",
                             behind=not current or bool(fixes), open_fixes=fixes, target=None)
    return policy._decide(checker, report, rows, since, now)


def fix(severity="High", status="missing", wild=False, number=1):
    return SimpleNamespace(cve=f"CVE-2026-{number}", severity=severity, status=status, in_the_wild=wild)


class Policy(unittest.TestCase):
    def test_ordinary_lag_blocks_release_even_before_alarm(self):
        first = decide(rows=[release(DAY, share=.005), release(DAY, ended=True),
                             release(DAY, version="160.0.1.9"), release(DAY - 1)])
        self.assertTrue(first.blocked)
        self.assertFalse(first.alert)
        self.assertEqual(first.since, NOW - DAY + 1)
        overdue = decide(rows=[release(DAY)])
        self.assertTrue(overdue.alert)
        self.assertEqual(overdue.severity, "warning")

    def test_first_observation_persists_across_bumps_until_caught_up(self):
        no_date = {"version": "159.0.1.8", "fraction": 1}
        first = decide(rows=[no_date])
        self.assertEqual(first.since, NOW)
        overdue = decide(rows=[release(0)], since=first.since, now=NOW + DAY)
        self.assertTrue(overdue.alert)
        self.assertEqual(overdue.key, decide(since=NOW, now=NOW + 2 * DAY).key)
        healthy = decide(since=NOW, current=True)
        self.assertIsNone(healthy.since)
        self.assertFalse(healthy.blocked or healthy.alert)

    def test_security_takes_priority_independently_of_version(self):
        for missing in [fix("Critical"), fix("High"), fix("Medium", wild=True)]:
            result = decide(missing, current=True)
            self.assertTrue(result.alert and result.blocked)
            self.assertEqual(result.severity, "critical")
            self.assertIn(missing.cve, result.message)
        unverified = decide(fix(status="not verifiable"))
        self.assertTrue(unverified.alert and unverified.blocked)
        self.assertEqual(unverified.severity, "unknown")
        self.assertIn("无法确认", unverified.message)

    def test_changed_coverage_alerts_but_reordered_feeds_do_not(self):
        a, b = fix(), fix("Medium", number=2)
        self.assertEqual(decide(a, b).key, decide(b, a).key)
        self.assertNotEqual(decide(a, b).key, decide(b).key)
        self.assertNotEqual(decide(a).key, decide(fix(wild=True)).key)

    @unittest.skipUnless(CHECKER.exists(), "sparse checkout without upstream checker")
    def test_public_cve_coverage_is_checked_per_bulletin(self):
        checker = policy._load_checker(CHECKER)

        def post(body, title="Stable Channel Update for Desktop"):
            return {"title": {"$t": title}, "published": {"$t": "2026-11-26T01:00:00.000-08:00"},
                    "content": {"$t": body}}

        older = post("159.0.8154.110<br/>Security Fixes and Rewards<br/>This update includes 6 security fixes."
                     "<br/>[N/A][123456789] High CVE-2026-123456: Example fix")
        private = post("159.0.8154.111<br/>This update includes 4 security fixes.")
        other = post("159.0.8154.112<br/>CVE-2026-111111", "Extended Stable Update for Desktop")
        parsed = policy._checked_posts(checker, {"feed": {"entry": [older, private, other]}})
        self.assertEqual([len(p.fixes) for p in parsed], [1, 0])
        # Missing reward field. Even the same ID in an older post cannot cover this one.
        newer = post("159.0.8154.114<br/>[123456789] High CVE-2026-123456: Example fix")
        with self.assertRaisesRegex(policy.CheckError, "CVE-2026-123456"):
            policy._checked_posts(checker, {"feed": {"entry": [newer, older]}})
        with self.assertRaises(policy.CheckError):
            policy._checked_posts(checker, {"feed": {"entry": []}})


class Checkout(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.patches = self.root / "engine/chromium/patches"
        self.patches.mkdir(parents=True)
        (self.patches / "series").write_text("")
        (self.root / "scripts").mkdir()
        (self.root / "scripts/engine-security.py").write_text('raise AssertionError("untrusted script")')
        self.fetch = self.root / "scripts/fetch-engine.sh"
        self.fetch.write_text('ENGINE_VERSION="${ENGINE_VERSION:-159.0.8154.13}"\n')

    def test_no_pin_and_escaping_patch_fail_closed(self):
        series = self.patches / "series"
        for name in ["../../../scripts/fetch-engine.sh", "symlink.patch"]:
            if name == "symlink.patch":
                (self.patches / name).symlink_to(self.fetch)
            series.write_text(name)
            with self.assertRaises(policy.CheckError):
                policy.evaluate(self.root)
        series.write_text("")
        self.fetch.write_text("invalid")
        with self.assertRaises(policy.CheckError):
            policy.evaluate(self.root)

    @unittest.skipUnless(CHECKER.exists() and FIXTURES.is_dir(), "sparse checkout without upstream fixtures")
    def test_actual_upstream_report_and_patch_decisions(self):
        es = policy._load_checker(CHECKER)

        class RecordedSource(es.Source):
            def __init__(self):
                super().__init__(data=FIXTURES)

        es.Source = RecordedSource
        with patch.object(policy, "_load_checker", return_value=es):
            # This newer beta lacked a Critical fix already in the serving stable.
            result = policy.evaluate(self.root)
            self.assertEqual(result.engine, "159.0.8154.13")
            self.assertEqual(result.stable, "158.0.8127.89")
            self.assertTrue(result.alert and result.blocked)
            self.assertIn("CVE-2026-134401", result.message)
            self.assertIn("159.0.8154.45", result.message)
            (self.patches / "series").write_text("backport.patch")
            (self.patches / "backport.patch").write_text("Bug: 554051967\n")
            self.assertFalse(policy.evaluate(self.root).blocked)
            with patch.object(RecordedSource, "_get", side_effect=TimeoutError("secret")):
                with self.assertRaises(policy.CheckError) as ctx:
                    policy.evaluate(self.root)
                self.assertNotIn("secret", str(ctx.exception))


if __name__ == "__main__":
    unittest.main()
