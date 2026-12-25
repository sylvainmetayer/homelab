"""Tests de papra_ovh_bills.py (rôle papra), lancés par verify.yml du scénario
avec le python3 de l'hôte de test : faux serveur OVH local (signature vérifiée),
aucun appel à la vraie API. À la main : copier ce fichier à côté de
ansible/roles/papra/files/papra_ovh_bills.py, puis
python3 -I -m unittest discover -s . -p 'test_*.py'.
"""

import datetime
import hashlib
import http.server
import io
import json
import os
import tempfile
import threading
import unittest
import urllib.parse
import urllib.request
from contextlib import redirect_stderr, redirect_stdout
from unittest import mock

import papra_ovh_bills as ob

# Valeurs fictives, sans rapport avec une vraie clé.
APP_KEY = "fake-application-key"
APP_SECRET = "fake-application-secret"
CONSUMER = "fake-consumer-key"
PDF = b"%PDF-1.4\n1 0 obj<<>>endobj\n%%EOF\n"
URL_TOKEN = "fake-url-token-zzz"
SERVER_SKEW = 100  # le faux serveur a cent secondes d'avance


class FakeOvh(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, code, body, ctype="application/json"):
        data = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def signed(self):
        h = self.headers
        now = h.get("X-Ovh-Timestamp", "")
        url = f"http://127.0.0.1:{self.server.server_port}{self.path}"
        expected = "$1$" + hashlib.sha1("+".join([APP_SECRET, CONSUMER, "GET", url, "", now]).encode()).hexdigest()
        return (
            h.get("X-Ovh-Application") == APP_KEY
            and h.get("X-Ovh-Consumer") == CONSUMER
            and h.get("X-Ovh-Signature") == expected
            and abs(int(now) - (int(self.server.clock()) + SERVER_SKEW)) <= 5
        )

    def do_GET(self):
        s = self.server
        s.hits.append(self.path)
        if self.path == "/1.0/auth/time":
            return self.reply(200, int(s.clock()) + SERVER_SKEW)
        if self.path.startswith("/pdf/"):
            bill = self.path.split("?")[0][5:]
            kind = s.pdf_mode.get(bill, "ok")
            if kind == "500":
                return self.reply(500, b"oops", "text/plain")
            if kind == "404":
                return self.reply(404, b"no", "text/plain")
            if kind == "html":
                return self.reply(200, b"<html>login</html>", "text/html")
            if kind == "cut":
                return self.reply(200, PDF[:20], "application/pdf")
            if kind in ("redirect_ok", "redirect_bad"):
                where = "/pdf/real" if kind == "redirect_ok" else f"http://localhost:{s.server_port}/pdf/real"
                self.send_response(302)
                self.send_header("Location", where)
                self.end_headers()
                return
            if kind == "short":  # annonce plus d'octets qu'elle n'en envoie, puis coupe
                self.send_response(200)
                self.send_header("Content-Length", "5000")
                self.end_headers()
                self.wfile.write(PDF[:10])
                self.close_connection = True
                return
            return self.reply(200, PDF + b"x" * s.pdf_padding.get(bill, 0), "application/pdf")
        if not self.signed():
            return self.reply(403, {"message": "bad signature"})
        if self.path == "/1.0/me/bill":
            if s.list_status != 200:
                return self.reply(s.list_status, {"message": "x"})
            return self.reply(200, sorted(s.bills))
        bill = self.path.rsplit("/", 1)[-1]
        if self.path.startswith("/1.0/me/bill/") and bill in s.bills:
            port = s.server_port
            return self.reply(
                200,
                {
                    "billId": bill,
                    "date": s.bills[bill],
                    "pdfUrl": f"http://127.0.0.1:{port}/pdf/{bill}?reference={bill}&passwd={URL_TOKEN}",
                },
            )
        return self.reply(404, {"message": "unknown"})


