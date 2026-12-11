"""Tests de git_mirror.py (rôle git_mirror), lancés par verify.yml du scénario
avec le python3 de l'hôte de test : sh à la place de docker et de uptime-push,
aucun appel réseau. À la main : copier ce fichier à côté de
ansible/roles/git_mirror/files/git_mirror.py, puis
python3 -I -m unittest discover -s . -p 'test_*.py'.
"""

import io
import json
import os
import subprocess
import tempfile
import unittest
import urllib.error
from contextlib import redirect_stderr, redirect_stdout
from unittest import mock

import git_mirror as gm

TOKEN = "molecule-github-mirror-token"
subprocess_run = subprocess.run


def fake_api(pages):
    """urlopen qui rend les pages données, puis une page vide."""
    calls = []

    def urlopen(request, timeout):
        calls.append(request)
        page = int(request.full_url.rsplit("=", 1)[1])
        batch = pages[page - 1] if page <= len(pages) else []
        return io.BytesIO(json.dumps([{"full_name": name} for name in batch]).encode())

    return urlopen, calls


class ValidTest(unittest.TestCase):
    def test_names(self):
        for name in ("sylvain/homelab", "sylvain/.github", "a-b/c_d.e"):
            self.assertTrue(gm.valid(name), name)
        for name in ("", "homelab", "a/b/c", "a/..", "../b", "a/.", "a/b c", "a/b;rm", "a/$(x)"):
            self.assertFalse(gm.valid(name), name)


class ListReposTest(unittest.TestCase):
    def test_pagination_and_token_header(self):
        urlopen, calls = fake_api([["a/one", "a/two"], ["a/three"]])
        self.assertEqual(gm.list_repos(TOKEN, urlopen), ["a/one", "a/two", "a/three"])
        self.assertEqual(len(calls), 3)
        self.assertEqual(calls[0].get_header("Authorization"), f"Bearer {TOKEN}")

    def test_http_error_never_quotes_the_token(self):
        def urlopen(request, timeout):
            raise urllib.error.HTTPError(request.full_url, 401, "Unauthorized", {}, None)

        with self.assertRaises(gm.MirrorError) as raised:
            gm.list_repos(TOKEN, urlopen)
        self.assertEqual(str(raised.exception), "API GitHub : HTTP 401")

    def test_unexpected_answer(self):
        with self.assertRaises(gm.MirrorError):
            gm.list_repos(TOKEN, lambda request, timeout: io.BytesIO(b'{"message": "nope"}'))


class MainTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.dir = directory.name
        # Faux `docker compose run` : note le dépôt et si le jeton est là,
        # échoue pour a/broken.
        self.command = self.script("git", 'echo "$1 ${GIT_MIRROR_TOKEN:+token}" >> "$(dirname "$0")/git.log"\n[ "$1" != a/broken ]\n')
        # Faux uptime-push : note ses arguments, son entrée et son environnement.
        self.uptime_push = self.script(
            "uptime-push",
            'd="$(dirname "$0")"\nprintf "%s\\n" "$@" > "$d/push.args"\ncat > "$d/push.stdin"\nenv > "$d/push.env"\nexit "${FAKE_PUSH_RC:-0}"\n',
        )

    def script(self, name, body):
        path = os.path.join(self.dir, name)
        with open(path, "w", encoding="utf-8") as file:
            file.write("#!/bin/sh\n" + body)
        return path

    def read(self, name):
        with open(os.path.join(self.dir, name), encoding="utf-8") as file:
            return file.read()

    def run_main(self, repos, extra=(), env=None):
        urlopen, _ = fake_api([repos])
        environment = {"GIT_MIRROR_TOKEN": TOKEN, "GIT_MIRROR_PUSH_URL": "http://kuma.invalid/api/push/abc", **(env or {})}
        out, err = io.StringIO(), io.StringIO()
        with (
            mock.patch.dict(os.environ, environment),
            mock.patch.object(gm.urllib.request, "urlopen", urlopen),
            mock.patch.object(gm.signal, "signal"),
            # /tmp de l'hôte de test est noexec : les faux scripts passent par sh.
            mock.patch.object(gm.subprocess, "run", lambda argv, **kwargs: subprocess_run(["sh", *argv], **kwargs)),
            redirect_stdout(out),
            redirect_stderr(err),
        ):
            code = gm.main(["--uptime-push", self.uptime_push, *extra, "--", self.command])
        return code, out.getvalue() + err.getvalue()

    def test_all_mirrored_pushes_up(self):
        code, output = self.run_main(["a/one", "a/two"])
        self.assertEqual(code, 0)
        self.assertEqual(self.read("git.log"), "a/one token\na/two token\n")
        self.assertEqual(self.read("push.args").splitlines()[-2:], ["up", "2 dépôt(s) à jour"])
        self.assertEqual(self.read("push.stdin"), 'url = "http://kuma.invalid/api/push/abc"\n')
        # uptime-push n'hérite ni du jeton ni de l'URL, et rien ne les affiche.
        self.assertNotIn(TOKEN, self.read("push.env"))
        self.assertNotIn("kuma.invalid", self.read("push.env"))
        self.assertNotIn(TOKEN, output)
        self.assertNotIn("kuma.invalid", output)

    def test_a_failed_repo_does_not_stop_the_others(self):
        code, _ = self.run_main(["a/broken", "a/../evil", "a/two"])
        self.assertEqual(code, 1)
        # Le nom refusé n'est jamais passé à la commande.
        self.assertEqual(self.read("git.log"), "a/broken token\na/two token\n")
        self.assertEqual(
            self.read("push.args").splitlines()[-2:],
            ["down", "1 dépôt(s) à jour, 2 en échec : a/broken, a/../evil"],
        )

    def test_exclude(self):
        code, _ = self.run_main(["a/one", "a/huge"], extra=["--exclude", "a/huge"])
        self.assertEqual(code, 0)
        self.assertEqual(self.read("git.log"), "a/one token\n")

    def test_empty_list_is_down(self):
        code, _ = self.run_main([])
        self.assertEqual(code, 1)
        self.assertEqual(self.read("push.args").splitlines()[-2], "down")
        self.assertIn("aucun dépôt listé", self.read("push.args"))

    def test_failed_push(self):
        code, output = self.run_main(["a/one"], env={"FAKE_PUSH_RC": "22"})
        self.assertEqual(code, 2)
        self.assertIn("push vers Uptime Kuma en échec", output)

    def test_no_push_url(self):
        code, output = self.run_main(["a/one"], env={"GIT_MIRROR_PUSH_URL": ""})
        self.assertEqual(code, 0)
        self.assertFalse(os.path.exists(os.path.join(self.dir, "push.args")))
        self.assertIn("rien n'est poussé", output)


if __name__ == "__main__":
    unittest.main()
