"""Tests de update_notify.py (rôle update_notify), lancés par verify.yml du
scénario avec le python3 de l'hôte de test. À la main : copier ce fichier à
côté de ansible/roles/update_notify/files/update_notify.py, puis
python3 -I -m unittest discover -s . -p 'test_*.py'.
"""

import http.client
import io
import os
import tempfile
import types
import unittest
import urllib.request
from contextlib import redirect_stderr, redirect_stdout
from unittest import mock

import update_notify as un


def answering_302(seen):
    """Vrai urllib, sans réseau : tout répond 302 vers /arrivee, qui répond 200."""
    def http_open(_handler, request):
        seen.append((request.full_url, request.get_header("Authorization")))
        headers = http.client.parse_headers(io.BytesIO(b"Location: /arrivee\r\n\r\n"))
        code = 200 if request.full_url.endswith("/arrivee") else 302
        return mock.MagicMock(code=code, msg="x", info=lambda: headers)
    return mock.patch.object(urllib.request.HTTPHandler, "http_open", http_open)


# Sortie de `apt-get -s dist-upgrade`, formes vues sur Debian et Proxmox.
SIMULATION = """\
NOTE: This is only a simulation!
Reading package lists...
The following packages will be upgraded:
  curl docker-ce
Inst curl [8.5.0-1] (8.5.0-2 Debian:13.1/stable [amd64])
Inst openssl [3.0.1-1] (3.0.1-2 Debian-Security:13/stable-security [amd64])
Inst libc6 [2.41-1] (2.41-2 Debian:13.1/stable, Debian-Security:13/stable-security [amd64]) [libc-bin:amd64 ]
Inst pve-manager [8.4.1] (8.4.2 Proxmox:8/bookworm [amd64])
Inst libpve-common-perl [8.1] (8.2 local:1 [all])
Inst proxmox-kernel-6.8 [6.8.12-1] (6.8.12-2 local:1 [all])
Inst linux-image-amd64 [6.12.1] (6.12.2 Debian:13.1/stable [amd64])
Inst docker-ce [5:28.0] (5:28.1 Docker:13/trixie [amd64])
Inst containerd.io [1.7.0] (1.7.1 local:1 [amd64])
Inst brand-new (1.0 Debian:13.1/stable [amd64])
Remv old-package [1.0]
Conf curl (8.5.0-2 Debian:13.1/stable [amd64])
"""


class ParseSimulationTest(unittest.TestCase):
    def setUp(self):
        self.security, self.sensitive, self.other, self.removed = un.parse_simulation(SIMULATION)

    def names(self, entries):
        return [entry.split()[0] for entry in entries]

    def test_security_wins_over_any_other_origin(self):
        self.assertEqual(self.names(self.security), ["openssl", "libc6"])

    def test_security_suite_in_lower_case(self):
        security, _, _, _ = un.parse_simulation("Inst x [1] (2 Debian:13/trixie-security [amd64])\n")
        self.assertEqual(security, ["x 1 → 2"])

    def test_sensitive_by_origin_or_by_name(self):
        self.assertEqual(
            self.names(self.sensitive),
            ["pve-manager", "libpve-common-perl", "proxmox-kernel-6.8", "linux-image-amd64", "docker-ce", "containerd.io"],
        )

    def test_other_packages(self):
        self.assertEqual(self.names(self.other), ["curl", "brand-new"])

    def test_entry_shows_both_versions(self):
        self.assertIn("curl 8.5.0-1 → 8.5.0-2", self.other)

    def test_new_package_has_no_installed_version(self):
        self.assertIn("brand-new (nouveau) → 1.0", self.other)

    def test_removed_packages_and_conf_lines(self):
        self.assertEqual(self.removed, ["old-package"])
        # La ligne Conf du même paquet n'en fait pas un second.
        self.assertEqual(self.names(self.other).count("curl"), 1)

    def test_nothing_to_do(self):
        self.assertEqual(un.parse_simulation("0 upgraded, 0 newly installed.\n"), ([], [], [], []))


