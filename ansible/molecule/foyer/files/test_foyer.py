"""Tests de foyer.py (rôle foyer), lancés par verify.yml.

Usage : python3 -I -m unittest discover -s <dossier> -p 'test_*.py', le
dossier contenant ce fichier, foyer.py et kuma_summary.py (rôle homepage).
"""

import contextlib
import http.client
import io
import os
import tempfile
import threading
import unittest
import urllib.parse
from datetime import datetime
from http.server import ThreadingHTTPServer

import foyer
import kuma_summary as kuma

ORIGIN = "https://maison.example.invalid"
SERVICES = [
    {"nom": "Photos", "phrase": "Toutes nos photos", "url": "https://photos.example.invalid", "moniteur": "Healthcheck Immich",
     "panne": "Les photos sont en panne", "note": "Vos photos ne sont pas perdues."},
    {"nom": "Films", "phrase": "À la télé", "url": "https://media.example.invalid", "moniteur": "Healthcheck NAS"},
    {"nom": "Budget", "phrase": "Les comptes", "url": "https://budget.example.invalid", "moniteur": "ActualBudget", "dehors": True},
]
NOW = datetime(2026, 12, 26, 20, 0, tzinfo=foyer.TZ).timestamp()
AT_1410 = datetime(2026, 12, 26, 14, 10, tzinfo=foyer.TZ).timestamp()
AT_1842 = datetime(2026, 12, 25, 18, 42, tzinfo=foyer.TZ).timestamp()


def metrics(**status):
    return "".join(
        f'monitor_status{{monitor_id="{i}",monitor_name="{name.replace("_", " ")}",monitor_type="http"}} {value}\n'
        for i, (name, value) in enumerate(status.items())
    )


M_OK = metrics(Healthcheck_Immich=1, Healthcheck_NAS=1, ActualBudget=1)


class ViewTest(unittest.TestCase):
    def snap(self, **states):
        return {f"{k.replace('_', ' ')}": v for k, v in states.items()}

    def test_all_up(self):
        page = foyer.view(SERVICES, self.snap(Healthcheck_Immich=("ok", None), Healthcheck_NAS=("ok", None), ActualBudget=("ok", None)), NOW)
        self.assertEqual(page["titre"], "Tout marche")
        self.assertEqual([css for _, css, _ in page["fenetres"]], ["", "", ""])

    def test_one_down_says_since_when(self):
        page = foyer.view(SERVICES, self.snap(Healthcheck_Immich=("down", AT_1410), Healthcheck_NAS=("ok", None), ActualBudget=("ok", None)), NOW)
        self.assertEqual(page["titre"], "Les photos sont en panne")
        self.assertIn("Depuis 14 h 10.", page["phrase"])
        self.assertIn("Vos photos ne sont pas perdues.", page["phrase"])
        self.assertEqual(page["fenetres"][0][1:], ("off", "En panne depuis 14 h 10"))

    def test_whole_house_down_but_not_budget(self):
        page = foyer.view(SERVICES, self.snap(Healthcheck_Immich=("down", AT_1842), Healthcheck_NAS=("down", AT_1842), ActualBudget=("ok", None)), NOW)
        self.assertEqual(page["titre"], "La maison ne répond plus")
        self.assertIn("Depuis hier à 18 h 42", page["phrase"])
        self.assertEqual(page["fenetres"][0][1:], ("off", "Coupé depuis hier à 18 h 42"))
        self.assertEqual(page["fenetres"][2][1], "")

    def test_budget_down_alone_is_not_the_house(self):
        page = foyer.view(SERVICES, self.snap(Healthcheck_Immich=("ok", None), Healthcheck_NAS=("ok", None), ActualBudget=("down", AT_1410)), NOW)
        self.assertEqual(page["titre"], "Budget est en panne")

    def test_two_down(self):
        page = foyer.view(SERVICES, self.snap(Healthcheck_Immich=("down", AT_1410), Healthcheck_NAS=("ok", None), ActualBudget=("down", AT_1410)), NOW)
        self.assertEqual(page["titre"], "Plusieurs services sont en panne")

    def test_kuma_silent_never_says_all_fine(self):
        page = foyer.view(SERVICES, None, NOW)
        self.assertIn("inconnu", page["titre"])
        self.assertNotIn("marche", page["titre"].lower())
        self.assertEqual({css for _, css, _ in page["fenetres"]}, {"nc"})

    def test_missing_monitor_is_unknown_not_up(self):
        page = foyer.view(SERVICES, self.snap(Healthcheck_Immich=("ok", None), ActualBudget=("ok", None)), NOW)
        self.assertNotEqual(page["titre"], "Tout marche")
        self.assertEqual(page["fenetres"][1][1:], ("nc", "État inconnu"))


class EtatTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = os.path.join(folder.name, "etat.json")
        self.now = 1000.0
        self.text = M_OK

    def etat(self):
        def fetch(url, key):
            if isinstance(self.text, Exception):
                raise self.text
            return self.text

        return foyer.Etat(SERVICES, "https://kuma.invalid/metrics", "k", self.path, fetcher=fetch, clock=lambda: self.now)

    def test_first_down_is_kept_until_recovery_and_survives_a_restart(self):
        etat = self.etat()
        self.text = metrics(Healthcheck_Immich=0, Healthcheck_NAS=1, ActualBudget=1)
        etat.refresh()
        self.now = 1300.0
        etat.refresh()
        self.assertEqual(etat.snapshot()["Healthcheck Immich"], ("down", 1000.0))
        self.assertEqual(self.etat().since, {"Healthcheck Immich": 1000.0})
        self.text = M_OK
        etat.refresh()
        self.assertEqual(etat.snapshot()["Healthcheck Immich"], ("ok", None))
        self.assertEqual(etat.since, {})

    def test_pending_is_not_down(self):
        etat = self.etat()
        self.text = metrics(Healthcheck_Immich=2, Healthcheck_NAS=1, ActualBudget=1)
        etat.refresh()
        self.assertEqual(etat.snapshot()["Healthcheck Immich"], ("ok", None))

    def test_kuma_silent_then_stale(self):
        etat = self.etat()
        etat.refresh()
        self.assertIsNotNone(etat.snapshot())
        self.now += foyer.STALE_SECONDS + 1
        self.assertIsNone(etat.snapshot())
        self.now = 2000.0
        self.text = kuma.FetchError("HTTP 502")
        with contextlib.redirect_stderr(io.StringIO()):
            etat.refresh()
        self.assertIsNone(etat.snapshot())

    def test_down_time_is_kept_while_kuma_is_silent(self):
        etat = self.etat()
        self.text = metrics(Healthcheck_Immich=0, Healthcheck_NAS=1, ActualBudget=1)
        etat.refresh()
        self.text = kuma.FetchError("HTTP 502")
        self.now = 1500.0
        with contextlib.redirect_stderr(io.StringIO()):
            etat.refresh()
        self.assertEqual(etat.since, {"Healthcheck Immich": 1000.0})

    def test_empty_metrics_is_an_error(self):
        etat = self.etat()
        self.text = "# rien\n"
        with contextlib.redirect_stderr(io.StringIO()):
            etat.refresh()
        self.assertIsNone(etat.snapshot())


class RenderTest(unittest.TestCase):
    def test_everything_is_escaped(self):
        evil = [{**SERVICES[0], "nom": "<script>alert(1)</script>", "url": 'https://x.invalid/"><b>', "phrase": "<i>"}]
        page = foyer.render(evil, {"Healthcheck Immich": ("ok", None)}, NOW)
        self.assertNotIn("<script>alert", page)
        self.assertNotIn('invalid/"', page)
        self.assertIn("&lt;script&gt;", page)

    def test_unknown_notice_is_not_reflected(self):
        page = foyer.render(SERVICES, None, NOW, notice="<b>x</b>")
        self.assertNotIn("<b>x</b>", page)

    def test_no_form_without_ntfy(self):
        self.assertNotIn("<form", foyer.render(SERVICES, None, NOW, can_send=False))
        self.assertIn("<form", foyer.render(SERVICES, None, NOW))

    def test_not_the_maintenance_title(self):
        # Le moniteur « Healthcheck Foyer » lit ce titre comme une panne.
        self.assertNotIn("Service temporairement indisponible", foyer.render(SERVICES, None, NOW))


class LimiterTest(unittest.TestCase):
    def test_limit_and_window(self):
        now = [0.0]
        limiter = foyer.Limiter(2, 10, clock=lambda: now[0])
        self.assertEqual([limiter.allow("a"), limiter.allow("a"), limiter.allow("a"), limiter.allow("b")], [True, True, False, True])
        now[0] = 11
        self.assertTrue(limiter.allow("a"))

    def test_clean(self):
        self.assertEqual(foyer.clean(" a\x00b\x1b\r\nc "), "ab\nc")
        self.assertEqual(len(foyer.clean("x" * 900)), foyer.MAX_TEXT)


