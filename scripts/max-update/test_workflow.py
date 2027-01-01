"""Max-specific invariants kept outside the upstream workflow suite."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]


class WorkflowTests(unittest.TestCase):
    def test_only_the_checked_tree_and_package_reach_signing(self):
        workflow = (ROOT / ".github/workflows/max-release.yml").read_text()
        build = workflow.split("\n  build:\n", 1)[1].split("\n  publish:\n", 1)[0]
        self.assertIn("contents: read", build)
        self.assertNotIn("secrets.", build)
        steps = ["ref: ${{ needs.plan.outputs.sha }}",
                 "run: python3 -I scripts/max-update/engine_check.py\n",
                 "scripts/package-max.sh", "engine_check.py --archive build/max-dist/Oru.zip",
                 "mv max-source/build/max-dist/Oru.zip", "shasum -a 256"]
        positions = [build.index(step) for step in steps]
        self.assertEqual(positions, sorted(positions))
        self.assertIn("needs.build.outputs.unavailable == 'true'", workflow)

    def test_watch_is_read_only_and_cannot_publish(self):
        workflow = (ROOT / ".github/workflows/max-engine.yml").read_text()
        self.assertIn("contents: read", workflow)
        self.assertIn("engine_watch.py --ci", workflow)
        for forbidden in ("secrets.", ": write", "cra-max-mini", "schedule:", "publish.py"):
            self.assertNotIn(forbidden, workflow)

    def test_max_publishes_only_the_checked_archive_and_signed_feed(self):
        workflow = (ROOT / ".github/workflows/max-release.yml").read_text()
        job = workflow.split("\n  publish:\n", 1)[1].split("\n  report:\n", 1)[0]
        self.assertIn("MAX_BUILD_NUMBER: ${{ needs.plan.outputs.number }}", job)
        self.assertIn("MAX_SHA: ${{ needs.plan.outputs.sha }}", job)
        self.assertIn("ref: ${{ github.sha }}", job)
        self.assertEqual(re.findall(r"^ +(/scripts/\S+)$", job, re.M),
                         ["/scripts/max-update/sign.sh", "/scripts/max-update/publish.py"])
        self.assertIn('cp -p "$src/Oru.zip" "$RUNNER_TEMP/dist/Oru.zip"', job)
        signed = 'run: max-publisher/scripts/max-update/sign.sh "$RUNNER_TEMP/dist"'
        published = 'run: python3 -I max-publisher/scripts/max-update/publish.py "$RUNNER_TEMP/dist"'
        self.assertEqual(job.count(published), 1)
        self.assertLess(job.index(signed), job.index(published))
        script = (ROOT / "scripts/max-update/publish.py").read_text()
        self.assertIn('REPO = "byte92/cra"', script)
        self.assertIn('FILES = {"Oru.zip": "application/zip", "appcast.xml": "application/xml", "SHA256SUMS.txt": "text/plain"}', script)
        self.assertIn('publish(Path(sys.argv[1]), os.environ["MAX_BUILD_NUMBER"], os.environ["MAX_SHA"])', script)
        self.assertIn('"tag_name": f"max-v{version}", "target_commitish": sha, "name": f"Oru {version}", "prerelease": False', script)
        self.assertIn('api("POST", "releases", fields={**metadata, "draft": True})', script)
        self.assertIn('api("POST", f"releases/{release_id}/assets?name={name}", upload=directory / name)', script)
        self.assertLess(script.index("if any(inspect_assets(fresh, expected)):"), script.index('api("PATCH", f"releases/{release_id}"'))