class Base(unittest.TestCase):
    def setUp(self):
        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), FakeOvh)
        self.server.hits = []
        self.server.clock = lambda: __import__("time").time()
        self.server.list_status = 200
        self.server.pdf_mode = {}
        self.server.pdf_padding = {}
        self.server.bills = {
            "FR1": "2026-01-10T00:00:00+01:00",  # avant since
            "FR2": "2026-12-02T00:00:00+01:00",
            "FR3": "2026-12-20T00:00:00Z",
        }
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dest = os.path.join(tmp.name, "dest")
        self.tmp = os.path.join(tmp.name, "tmp")
        os.mkdir(self.dest)
        os.mkdir(self.tmp)
        self.config = {
            "endpoint": f"http://127.0.0.1:{self.server.server_port}/1.0",
            "application_key": APP_KEY,
            "application_secret": APP_SECRET,
            "consumer_key": CONSUMER,
            "since": datetime.date(2026, 12, 1),
            "max_bytes": 5000,
            "allowed_hosts": {"www.ovh.com"},
            "dest_dir": self.dest,
            "tmp_dir": self.tmp,
            "state_file": os.path.join(tmp.name, "state.json"),
        }
        # Le faux serveur parle en clair, sur 127.0.0.1 : la vérification d'adresse
        # a ses propres tests (CheckUrl).
        patcher = mock.patch.object(ob, "check_url")
        patcher.start()
        self.addCleanup(patcher.stop)
        self.sleep = mock.Mock()

    def run_pass(self, **kwargs):
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err):
            result = ob.run(self.config, ob.Ovh(self.config, sleep=self.sleep), sleep=self.sleep, **kwargs)
        self.output = out.getvalue() + err.getvalue()
        return result


def listing(directory):
    return sorted(os.listdir(directory))


def read_state(config):
    with open(config["state_file"]) as f:
        return json.load(f)


