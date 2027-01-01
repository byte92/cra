"""Release retries use synthetic files and an in-memory GitHub API."""
import contextlib
import copy
import hashlib
import io
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import publish


class PublishTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.directory = Path(tmp.name)
        self.sha = "a" * 40
        lines = []
        for name in ("Oru.zip", "appcast.xml"):
            content = f"fixture: {name}".encode()
            (self.directory / name).write_bytes(content)
            lines.append(hashlib.sha256(content).hexdigest() + "  " + name + "\n")
        (self.directory / "SHA256SUMS.txt").write_text("".join(lines))
        self.release = None
        self.writes = []
        self.interrupt = None
        self.refs = []
        for target, options in (("api", {"side_effect": self.github}), ("time.sleep", {})):
            mock = patch("publish." + target, **options)
            mock.start()
            self.addCleanup(mock.stop)

    def github(self, method, path, fields=None, upload=None):
        if method == "GET":
            if path == "releases?per_page=100":
                return [copy.deepcopy(self.release)] if self.release else []
            if path == "git/matching-refs/tags/max-v1.0.57":
                return self.refs
            self.assertEqual(path, "releases/11")
            return copy.deepcopy(self.release)
        if method == "POST" and path == "releases":
            self.assertIsNone(self.release)
            self.assertTrue(fields["draft"])
            self.assertEqual(fields["tag_name"], "max-v1.0.57")
            self.assertEqual(fields["target_commitish"], self.sha)
            self.release = dict(fields, id=11, assets=[])
            action = "create"
        elif method == "DELETE":
            self.assertEqual(path, "releases/assets/8")
            self.release["assets"] = [a for a in self.release["assets"] if a["id"] != 8]
            action = "remove-empty"
        elif upload:
            action = upload.name
            self.assertEqual(path, "releases/11/assets?name=" + action)
            self.assertTrue(self.release["draft"])
            self.assertNotIn(action, [a["name"] for a in self.release["assets"]])
            data = upload.read_bytes()
            self.release["assets"].append(dict(name=action, state="uploaded", size=len(data), id=len(self.writes),
                                               digest="sha256:" + hashlib.sha256(data).hexdigest()))
        else:
            self.assertEqual((method, path), ("PATCH", "releases/11"))
            self.assertFalse(fields["draft"])
            self.assertEqual(set(publish.FILES), {a["name"] for a in self.release["assets"]})
            self.release.update(fields)
            action = "publish"
        self.writes.append(action)
        if self.interrupt == action:
            raise publish.Retry("lost reply")
        return copy.deepcopy(self.release)

    def run_publish(self):
        with contextlib.redirect_stdout(io.StringIO()):
            publish.publish(self.directory, "57", self.sha)

    def draft(self):
        self.run_publish()
        self.release["draft"] = True
        self.writes.clear()

    def test_lost_create_upload_or_publish_reply_never_repeats_a_completed_write(self):
        for step in ("create", "Oru.zip", "publish"):
            with self.subTest(interrupted=step):
                self.release = None
                self.writes.clear()
                self.interrupt = step
                self.run_publish()
                self.assertFalse(self.release["draft"])
                self.assertEqual(self.writes, ["create", *publish.FILES, "publish"])
                self.writes.clear()
                self.run_publish()
                self.assertEqual(self.writes, [])

    def test_resume_after_only_the_checksums_and_feed_made_it(self):
        self.draft()
        self.release["assets"].pop(0)
        self.run_publish()
        self.assertEqual(self.writes, ["Oru.zip", "publish"])

    def test_empty_placeholder_after_502(self):
        self.draft()
        self.release["assets"][0].update(state="starter", id=8, size=0)
        self.run_publish()
        self.assertEqual(self.writes, ["remove-empty", "Oru.zip", "publish"])

    def test_never_overwrite_different_files_or_unrelated_releases(self):
        self.draft()
        original = copy.deepcopy(self.release)
        for change in (dict(target_commitish="b" * 40), dict(prerelease=True), dict(name="Other"),
                       dict(assets=[dict(name="Oru.zip", state="uploaded", size=16, digest="wrong")]),
                       dict(assets=[dict(name="unknown")]), dict(draft=False, assets=[]),
                       dict(tag_name="max-v1.0.58", draft=False)):
            self.release = dict(original, **change)
            with self.assertRaises(SystemExit):
                self.run_publish()
            self.assertEqual(self.writes, [])

    def test_never_publish_if_tag_points_elsewhere_or_local_files_changed(self):
        self.draft()
        self.refs = [dict(ref="refs/tags/max-v1.0.57", object=dict(sha="b" * 40))]
        with self.assertRaisesRegex(SystemExit, "different commit"):
            self.run_publish()
        (self.directory / "Oru.zip").write_bytes(b"different archive")
        with self.assertRaisesRegex(SystemExit, "SHA256SUMS"):
            self.run_publish()
        self.assertEqual(self.writes, [])

    def test_retry_limit(self):
        with patch("publish.api", side_effect=publish.Retry("HTTP 503")) as api:
            with self.assertRaisesRegex(SystemExit, "exhausted"):
                self.run_publish()
            self.assertEqual(api.call_count, 4)


class TransportTests(unittest.TestCase):
    @patch.dict(os.environ, GH_TOKEN="test-release-token")
    @patch("publish.subprocess.run")
    def test_retry_only_transient_errors_and_keep_credentials_off_argv_and_logs(self, run):
        for code, status, expected in ((28, 0, publish.Retry), (0, 429, publish.Retry), (0, 502, publish.Retry),
                                       (0, 401, SystemExit), (0, 422, SystemExit), (60, 0, SystemExit)):
            run.return_value = subprocess.CompletedProcess([], code, f"test-release-token\n{status}".encode())
            with self.assertRaises(expected) as error:
                publish.api("POST", "releases/11/assets?name=Oru.zip", upload=Path("Oru.zip"))
            self.assertNotIn("test-release-token", str(error.exception))
            self.assertNotIn("test-release-token", repr(run.call_args.args))
            self.assertNotIn("GH_TOKEN", run.call_args.kwargs["env"])
            self.assertIn(b"test-release-token", run.call_args.kwargs["input"])


if __name__ == "__main__":
    unittest.main()