class RunTest(unittest.TestCase):
    def test_apt_speaks_c_and_never_asks(self):
        # La lecture de la simulation repose sur la sortie anglaise d'apt-get.
        with (
            mock.patch.dict(os.environ, {"LC_ALL": "fr_FR.UTF-8"}),
            mock.patch.object(un.subprocess, "run") as run,
        ):
            un.run(["apt-get", "update"])
        env = run.call_args.kwargs["env"]
        self.assertEqual((env["LC_ALL"], env["DEBIAN_FRONTEND"]), ("C", "noninteractive"))


class VersionKeyTest(unittest.TestCase):
    def test_numeric_not_lexical(self):
        self.assertGreater(un.version_key("6.8.12-10-pve"), un.version_key("6.8.12-9-pve"))
        self.assertGreater(un.version_key("6.14.0-1-pve"), un.version_key("6.8.12-4-pve"))


class PendingKernelTest(unittest.TestCase):
    def boot(self, *kernels):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        for name in kernels:
            with open(os.path.join(directory.name, name), "w", encoding="ascii"):
                pass
        return directory.name

    def test_newer_kernel_of_the_same_family(self):
        boot = self.boot("vmlinuz-6.8.12-9-pve", "vmlinuz-6.8.12-10-pve", "initrd.img-6.14.0-1-pve")
        self.assertEqual(un.pending_kernel(boot, "6.8.12-9-pve"), "6.8.12-10-pve")

    def test_running_the_newest(self):
        boot = self.boot("vmlinuz-6.8.12-9-pve", "vmlinuz-6.8.12-8-pve")
        self.assertIsNone(un.pending_kernel(boot, "6.8.12-9-pve"))

    def test_other_family_is_not_compared(self):
        boot = self.boot("vmlinuz-6.8.12-9-pve", "vmlinuz-7.0.0-1-amd64")
        self.assertIsNone(un.pending_kernel(boot, "6.8.12-9-pve"))

    def test_cloud_and_generic_are_two_families(self):
        for running, other in (
            ("6.12.57+deb13-cloud-amd64", "6.12.63+deb13-amd64"),
            ("6.12.57+deb13-amd64", "6.12.63+deb13-cloud-amd64"),
            ("6.1.0-40-cloud-amd64", "6.1.0-41-amd64"),
            ("6.1.0-40-amd64", "6.1.0-41-rt-amd64"),
            ("6.12.47+rpt-rpi-2712", "6.12.62+rpt-rpi-v8"),
        ):
            with self.subTest(running=running):
                self.assertIsNone(un.pending_kernel(self.boot("vmlinuz-" + running, "vmlinuz-" + other), running))

    def test_newer_kernel_found_whatever_the_release_form(self):
        for running, newer in (
            ("6.12.57+deb13-cloud-amd64", "6.12.63+deb13-cloud-amd64"),
            ("6.1.0-40-cloud-amd64", "6.1.0-41-cloud-amd64"),
            ("6.12.47+rpt-rpi-2712", "6.12.62+rpt-rpi-2712"),
            ("6.1.21-v8+", "6.1.77-v8+"),
        ):
            with self.subTest(running=running):
                self.assertEqual(un.pending_kernel(self.boot("vmlinuz-" + running, "vmlinuz-" + newer), running), newer)

    def test_running_kernel_absent_from_boot_dir(self):
        self.assertIsNone(un.pending_kernel(self.boot(), "6.8.12-9-pve"))

    def test_unreadable_boot_dir(self):
        self.assertIsNone(un.pending_kernel(os.path.join(self.boot(), "absent"), "6.8.12-9-pve"))


class SectionTest(unittest.TestCase):
    def test_empty_section_is_left_out(self):
        self.assertEqual(un.section("Autres", []), [])

    def test_section_lists_everything(self):
        entries = [f"p{i}" for i in range(40)]
        lines = un.section("Autres", entries)
        self.assertEqual((lines[0], len(lines)), ("Autres (40) :", 41))


