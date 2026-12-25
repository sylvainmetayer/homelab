"""Tests de ansible/roles/deploy_watch/files/deploy_watch.py : vrai git, vrai resolve_docker_tags.py, faux GitHub."""
import importlib.util
import io
import json
import os
import shutil
import subprocess
import tempfile
import unittest
import urllib.error
import urllib.request
from pathlib import Path
from unittest import mock

import yaml

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("deploy_watch", ROOT / "ansible/roles/deploy_watch/files/deploy_watch.py")
dw = importlib.util.module_from_spec(spec)
spec.loader.exec_module(dw)


def check(name="Lint", conclusion="success", status="completed", app="github-actions"):
    return {"name": name, "status": status, "conclusion": conclusion, "app": {"slug": app}}


class DeployWatchTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.origin, self.state = Path(temp.name) / "origin", Path(temp.name) / "state"
        self.state.mkdir()
        self.checks, self.sent = [check()], []
        scripts = self.origin / ".github/scripts"
        scripts.mkdir(parents=True)
        shutil.copy(ROOT / ".github/scripts/resolve_docker_tags.py", scripts)
        self.git("init", "--quiet", "--initial-branch=main")
        self.window(0)
        for playbook in dw.PLAYBOOKS:
            host = Path(playbook).stem
            self.write(playbook, f"- hosts: {host}\n  roles:\n    - role: app_{host}\n      tags: app_{host}\n")
        self.commit("ansible/roles/app_docker/tasks/main.yml")
        self.assertIn("départ", self.tick())

    def git(self, *args):
        config = ["-c", "user.name=t", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false"]
        subprocess.run(["git", *config, *args], cwd=self.origin, check=True, stdout=subprocess.DEVNULL)

    def write(self, path, text):
        target = self.origin / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(text)

    def commit(self, *paths):
        for path in paths:
            self.write(path, os.urandom(4).hex())
        self.git("add", "-A")
        self.git("commit", "--quiet", "--allow-empty", "-m", "x")

    def window(self, code):
        self.write(".github/scripts/deploy_window.py", f"import sys\nsys.exit({code})\n")

    def tick(self, notify=None):
        answer = lambda *_, **__: io.BytesIO(json.dumps({"check_runs": self.checks}).encode())
        with mock.patch.object(urllib.request, "urlopen", answer):
            return dw.tick(self.state, str(self.origin), "https://api.test", notify or self.sent.append)

    def decisions(self):
        file = self.state / "decisions.jsonl"
        return [json.loads(line) for line in file.read_text().splitlines()] if file.exists() else []

    def test_a_changed_role_is_announced_once(self):
        self.commit("ansible/roles/app_flip/tasks/main.yml")
        self.tick()
        self.assertEqual(self.tick(), "rien de nouveau")
        self.assertEqual([d["tags"] for d in self.decisions()], [{"flip.yml": "app_flip"}])
        self.assertEqual(len(self.sent), 1)
        self.assertIn("Aurait déployé\nflip.yml : app_flip", self.sent[0])

    def test_two_merges_are_grouped_and_a_revert_still_counts(self):
        self.commit("ansible/roles/app_pi/tasks/main.yml")
        self.git("revert", "--no-edit", "HEAD")
        self.commit("ansible/roles/app_docker/tasks/main.yml")
        self.tick()
        self.assertEqual(self.decisions()[0]["tags"], {"docker.yml": "app_docker", "pi.yml": "app_pi"})

    def test_docs_deploy_nothing_and_ask_github_nothing(self):
        self.commit("docs/x.md")
        with mock.patch.object(dw, "checks", side_effect=AssertionError):
            self.assertIn("rien à déployer", self.tick())
        self.assertEqual(self.tick(), "rien de nouveau")

    def test_running_missing_or_foreign_checks_are_waited_for(self):
        self.commit("ansible/roles/app_flip/tasks/main.yml")
        for runs in ([], [check(status="in_progress", conclusion=None)], [check("deploy-docker-app")],
                     [check(app="cloudflare-workers-and-pages")]):
            self.checks = runs
            self.assertIn("contrôles en cours", self.tick())
        self.assertEqual(self.sent, [])
        # Le déploiement de GitHub en échec ou en cours n'empêche rien.
        self.checks = [check(), check("deploy-docker-app", "failure"), check("window", None, "in_progress")]
        self.tick()
        self.assertEqual(len(self.sent), 1)

    def test_a_red_check_blocks_is_said_once_then_a_rerun_frees_it(self):
        self.commit("ansible/roles/app_flip/tasks/main.yml")
        self.checks = [check(conclusion="failure")]
        self.tick()
        self.assertIn("toujours bloqué", self.tick())
        self.assertEqual(len(self.sent), 1)
        self.assertIn("Aurait attendu, en échec : Lint", self.sent[0])
        self.checks = [check()]
        self.tick()
        self.assertEqual([d["failed"] for d in self.decisions()], [["Lint"], []])

    def test_quiet_window_waits_and_its_crash_is_an_error(self):
        self.window(1)
        self.commit("ansible/roles/app_flip/tasks/main.yml")
        self.assertEqual(self.tick(), "fenêtre de calme")
        self.window(0)
        self.commit()
        self.tick()
        self.assertEqual(self.decisions()[0]["tags"], {"flip.yml": "app_flip"})
        self.window(3)
        self.commit("ansible/roles/app_flip/tasks/main.yml")
        self.assertRaises(subprocess.CalledProcessError, self.tick)

    def test_a_rewritten_main_is_refused(self):
        self.commit("ansible/roles/app_flip/tasks/main.yml")
        self.tick()
        self.git("reset", "--quiet", "--hard", "HEAD~1")
        self.commit("ansible/roles/app_pi/tasks/main.yml")
        self.assertRaises(subprocess.CalledProcessError, self.tick)
        self.assertEqual(len(self.sent), 1)

    def test_a_refused_notification_is_retried(self):
        self.commit("ansible/roles/app_flip/tasks/main.yml")
        self.assertRaises(OSError, self.tick, mock.Mock(side_effect=OSError))
        self.assertEqual(self.decisions(), [])
        self.tick()
        self.assertEqual(len(self.decisions()), 1)

    def test_the_repository_code_does_not_see_the_token(self):
        with mock.patch.dict(os.environ, {"NTFY_TOKEN": "x"}):
            self.assertNotIn("NTFY_TOKEN", dw.run(self.state, "env"))

    def test_the_token_does_not_follow_a_redirect(self):
        seen = []

        def https_open(_handler, request):
            seen.append(request.full_url)
            return mock.MagicMock(code=302, msg="x", info=lambda: {"Location": "https://other.test/"})

        with mock.patch.object(urllib.request.HTTPSHandler, "https_open", https_open):
            self.assertRaises(urllib.error.HTTPError, dw.publish, "https://ntfy.test", "jeton", "x")
        self.assertEqual(seen, ["https://ntfy.test"])


class SameAsGitHubTest(unittest.TestCase):
    def test_playbooks_and_jobs_are_those_of_the_workflow(self):
        text = (ROOT / ".github/workflows/deploy-docker-app.yaml").read_text()
        self.assertIn(" ".join(dw.PLAYBOOKS), text)
        self.assertEqual({job["name"] for job in yaml.safe_load(text)["jobs"].values()}, dw.DEPLOY_JOBS)


if __name__ == "__main__":
    unittest.main()
