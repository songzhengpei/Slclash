"""Offline release guard tests. All refs live in temporary repositories."""
import os
import sys
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from release_source import check, ensure_tag, git, main, require_unpublished, start


ROOT = Path(__file__).resolve().parents[1]
TAG = "v1.2.3"
MAIN = "refs/heads/main"
REF = f"refs/tags/{TAG}"


class ReleaseSourceTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        for name in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR",
                     "GIT_OBJECT_DIRECTORY", "GIT_ALTERNATE_OBJECT_DIRECTORIES"):
            if name in os.environ:
                self.addCleanup(os.environ.__setitem__, name, os.environ.pop(name))
        self.addCleanup(os.chdir, os.getcwd())
        os.chdir(temp.name)
        git("init", "--bare", "--quiet", "origin.git")
        git("init", "-b", "main", "--quiet", "src")
        os.chdir("src")
        git("config", "user.email", "test@example.invalid")
        git("config", "user.name", "Test")
        git("config", "commit.gpgsign", "false")
        git("config", "tag.gpgsign", "false")
        git("remote", "add", "origin", "../origin.git")
        self.base = self.advance("base")

    def advance(self, message):
        git("commit", "--quiet", "--allow-empty", "-m", message)
        git("push", "-q", "origin", "HEAD:main")
        return git("rev-parse", "HEAD")

    def test_changelog_freezes_new_main_and_tag_retries_reuse_object(self):
        prior = start(TAG, "workflow_dispatch", MAIN, self.base)
        self.assertEqual(prior, "missing")
        git("checkout", "--detach", "-q", self.base)
        candidate = self.advance("changelog")
        self.assertEqual(check(TAG, candidate, prior), "missing")
        oid = ensure_tag(TAG, candidate, prior)
        self.assertNotEqual(oid, candidate)  # annotated tag
        self.assertEqual(start(TAG, "push", REF, candidate), oid)
        self.assertEqual(start(TAG, "workflow_dispatch", MAIN, candidate), oid)
        self.assertEqual(ensure_tag(TAG, candidate, oid), oid)

    def test_push_lightweight_tag(self):
        git("push", "-q", "origin", f"HEAD:{REF}")
        self.assertEqual(start(TAG, "push", REF, self.base), self.base)

    def test_reject_wrong_dispatch_ref_and_event_commit(self):
        with self.assertRaisesRegex(SystemExit, "main"):
            start(TAG, "workflow_dispatch", "refs/heads/beta", self.base)
        with self.assertRaisesRegex(SystemExit, "HEAD"):
            start(TAG, "workflow_dispatch", MAIN, "a" * 40)
        with self.assertRaisesRegex(SystemExit, "no longer exists"):
            start(TAG, "push", REF, self.base)

    def test_reject_stale_tag_event_and_manual_retargeting(self):
        oid = ensure_tag(TAG, self.base, "missing")
        candidate = self.advance("new main")
        with self.assertRaisesRegex(SystemExit, "another commit"):
            start(TAG, "workflow_dispatch", MAIN, candidate)
        git("checkout", "--detach", "-q", self.base)
        with self.assertRaisesRegex(SystemExit, "current main"):
            start(TAG, "push", REF, self.base)
        self.assertEqual(git("ls-remote", "origin", REF).split()[0], oid)

    def test_reject_tag_created_deleted_or_replaced_during_build(self):
        oid = ensure_tag(TAG, self.base, "missing")
        with self.assertRaisesRegex(SystemExit, "changed"):
            ensure_tag(TAG, self.base, "missing")
        git("push", "-q", "origin", f":{REF}")
        with self.assertRaisesRegex(SystemExit, "changed"):
            check(TAG, self.base, oid)
        git("push", "-q", "origin", f"HEAD:{REF}")
        with self.assertRaisesRegex(SystemExit, "changed"):
            check(TAG, self.base, oid)

    def test_reject_changed_checkout_or_unreachable_remote(self):
        self.advance("new main")
        with self.assertRaisesRegex(SystemExit, "HEAD"):
            ensure_tag(TAG, self.base, "missing")
        git("remote", "set-url", "origin", "../missing.git")
        with self.assertRaises(subprocess.CalledProcessError):
            check(TAG, git("rev-parse", "HEAD"))

    def test_workflow_order(self):
        release = (ROOT / ".github/workflows/slclash-android-release.yml").read_text(encoding="utf-8")
        previous = -1
        for command in (
            "scripts/release_source.py start", "git push origin HEAD:main",
            "scripts/release_source.py freeze", "scripts/release_regression.sh",
            "flutter build apk", ":service:testDebugUnitTest",
            "scripts/release_source.py tag", "scripts/release_source.py verify",
            'gh release create "$TAG_NAME" "$APK_NAME" --verify-tag',
        ):
            previous = release.index(command, previous + 1)
        suite = (ROOT / "scripts/release_regression.sh").read_text()
        self.assertLess(suite.index("flutter test"), suite.index("bash scripts/mihomo_regression.sh"))

    def test_parallel_release_graph_and_references(self):
        import re

        release = (ROOT / ".github/workflows/slclash-android-release.yml").read_text(encoding="utf-8")
        jobs_section = release.split("\njobs:\n", 1)[1]
        job_matches = list(re.finditer(r"(?m)^  ([a-z0-9-]+):\n", jobs_section))
        jobs = {}
        for idx, match in enumerate(job_matches):
            start = match.end()
            end = job_matches[idx + 1].start() if idx + 1 < len(job_matches) else len(jobs_section)
            jobs[match.group(1)] = jobs_section[start:end]

        self.assertEqual(list(jobs.keys()), ["prepare", "regressions", "build-apk", "publish"])

        # Parallel jobs must both depend on prepare and pin to the frozen candidate SHA.
        for name in ("regressions", "build-apk"):
            self.assertRegex(jobs[name], r"(?m)^    needs: prepare\s*$")
            self.assertIn("ref: ${{ needs.prepare.outputs.candidate }}", jobs[name])
            self.assertRegex(jobs[name], r"(?m)^      contents: read\s*$")

        # Only build-apk may access Android signing secrets.
        for name, body in jobs.items():
            for secret in ("KEYSTORE", "KEY_ALIAS", "STORE_PASSWORD", "KEY_PASSWORD"):
                if name == "build-apk":
                    self.assertIn(f"secrets.{secret}", body)
                else:
                    self.assertNotIn(f"secrets.{secret}", body)

        # Publish must gate on every upstream job and verify downloaded bundle digests.
        publish = jobs["publish"]
        for upstream in ("prepare", "regressions", "build-apk"):
            self.assertIn(f"      - {upstream}\n", publish)
        self.assertIn("ref: ${{ needs.prepare.outputs.candidate }}", publish)
        self.assertIn("needs.build-apk.outputs.apk_sha256", publish)
        self.assertIn("needs.build-apk.outputs.notes_sha256", publish)

        # Every needs.<job>.outputs.<key> reference must exist in the target job's outputs block.
        declared_outputs = {}
        for name, body in jobs.items():
            out_match = re.search(r"(?m)^    outputs:\n((?:      [^\n]+\n)+)", body)
            if out_match:
                declared_outputs[name] = set(re.findall(r"(?m)^      ([a-z0-9_]+):", out_match.group(1)))
            else:
                declared_outputs[name] = set()

        for name, body in jobs.items():
            for target_job, key in re.findall(r"needs\.([a-z0-9-]+)\.outputs\.([a-z0-9_]+)", body):
                self.assertIn(target_job, declared_outputs, f"{name} references unknown job {target_job}")
                self.assertIn(key, declared_outputs[target_job],
                              f"{name} references undeclared output {target_job}.{key}")

            step_ids = set(re.findall(r"(?m)^        id: ([a-z0-9_]+)\s*$", body))
            for step_id in re.findall(r"steps\.([a-z0-9_]+)\.outputs\.[a-z0-9_]+", body):
                self.assertIn(step_id, step_ids, f"{name} references unknown step id {step_id}")


