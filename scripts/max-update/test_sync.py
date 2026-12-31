"""Exercise sync and release decisions without touching a remote repository."""
import os
import subprocess
import unittest
from unittest.mock import patch

import sync


class SyncTests(unittest.TestCase):
    denied = subprocess.CalledProcessError(1, ["gh"], stderr="without `workflows` permission (HTTP 422)")

    @patch.dict(os.environ, GH_TOKEN="reader", CRA_SYNC_TOKEN="writer", GITHUB_ACTIONS="true")
    @patch("sync.subprocess.check_output", return_value="{}")
    def test_normal_requests_use_builtin_token(self, command):
        for path, fields in [
            ("merge-upstream", {"branch": "main"}),
            ("merges", {"base": sync.BRANCH, "head": "main"}),
            ("git/ref/heads/main", {}),
            ("commits/head/status", {}),
        ]:
            with self.subTest(path=path):
                sync.api(path, **fields)
                env = command.call_args.kwargs["env"]
                self.assertEqual(env["GH_TOKEN"], "reader")
                self.assertNotIn("CRA_SYNC_TOKEN", env)
                self.assertNotIn("writer", " ".join(command.call_args.args[0]))
        self.assertEqual(os.environ["GH_TOKEN"], "reader")

    @patch.dict(os.environ, GH_TOKEN="builtin", CRA_SYNC_TOKEN="writer")
    @patch("sync.subprocess.check_output")
    def test_retry_only_rejected_workflow_writes(self, command):
        for path in ("merge-upstream", "merges"):
            command.reset_mock()
            command.side_effect = [self.denied, '{"ok":true}']
            self.assertEqual(sync.api(path, branch="main"), {"ok": True})
            first, second = command.call_args_list
            self.assertEqual(first.args, second.args)
            self.assertEqual(first.kwargs["env"]["GH_TOKEN"], "builtin")
            self.assertEqual(second.kwargs["env"]["GH_TOKEN"], "writer")
            self.assertNotIn("CRA_SYNC_TOKEN", second.kwargs["env"])
            self.assertNotIn("writer", " ".join(second.args[0]))

    @patch.dict(os.environ, CRA_SYNC_TOKEN="writer")
    @patch("sync.subprocess.check_output")
    def test_no_escalation_on_conflict_or_read(self, command):
        for path, error in [("git/ref/heads/main", self.denied),
                            ("merges", subprocess.CalledProcessError(1, ["gh"], stderr="HTTP 409"))]:
            command.reset_mock()
            command.side_effect = error
            with self.assertRaises(SystemExit):
                sync.api(path)
            command.assert_called_once()

    @patch.dict(os.environ, CRA_SYNC_TOKEN="")
    @patch("sync.subprocess.check_output", side_effect=denied)
    def test_missing_sync_token_stops_before_retry(self, command):
        with self.assertRaisesRegex(SystemExit, "CRA_SYNC_TOKEN"):
            sync.api("merge-upstream", branch="main")
        command.assert_called_once()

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
        self.assertTrue(api.call_args.kwargs["commit_message"].startswith("[max-sync] "))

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

    @patch.dict(os.environ, GITHUB_EVENT_NAME="workflow_dispatch", MAX_AUTOMATIC="true")
    @patch("sync.api")
    def test_only_manual_retry_on_failed_head(self, api):
        api.side_effect = [[], {"statuses": [dict(context=sync.CONTEXT, state="failure")]}]
        self.assertIsNone(sync.next_build("f"))
        os.environ["MAX_AUTOMATIC"] = "false"
        api.side_effect = [[], [dict(tag_name="max-v1.0.5")], dict(object=dict(sha="old"))]
        self.assertEqual(sync.next_build("f"), 1)
        self.assertEqual(sync.next_build("new"), 6)


if __name__ == "__main__":
    unittest.main()
