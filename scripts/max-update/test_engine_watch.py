"""Monitor, package binding and alert delivery without a network or GUI."""
from dataclasses import replace
import json
from pathlib import Path
import plistlib
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import zipfile

import engine_check as check
import engine_watch as watch

NOW = 1_800_000_000
OK = watch.Decision("159.0.1.7", "159.0.1.7", None, False, False, "ok", "ok", "current")
ALARM = replace(OK, blocked=True, alert=True, key="cve-1", severity="critical", message="missing")
RELEASE = "engine-159.0.1.7-44"


class MonitorTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.tree = Path(folder.name)
        (self.tree / "scripts").mkdir()
        (self.tree / "scripts/fetch-engine.sh").write_text(f'PINNED_RELEASE="{RELEASE}"\n')
        self.state = self.tree / "state.json"

    @patch("engine_watch.notify")
    @patch("engine_watch.inspect", return_value=(ALARM, None))
    def test_alarm_once_per_day_except_new_cve_or_recurrence(self, inspect, notify):
        for delay in (0, 3600, watch.DAY - 1, watch.DAY):
            self.assertEqual(watch.tick(self.state, NOW + delay), 1)
        self.assertEqual(notify.call_count, 2)
        inspect.return_value = (replace(ALARM, key="cve-2"), None)
        watch.tick(self.state, NOW + watch.DAY + 1)
        self.assertEqual(notify.call_count, 3)
        inspect.return_value = (OK, None)
        self.assertEqual(watch.tick(self.state, NOW + watch.DAY + 2), 0)
        inspect.return_value = (ALARM, None)
        watch.tick(self.state, NOW + watch.DAY + 3)
        self.assertEqual(notify.call_count, 4)

    @patch("engine_watch.notify", side_effect=[subprocess.TimeoutExpired("gh", 45), None])
    @patch("engine_watch.inspect", side_effect=watch.CheckError("offline"))
    def test_outage_preserves_clock_and_retries_undelivered_alert(self, inspect, notify):
        self.state.write_text(json.dumps({"since": NOW - 80000}))
        with self.assertLogs(level="ERROR"):
            watch.tick(self.state, NOW)
        self.assertNotIn("sent", json.loads(self.state.read_text()))
        watch.tick(self.state, NOW + 3600)
        state = json.loads(self.state.read_text())
        self.assertEqual(state["since"], NOW - 80000)
        self.assertEqual(state["status"], "unknown")
        self.assertEqual(state["sent"], NOW + 3600)

    @patch("engine_watch.release_tree", return_value="max-v1.0.58")
    @patch("engine_check.assess", return_value=(OK, RELEASE))
    @patch("engine_check.pin", return_value=("159.0.1.7", "44"))
    @patch("engine_watch.run", return_value='PINNED_RELEASE="engine-159.0.1.7-46"')
    def test_delayed_cra_framework_and_cve_priority(self, run, pin, assess, tree):
        result, since = watch.inspect({}, NOW)
        self.assertEqual((result.severity, since), ("pending", NOW))
        result, _ = watch.inspect({"cra_since": since}, NOW + watch.DAY)
        self.assertTrue(result.alert)
        self.assertIn("159.0.1.7-46", result.message)
        run.return_value = f'PINNED_RELEASE="{RELEASE}"'
        result, since = watch.inspect({"cra_since": since}, NOW + watch.DAY)
        self.assertEqual((result.severity, since), ("ok", None))
        assess.return_value = (ALARM, RELEASE)
        run.side_effect = AssertionError("must alert without waiting for another network call")
        self.assertEqual(watch.inspect({}, NOW)[0].severity, "critical")

    def test_moved_release_tag_is_rejected_before_checkout(self):
        data = dict(tag_name="max-v1.0.58", target_commitish="a" * 40, draft=False, prerelease=False,
                    assets=[dict(name=name, state="uploaded", size=3)
                            for name in ("appcast.xml", "Oru.zip", "SHA256SUMS.txt")])
        with patch("engine_watch.run", side_effect=[json.dumps(data), "", "b" * 40]), \
                self.assertRaises(watch.CheckError):
            watch.release_tree(self.tree)

    def test_archive_must_match_framework_source_current_and_bundle(self):
        zip_path = self.tree / "Oru.zip"
        for revision, current, version, valid in [
                (44, OK.engine, OK.engine, True), (46, OK.engine, OK.engine, False),
                (44, "159.0.1.8", OK.engine, False), (44, OK.engine, "159.0.1.6", False)]:
            with zipfile.ZipFile(zip_path, "w") as archive:
                base = "Oru.app/Contents/Frameworks/Cra Framework.framework/Versions/"
                archive.writestr("Oru.app/Contents/Resources/.engine-source",
                                 "https://github.com/crabrowser/cra/releases/download/"
                                 f"engine-{OK.engine}-{revision}/cra_framework_arm64.tar.xz")
                archive.writestr(base + "Current", current)
                archive.writestr(base + OK.engine + "/Resources/Info.plist",
                                 plistlib.dumps({"CFBundleShortVersionString": version}))
            if valid:
                check.verify_archive(self.tree, zip_path)
            else:
                with self.assertRaises(watch.CheckError):
                    check.verify_archive(self.tree, zip_path)

    @patch("engine_check.time.sleep")
    @patch("engine_policy.evaluate", side_effect=watch.CheckError("offline"))
    def test_gate_retries_then_fails_closed(self, evaluate, sleep):
        with self.assertRaises(watch.CheckError):
            check.assess(self.tree)
        self.assertEqual(evaluate.call_count, 3)
        self.assertEqual(sleep.call_count, 2)


if __name__ == "__main__":
    unittest.main()