class StableVersionTest(unittest.TestCase):
    def test_reserved_beta_and_overflow_fail_before_any_git_or_api_call(self):
        for tag in ("v9.9.9", "9.9.9", "3.2.999999999999"):
            for step in ("start", "freeze", "tag", "verify"):
                with self.subTest(tag=tag, step=step), \
                     patch.object(sys, "argv", ["release_source.py", step]), \
                     patch("release_source.os.environ", {"RELEASE_TAG": tag}), \
                     patch("release_source.subprocess.check_output") as command:
                    with self.assertRaisesRegex(SystemExit, "beta|Int range"):
                        main()
                    command.assert_not_called()


class ReleaseListingTest(unittest.TestCase):
    def test_successful_listing_without_tag(self):
        for result in ('[[]]', '[[{"tag_name":"v1.2.2"}]]'):
            with patch("release_source.subprocess.check_output", return_value=result) as api:
                require_unpublished(TAG)
                self.assertIn("--paginate", api.call_args.args[0])

    def test_bad_response_and_existing_draft_on_later_page(self):
        for result in ('[]', '[{}]', '[[{}]]', '[[{"tag_name":"v1.2.2"}],'
                       '[{"tag_name":"v1.2.3","draft":true}]]'):
            with patch("release_source.subprocess.check_output", return_value=result):
                with self.assertRaises(SystemExit):
                    require_unpublished(TAG)

    def test_both_stages_stop_on_failed_lookup(self):
        for step in ("tag", "verify"):
            for code in (1, 4):  # API/network or authentication failure
                with self.subTest(step=step, code=code), \
                     patch.object(sys, "argv", ["release_source.py", step]), \
                     patch("release_source.os.environ", {"RELEASE_TAG": TAG}), \
                     patch("release_source.subprocess.check_output",
                           side_effect=subprocess.CalledProcessError(code, "gh")) as api:
                    with self.assertRaises(subprocess.CalledProcessError):
                        main()
                    self.assertEqual(api.call_args.args[0][:2], ["gh", "api"])


if __name__ == "__main__":
    unittest.main()