class ServerTest(unittest.TestCase):
    def start(self, token="tk_fake", sent=None, ok=True):
        sent = [] if sent is None else sent

        def publish(url, tok, title, message):
            sent.append((url, tok, title, message))
            return ok

        original = foyer.publish
        foyer.publish = publish
        self.addCleanup(setattr, foyer, "publish", original)
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        etat = foyer.Etat(SERVICES, "", "", os.path.join(folder.name, "e.json"), fetcher=lambda u, k: M_OK)
        etat.refresh()
        config = {"services": SERVICES, "origin": ORIGIN, "ntfy_url": "http://ntfy.invalid:8080" if token else "", "ntfy_token": token}
        handler = foyer.make_handler(config, etat, foyer.Limiter(2, 600), foyer.Limiter(3, 600))
        server = ThreadingHTTPServer(("127.0.0.1", 0), handler)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        self.port = server.server_address[1]
        return sent

    def request(self, method, path, body=None, headers=None):
        connection = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
        connection.request(method, path, body=body, headers=headers or {})
        response = connection.getresponse()
        data = response.read().decode()
        connection.close()
        return response, data

    def post(self, text="La télé ne marche plus", subject="Quelque chose ne marche pas", origin=ORIGIN, user="alice", length=None):
        body = urllib.parse.urlencode({"sujet": subject, "texte": text})
        headers = {"Content-Type": "application/x-www-form-urlencoded", "Remote-User": user}
        if origin:
            headers["Origin"] = origin
        if length is not None:
            headers["Content-Length"] = str(length)
        with contextlib.redirect_stderr(io.StringIO()):
            return self.request("POST", "/prevenir", body, headers)[0]

    def test_pages(self):
        self.start()
        response, page = self.request("GET", "/")
        self.assertEqual(response.status, 200)
        self.assertIn("Tout marche", page)
        for leak in ("ntfy.invalid", "tk_fake", "kuma"):
            self.assertNotIn(leak, page)
        self.assertEqual(response.getheader("Server").strip(), "foyer")
        self.assertIn("frame-ancestors 'none'", response.getheader("Content-Security-Policy"))
        self.assertEqual(self.request("GET", "/healthz")[0].status, 200)
        self.assertEqual(self.request("GET", "/autre")[0].status, 404)

    def test_message_is_published_with_the_user_and_redirects(self):
        sent = self.start()
        response = self.post()
        self.assertEqual((response.status, response.getheader("Location")), (303, "/?envoi=ok#prevenir"))
        self.assertEqual(sent, [("http://ntfy.invalid:8080", "tk_fake", "Foyer : Quelque chose ne marche pas", "alice : La télé ne marche plus")])
        self.assertIn("envoyé. Sylvain a reçu", self.request("GET", "/?envoi=ok")[1])

    def test_wrong_or_missing_origin_is_refused(self):
        sent = self.start()
        self.assertEqual(self.post(origin="https://autre.example.invalid").status, 403)
        self.assertEqual(self.post(origin="").status, 403)
        self.assertEqual(sent, [])

    def test_bad_requests(self):
        sent = self.start()
        self.assertEqual(self.post(length=foyer.MAX_BODY + 1).status, 413)
        self.assertEqual(self.post(subject="Inventé").status, 400)
        self.assertEqual(self.post(text="  ").getheader("Location"), "/?envoi=vide#prevenir")
        self.assertEqual(sent, [])

    def test_rate_limit_per_user_then_overall(self):
        sent = self.start()
        results = [self.post(user="alice").getheader("Location") for _ in range(3)]
        self.assertEqual(results[2], "/?envoi=limite#prevenir")
        self.assertEqual(self.post(user="bob").getheader("Location"), "/?envoi=ok#prevenir")
        self.assertEqual(self.post(user="carol").getheader("Location"), "/?envoi=limite#prevenir")
        self.assertEqual(len(sent), 3)

    def test_ntfy_failure_is_reported_not_hidden(self):
        self.start(ok=False)
        self.assertEqual(self.post().getheader("Location"), "/?envoi=indisponible#prevenir")

    def test_without_token_the_form_is_unavailable(self):
        sent = self.start(token="")
        self.assertIn("ne marche pas pour l'instant", self.request("GET", "/")[1])
        self.assertEqual(self.post().getheader("Location"), "/?envoi=indisponible#prevenir")
        self.assertEqual(sent, [])


if __name__ == "__main__":
    unittest.main()