class CheckAptTest(unittest.TestCase):
    """check_apt avec apt-get et le noyau remplacés : la liste, le résumé."""

    def check(self, simulation, kernels=()):
        boot = tempfile.TemporaryDirectory()
        self.addCleanup(boot.cleanup)
        for name in kernels:
            with open(os.path.join(boot.name, name), "w", encoding="ascii"):
                pass
        completed = types.SimpleNamespace(returncode=0, stdout=simulation, stderr="")
        args = types.SimpleNamespace(retry_delay=0, boot_dir=boot.name)
        release = types.SimpleNamespace(release="6.12.1-1-amd64")
        with (
            mock.patch.object(un, "run", return_value=completed),
            mock.patch.object(un.shutil, "which", return_value=None),
            mock.patch.object(un.os, "uname", return_value=release),
        ):
            return un.check_apt(args)

    def test_up_to_date_lists_nothing(self):
        self.assertEqual(self.check("0 upgraded\n"), ([], "à jour"))

    def test_security_listed_first_and_docker_in_the_summary(self):
        lines, summary = self.check(SIMULATION)
        self.assertEqual(
            summary,
            "10 mises à jour, 2 de sécurité, Docker en attente (tous les conteneurs redémarreront), 1 paquet(s) à retirer",
        )
        self.assertEqual(lines[0], "Sécurité (2) :")
        self.assertTrue(lines[-1].endswith(un.RUNBOOK))

    def test_docker_cli_alone_does_not_announce_a_daemon_restart(self):
        lines, summary = self.check("Inst docker-ce-cli [1] (2 Docker:13/trixie [amd64])\n")
        self.assertEqual(summary, "1 mises à jour, 0 de sécurité")
        self.assertNotIn("Docker en attente", "\n".join(lines))

    def test_pending_kernel_alone_is_reported(self):
        lines, summary = self.check("0 upgraded\n", ["vmlinuz-6.12.2-1-amd64"])
        self.assertIn("Noyau 6.12.2-1-amd64 installé, 6.12.1-1-amd64 en service", "\n".join(lines))
        self.assertEqual(summary, "0 mises à jour, 0 de sécurité, noyau 6.12.2-1-amd64 en attente de redémarrage")

    def test_removal_alone_is_reported(self):
        lines, summary = self.check("Remv old-package [1.0]\n")
        self.assertEqual(summary, "0 mises à jour, 0 de sécurité, 1 paquet(s) à retirer")
        self.assertEqual(lines[:2], ["Retirés par dist-upgrade (1) :", "  old-package"])

    def test_failed_simulation_raises(self):
        failed = types.SimpleNamespace(returncode=100, stdout="", stderr="E: first\nE: last\n")
        args = types.SimpleNamespace(retry_delay=0, boot_dir="/nonexistent")
        with (
            mock.patch.object(un, "apt_update"),
            mock.patch.object(un, "run", return_value=failed),
            self.assertRaisesRegex(un.CheckError, "simulation de dist-upgrade en échec : E: last"),
        ):
            un.check_apt(args)


class AptTailTest(unittest.TestCase):
    def tail(self, result):
        with (
            mock.patch.object(un.shutil, "which", return_value="/usr/bin/pveversion"),
            mock.patch.object(un, "run", return_value=result),
        ):
            return un.apt_tail(None, "6.8.12-9-pve", False)

    def test_first_line_of_pveversion_before_the_runbook(self):
        result = types.SimpleNamespace(returncode=0, stdout="pve-manager/9.2\nautre\n", stderr="")
        self.assertEqual(self.tail(result), ["pve-manager/9.2", f"À appliquer à la main : {un.RUNBOOK}"])

    def test_failed_pveversion_is_left_out(self):
        result = types.SimpleNamespace(returncode=1, stdout="pve-manager/9.2\n", stderr="")
        self.assertEqual(self.tail(result), [f"À appliquer à la main : {un.RUNBOOK}"])


class AptUpdateTest(unittest.TestCase):
    def test_retries_then_succeeds(self):
        results = [types.SimpleNamespace(returncode=rc, stderr="") for rc in (100, 100, 0)]
        with mock.patch.object(un, "run", side_effect=results) as run, mock.patch.object(un.time, "sleep"):
            un.apt_update(1)
        self.assertEqual(run.call_count, 3)
        # Sans lui, un miroir muet donne « à jour » sur de vieilles listes.
        self.assertIn("--error-on=any", run.call_args.args[0])

    def test_three_failures_raise_the_last_error(self):
        failed = types.SimpleNamespace(returncode=100, stderr="E: verrou\n")
        with (
            mock.patch.object(un, "run", return_value=failed) as run,
            mock.patch.object(un.time, "sleep") as sleep,
            self.assertRaisesRegex(un.CheckError, "E: verrou"),
        ):
            un.apt_update(7)
        self.assertEqual(run.call_count, 3)
        # Pas d'attente après le dernier essai.
        self.assertEqual(sleep.call_count, 2)