class Passes(Base):
    def test_first_pass_deposits_recent_bills_only_then_nothing_twice(self):
        self.assertEqual(self.run_pass(), (2, 0))
        self.assertEqual(listing(self.dest), ["OVH - FR2 - 2026-12-02.pdf", "OVH - FR3 - 2026-12-20.pdf"])
        with open(os.path.join(self.dest, listing(self.dest)[0]), "rb") as f:
            self.assertEqual(f.read(), PDF)
        self.assertEqual(oct(os.stat(os.path.join(self.dest, listing(self.dest)[0])).st_mode & 0o777), "0o600")
        self.assertEqual(read_state(self.config), {"FR1": "old", "FR2": "done", "FR3": "done"})
        self.assertEqual(os.listdir(self.tmp), [])
        hits = len(self.server.hits)
        # Papra a importé et vidé le dossier : rien n'est redéposé, ni même relu.
        for name in listing(self.dest):
            os.unlink(os.path.join(self.dest, name))
        self.assertEqual(self.run_pass(), (0, 0))
        self.assertEqual(listing(self.dest), [])
        self.assertEqual(self.server.hits[hits:], ["/1.0/auth/time", "/1.0/me/bill"])

    def test_new_bill_alone_on_next_pass(self):
        self.run_pass()
        self.server.bills["FR4"] = "2027-01-03T00:00:00+01:00"
        self.assertEqual(self.run_pass(), (1, 0))
        self.assertIn("OVH - FR4 - 2027-01-03.pdf", listing(self.dest))

    def test_wrong_secret_is_refused(self):
        self.config["application_secret"] = "other"
        with self.assertRaisesRegex(ob.BillError, "HTTP 403"):
            self.run_pass()
        self.assertEqual(listing(self.dest), [])

    def test_list_error_stops_the_pass(self):
        self.server.list_status = 401
        with self.assertRaisesRegex(ob.BillError, "HTTP 401"):
            self.run_pass()

    def test_transient_5xx_is_retried(self):
        # fetch se rejoue lui-même : on teste ici un 503 renvoyé par le serveur.
        self.server.list_status = 503
        with self.assertRaisesRegex(ob.BillError, "HTTP 503"):
            self.run_pass()
        self.assertEqual(self.sleep.call_count, len(ob.RETRY_DELAYS))
        self.assertEqual(self.server.hits.count("/1.0/me/bill"), len(ob.RETRY_DELAYS) + 1)

    def test_failed_download_does_not_stop_others_and_is_retried_later(self):
        self.server.pdf_mode["FR2"] = "500"
        self.assertEqual(self.run_pass(), (1, 1))
        self.assertEqual(listing(self.dest), ["OVH - FR3 - 2026-12-20.pdf"])
        self.assertNotIn("FR2", read_state(self.config))
        self.assertNotIn(URL_TOKEN, self.output)
        # Coupure finie : la reprise dépose FR2, et seulement lui.
        self.server.pdf_mode.clear()
        self.assertEqual(self.run_pass(), (1, 0))
        self.assertEqual(listing(self.dest), ["OVH - FR2 - 2026-12-02.pdf", "OVH - FR3 - 2026-12-20.pdf"])

    def test_not_a_pdf_or_truncated_or_too_big_is_never_deposited(self):
        self.server.pdf_mode.update({"FR2": "html", "FR3": "cut"})
        self.assertEqual(self.run_pass(), (0, 2))
        self.server.pdf_mode.clear()
        self.server.pdf_padding["FR2"] = 6000
        self.assertEqual(self.run_pass(), (1, 1))
        self.assertEqual(listing(self.dest), ["OVH - FR3 - 2026-12-20.pdf"])
        self.assertEqual(os.listdir(self.tmp), [])

    def test_4xx_download_is_an_error_without_the_token(self):
        self.server.pdf_mode["FR2"] = "404"
        self.assertEqual(self.run_pass(), (1, 1))
        self.assertIn("HTTP 404", self.output)
        self.assertNotIn(URL_TOKEN, self.output)
        self.assertNotIn(APP_SECRET, self.output)

    def test_real_redirect_is_followed_only_to_an_allowed_host(self):
        self.server.bills = {"FR2": "2026-12-02T00:00:00+01:00"}
        self.config["allowed_hosts"] = {"127.0.0.1"}

        def http_check(url, hosts):  # la vraie règle, moins l'exigence de https (faux serveur en clair)
            if (urllib.parse.urlsplit(url).hostname or "") not in hosts:
                raise ob.BillError("adresse refusée")

        with mock.patch.object(ob, "check_url", http_check):
            self.server.pdf_mode["FR2"] = "redirect_bad"
            self.assertEqual(self.run_pass(), (0, 1))
            self.assertEqual(listing(self.dest), [])
            self.assertNotIn("/pdf/real", self.server.hits)  # le Location étranger n'a pas été suivi
            self.assertNotIn(URL_TOKEN, self.output)
            self.server.pdf_mode["FR2"] = "redirect_ok"
            self.assertEqual(self.run_pass(), (1, 0))
            self.assertEqual(listing(self.dest), ["OVH - FR2 - 2026-12-02.pdf"])
            self.assertIn("/pdf/real", self.server.hits)

    def test_cut_response_is_a_retried_network_error_and_the_pass_goes_on(self):
        self.server.pdf_mode["FR2"] = "short"
        self.assertEqual(self.run_pass(), (1, 1))
        self.assertIn("réseau (IncompleteRead)", self.output)
        self.assertEqual(self.sleep.call_count, len(ob.RETRY_DELAYS))
        self.assertEqual(listing(self.dest), ["OVH - FR3 - 2026-12-20.pdf"])

    def test_ignored_bill_is_never_fetched(self):
        self.config["ignored"] = {"FR2"}
        self.assertEqual(self.run_pass(), (1, 0))
        self.assertNotIn("/1.0/me/bill/FR2", self.server.hits)
        self.assertNotIn("FR2", read_state(self.config))

    def test_state_is_written_once_per_deposit_and_once_for_the_old_ones(self):
        with mock.patch.object(ob, "save_state", wraps=ob.save_state) as spy:
            self.run_pass()
            self.assertEqual(spy.call_count, 2)  # FR2, FR3 ; FR1 (ancienne) part avec eux
            spy.reset_mock()
            self.server.bills = {"FR1": "2026-01-10T00:00:00+01:00", "FR0": "2025-01-10T00:00:00+01:00"}
            os.unlink(self.config["state_file"])
            self.run_pass()
            self.assertEqual(spy.call_count, 1)  # seulement des anciennes : une écriture en fin de passage

    def test_crash_between_deposit_and_state_gives_no_duplicate(self):
        real_save = ob.save_state

        def die_after_a_deposit(path, state):
            if "done" in state.values():
                raise RuntimeError("coupure")
            real_save(path, state)

        with mock.patch.object(ob, "save_state", side_effect=die_after_a_deposit):
            with self.assertRaises(RuntimeError):
                self.run_pass()
        self.assertEqual(listing(self.dest), ["OVH - FR2 - 2026-12-02.pdf"])
        self.assertEqual(self.run_pass(), (2, 0))  # FR2 déjà là : compté, pas redéposé
        self.assertEqual(listing(self.dest), ["OVH - FR2 - 2026-12-02.pdf", "OVH - FR3 - 2026-12-20.pdf"])
        self.assertEqual(os.listdir(self.tmp), [])

    def test_dry_run_writes_nothing(self):
        self.assertEqual(self.run_pass(dry_run=True), (0, 0))
        self.assertEqual(listing(self.dest), [])
        self.assertFalse(os.path.exists(self.config["state_file"]))

    def test_unreadable_state_is_never_overwritten(self):
        with open(self.config["state_file"], "w") as f:
            f.write("[]")
        with self.assertRaises(ob.BillError):
            self.run_pass()
        self.assertEqual(listing(self.dest), [])

    def test_unsafe_bill_id_is_refused(self):
        self.server.bills["../x"] = "2026-12-05T00:00:00Z"
        self.assertEqual(self.run_pass(), (2, 1))


