"""Exercise sync and release decisions without touching a remote repository."""
import os
import unittest
from unittest.mock import patch

import sync


class SyncTests(unittest.TestCase):
    @patch("sync.api")
    def test_new_commits(self, api):
        api.side_effect = [
            dict(ahead_by=66, behind_by=0), {}, dict(object=dict(sha="u")),
            dict(object=dict(sha="m")), dict(ahead_by=66), dict(sha="merged"),
        ]
        self.assertEqual(sync.sync(), "merged")
        self.assertEqual(api.call_args_list[1].kwargs, {"branch": "main"})
        self.assertEqual(api.call_args.kwargs["head"], "u")
        self.assertEqual(api.call_args.kwargs["base"], sync.BRANCH)

    @patch("sync.api")
    def test_diverged_mirror_is_never_overwritten(self, api):
        api.return_value = dict(ahead_by=1, behind_by=1)
        with self.assertRaises(SystemExit):
            sync.sync()
        api.assert_called_once()

    @patch("sync.api")
    def test_conflict_stops_before_build(self, api):
        api.side_effect = [
            dict(ahead_by=0, behind_by=0), dict(object=dict(sha="u")),
            dict(object=dict(sha="m")), dict(ahead_by=2), RuntimeError("409 conflict"),
        ]
        with self.assertRaisesRegex(RuntimeError, "409"):
            sync.sync()

    @patch("sync.api")
    def test_unchanged_head_no_mutations_or_build(self, api):
        api.side_effect = [
            dict(ahead_by=0, behind_by=0), dict(object=dict(sha="u")),
            dict(object=dict(sha="m")), dict(ahead_by=0),
            [dict(tag_name="max-v1.0.5")], dict(object=dict(sha="m")),
        ]
        self.assertIsNone(sync.next_build(sync.sync()))
        self.assertFalse(any(c.kwargs for c in api.call_args_list))

    @patch.dict(os.environ, GITHUB_EVENT_NAME="workflow_dispatch")
    @patch("sync.api")
    def test_draft_reserves_number_but_is_not_live(self, api):
        api.return_value = [dict(tag_name="max-v1.0.1", draft=True)]
        self.assertEqual(sync.next_build("new"), 2)
        api.assert_called_once()

    @patch.dict(os.environ, GITHUB_EVENT_NAME="schedule")
    @patch("sync.api")
    def test_runner_shortage_allows_scheduled_retry(self, api):
        api.side_effect = [[], {"statuses": [dict(context=sync.CONTEXT, state="error")]}]
        self.assertEqual(sync.next_build("unstarted"), 1)

    @patch.dict(os.environ, GITHUB_EVENT_NAME="schedule")
    @patch("sync.api")
    def test_only_manual_retry_on_failed_head(self, api):
        api.side_effect = [[], {"statuses": [dict(context=sync.CONTEXT, state="failure")]}]
        self.assertIsNone(sync.next_build("f"))
        os.environ["GITHUB_EVENT_NAME"] = "workflow_dispatch"
        api.side_effect = [[], [dict(tag_name="max-v1.0.5")], dict(object=dict(sha="old"))]
        self.assertEqual(sync.next_build("f"), 1)
        self.assertEqual(sync.next_build("new"), 6)


if __name__ == "__main__":
    unittest.main()