class MainTest(unittest.TestCase):
    def main(self, check, push_ok=True):
        pushes = []

        def push(url, status, msg):
            pushes.append((status, msg))
            return push_ok

        out = io.StringIO()
        with (
            mock.patch.dict(os.environ, {un.PUSH_URL_VARIABLE: "http://kuma.invalid"}),
            mock.patch.object(un, "check_apt", **check),
            mock.patch.object(un, "push", side_effect=push),
            redirect_stdout(out),
        ):
            code = un.main([])
        return code, pushes, out.getvalue()

    def test_list_then_summary_as_the_last_line(self):
        code, pushes, out = self.main({"return_value": (["Autres (1) :", "  curl"], "1 mises à jour, 0 de sécurité")})
        self.assertEqual((code, pushes), (0, [("up", "1 mises à jour, 0 de sécurité")]))
        self.assertEqual(out, "Autres (1) :\n  curl\nup: 1 mises à jour, 0 de sécurité\n")

    def test_failed_check_pushes_down(self):
        code, pushes, out = self.main({"side_effect": un.CheckError("apt cassé")})
        self.assertEqual((code, pushes, out), (1, [("down", "apt cassé")], "down: apt cassé\n"))

    def test_failed_push_is_exit_2(self):
        code, _, _ = self.main({"return_value": ([], "à jour")}, push_ok=False)
        self.assertEqual(code, 2)

    def test_push_error_does_not_cite_the_url(self):
        err = io.StringIO()
        with (
            mock.patch.object(un._OPENER, "open", side_effect=OSError("http://kuma.invalid/api/push/jeton")),
            redirect_stderr(err),
        ):
            self.assertFalse(un.push("http://kuma.invalid/api/push/jeton", "up", "ok"))
        self.assertNotIn("jeton", err.getvalue())

    def test_malformed_push_url_is_a_failure_that_does_not_cite_it(self):
        # Vrai urllib, rien ne part : l'URL est refusée avant toute connexion.
        for url in ("kuma.invalid/api/push/jeton-du-moniteur", "http://kuma.invalid/api/push/jeton du moniteur"):
            err = io.StringIO()
            with self.subTest(url=url), redirect_stderr(err):
                self.assertFalse(un.push(url, "up", "ok"))
            self.assertNotIn("jeton", err.getvalue())

    def test_push_http_error_is_a_failure(self):
        err = io.StringIO()
        with (
            mock.patch.object(un._OPENER, "open", side_effect=http.client.IncompleteRead(b"")),
            redirect_stderr(err),
        ):
            self.assertFalse(un.push("http://kuma.invalid/p", "up", "ok"))
        self.assertIn("IncompleteRead", err.getvalue())

    def test_push_truncates_and_appends_to_an_existing_query(self):
        with mock.patch.object(un._OPENER, "open") as opened:
            self.assertTrue(un.push("http://kuma.invalid/p?a=1", "down", "x" * 300))
        url = opened.call_args.args[0]
        self.assertTrue(url.startswith("http://kuma.invalid/p?a=1&status=down&msg="))
        self.assertIn("msg=" + "x" * 250 + "&ping=", url)

    def test_push_redirect_is_a_failure_and_nothing_reaches_the_target(self):
        err, seen = io.StringIO(), []
        with answering_302(seen), redirect_stderr(err):
            self.assertFalse(un.push("http://kuma.invalid/api/push/jeton", "up", "ok"))
        self.assertEqual(seen, [("http://kuma.invalid/api/push/jeton?status=up&msg=ok&ping=", None)])
        self.assertIn("push vers Uptime Kuma en échec : HTTPError\n", err.getvalue())
        self.assertNotIn("kuma.invalid", err.getvalue())

    def test_empty_push_url_is_not_a_failure(self):
        with redirect_stderr(io.StringIO()):
            self.assertTrue(un.push("", "up", "ok"))


if __name__ == "__main__":
    unittest.main()