class CheckUrl(unittest.TestCase):
    hosts = {"www.ovh.com"}

    def test_accepts_only_https_on_an_expected_host(self):
        ob.check_url("https://www.ovh.com/cgi-bin/facture.pdf?a=b", self.hosts)
        ob.check_url("https://WWW.OVH.COM:443/x", self.hosts)
        for bad in (
            "http://www.ovh.com/x",
            "https://evil.example/x",
            "https://www.ovh.com.evil.example/x",
            "https://user@www.ovh.com/x",
            "https://www.ovh.com:8443/x",
            "ftp://www.ovh.com/x",
            "//www.ovh.com/x",
            "",
        ):
            with self.subTest(bad=bad), self.assertRaises(ob.BillError):
                ob.check_url(bad, self.hosts)

    def test_every_redirect_is_checked(self):
        handler = ob.CheckedRedirect(self.hosts)
        request = urllib.request.Request("https://www.ovh.com/a")
        args = (request, None, 302, "Found", {})
        self.assertIsNotNone(handler.redirect_request(*args, "https://www.ovh.com/b"))
        self.assertIsNotNone(handler.redirect_request(*args, "/b"))
        for bad in ("https://evil.example/b", "http://www.ovh.com/b"):
            with self.assertRaises(ob.BillError):
                handler.redirect_request(*args, bad)

    def test_api_calls_never_follow_a_redirect(self):
        self.assertIsNone(ob.NoRedirect().redirect_request(None, None, 302, "", {}, "https://evil.example/"))


class Main(Base):
    def write_config(self):
        path = os.path.join(os.path.dirname(self.tmp), "config.json")
        config = {k: v for k, v in self.config.items() if k not in ("since", "allowed_hosts")}
        config.update(since="2026-12-01", allowed_hosts=["www.ovh.com"], push_url="https://kuma.example/api/push/fake", uptime_push_bin="/usr/bin/uptime-push")
        with open(path, "w") as f:
            json.dump(config, f)
        return path

    def main_with(self, argv):
        with mock.patch("sys.argv", ["x"] + argv), mock.patch.object(ob.subprocess, "run") as run, redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            run.return_value.returncode = 0
            code = ob.main()
        return code, run

    def test_success_pushes_up_with_the_url_on_stdin_only(self):
        code, run = self.main_with(["--config", self.write_config()])
        self.assertEqual(code, 0)
        argv = run.call_args.args[0]
        self.assertEqual(argv[-2], "up")
        self.assertNotIn("fake", " ".join(argv).replace("fake-", ""))
        self.assertIn("https://kuma.example/api/push/fake", run.call_args.kwargs["input"])

    def test_failure_pushes_down_and_exits_one(self):
        self.server.pdf_mode["FR2"] = "html"
        code, run = self.main_with(["--config", self.write_config()])
        self.assertEqual(code, 1)
        self.assertEqual(run.call_args.args[0][-2], "down")

    def test_api_failure_pushes_down(self):
        self.server.list_status = 500
        with mock.patch.object(ob, "RETRY_DELAYS", ()):
            code, run = self.main_with(["--config", self.write_config()])
        self.assertEqual(code, 1)
        self.assertEqual(run.call_args.args[0][-2], "down")

    def test_invalid_configuration_still_pushes_down(self):
        path = self.write_config()
        with open(path) as f:
            config = json.load(f)
        config["since"] = "pas une date"
        with open(path, "w") as f:
            json.dump(config, f)
        code, run = self.main_with(["--config", path])
        self.assertEqual(code, 1)
        self.assertEqual(run.call_args.args[0][-2], "down")
        self.assertIn("https://kuma.example/api/push/fake", run.call_args.kwargs["input"])

    def test_dry_run_pushes_nothing(self):
        code, run = self.main_with(["--config", self.write_config(), "--dry-run"])
        self.assertEqual(code, 0)
        run.assert_not_called()


if __name__ == "__main__":
    unittest.main()
