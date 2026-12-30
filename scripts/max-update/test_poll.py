"""Exercise the launchd poller without a Mac, network or GitHub credentials."""
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import poll


def refs(upstream="a", head="m", missing=0, released="m", status=None):
    return json.dumps({"data": {
        "upstream": {"ref": {"target": {"oid": upstream}}},
        "fork": {
            "mirror": {"target": {"oid": "a"}},
            "max": {"target": {"oid": head, "status": {"context": {"state": status}}},
                    "compare": {"aheadBy": missing}},
            "latestRelease": {"tagName": "max-v1.0.3", "tagCommit": {"oid": released}},
        }
    }})


IDLE = '{"workflow_runs":[]}'
BUSY = '{"workflow_runs":[{"status":"in_progress","head_sha":"old","id":123}]}'


@patch("poll.gh")
class PollTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.state = Path(temp.name) / "last-sync"

    def test_idle_and_failed_build_do_not_dispatch(self, gh):
        gh.side_effect = [refs(), refs(released="old", status="FAILURE")]
        self.assertIn("up to date", poll.poll(self.state, dispatch=True))
        self.assertIn("manual retry", poll.poll(self.state, dispatch=True))
        self.assertEqual(gh.call_count, 2)

    def test_sync_while_an_older_build_runs_and_back_off_only_for_same_pair(self, gh):
        gh.side_effect = [refs("b"), BUSY, "accepted", refs("b"), refs("c"), IDLE, "accepted"]
        poll.poll(self.state, dispatch=True)
        gh.assert_called_with("workflow", "run", "max-updates.yml", "--repo", "byte92/cra",
                              "--ref", "feat/max-openai-compatible", "-f", "automatic=true")
        self.assertIn("waiting", poll.poll(self.state, dispatch=True))
        self.assertIn("dispatched", poll.poll(self.state, dispatch=True))

    def test_pending_merge_and_dry_run(self, gh):
        gh.side_effect = [refs(missing=2), IDLE]
        self.assertIn("would dispatch", poll.poll(self.state))
        self.assertFalse(self.state.exists())

    def test_pending_publication_and_toolchain_retry(self, gh):
        gh.side_effect = [refs(released="old"), BUSY,
                          refs(released="old", status="ERROR"), IDLE, "accepted"]
        self.assertIn("already running", poll.poll(self.state, dispatch=True))
        self.assertIn("dispatched", poll.poll(self.state, dispatch=True))

    def test_network_error_does_not_mark_as_dispatched(self, gh):
        gh.side_effect = [refs("b"), IDLE, subprocess.TimeoutExpired("gh", 45)]
        with self.assertRaises(subprocess.TimeoutExpired):
            poll.poll(self.state, dispatch=True)
        self.assertFalse(self.state.exists())


if __name__ == "__main__":
    unittest.main()
