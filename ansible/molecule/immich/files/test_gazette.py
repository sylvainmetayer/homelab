"""Tests de gazette.py (rôle immich), lancés par verify.yml.

Usage : python3 -I -m unittest discover -s <dossier> -p 'test_*.py', le
dossier contenant ce fichier et gazette.py.
"""

import contextlib
import datetime
import http.server
import io
import json
import threading
import unittest
import urllib.error
import urllib.request

import gazette

UUID = "00000000-0000-4000-8000-0000000000%02d"


def asset(n, when, people=(), make="Appareil", **more):
    exif = {"make": make, "city": more.pop("city", None), "rating": None, "description": more.pop("description", "")}
    return {"id": UUID % n, "type": "IMAGE", "isFavorite": False, "localDateTime": when, "width": 400, "height": 300,
            "people": [{"name": p, "isHidden": False} for p in people], "exifInfo": exif} | more


ASSETS = [
    asset(1, "2026-12-20T15:00:00.000Z", ["Alice Martin", "Moi", "Zoé"], city="Bordeaux"),
    asset(2, "2026-12-20T15:01:00.000Z"),  # même rafale que 1, moins bonne
    asset(3, "2026-12-21T10:00:00.000Z", make=None),  # capture d'écran
    asset(4, "2026-12-01T09:00:00.000Z", description="<b>Marché</b>"),
    asset(5, "2026-12-22T09:00:00.000Z", type="VIDEO"),
    asset(6, "2026-12-23T09:00:00.000Z", make=None, isFavorite=True),
]


class FakeImmich(http.server.BaseHTTPRequestHandler):
    seen, fail = [], False

    def log_message(self, *args):
        pass

    def answer(self, status, body=b"", **headers):
        self.send_response(status)
        for name, value in headers.items():
            self.send_header(name.replace("_", "-"), value)
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        self.seen.append((self.path, self.headers["x-api-key"], body))
        if self.fail:
            return self.answer(500)
        self.answer(200, json.dumps({"assets": {"items": ASSETS}}).encode(), Content_Type="application/json")

    def do_GET(self):
        self.seen.append((self.path, self.headers["x-api-key"], None))
        if self.path.endswith("size=fullsize"):  # comme Immich pour un JPEG : renvoi vers l'original
            return self.answer(302, Location=self.path.replace("/thumbnail?size=fullsize", "/original"))
        self.answer(200, b"JPEG", Content_Type="text/html" if UUID % 9 in self.path else "image/jpeg")


@contextlib.contextmanager
def serve(handler):
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        yield f"http://127.0.0.1:{server.server_port}"
    finally:
        server.shutdown()
        server.server_close()


class Choice(unittest.TestCase):
    def test_pick(self):
        self.assertEqual([a["id"] for a in gazette.pick(ASSETS)], [UUID % n for n in (6, 1, 4)])
        self.assertEqual([a["id"] for a in gazette.pick(ASSETS, limit=1)], [UUID % 1])

    def test_burst_is_bounded(self):
        every_two_minutes = [asset(n, f"2026-12-20T15:{2 * n:02d}:00.000Z") for n in range(6)]
        self.assertEqual(len(gazette.pick(every_two_minutes)), 3)

    def test_caption(self):
        skip = frozenset({"moi"})
        self.assertEqual(gazette.caption(ASSETS[0], skip), "Dimanche 20 décembre, à Bordeaux, avec Alice et Zoé.")
        self.assertEqual(gazette.caption(ASSETS[0]), "Dimanche 20 décembre, à Bordeaux, avec Alice, Moi et Zoé.")
        self.assertEqual(gazette.caption(ASSETS[3]), "Mardi 1er décembre. <b>Marché</b>")

    def test_next_reminder(self):
        at = datetime.datetime
        for now, want in ((at(2026, 12, 26, 23, 0), at(2026, 12, 27, 18, 0)), (at(2026, 12, 27, 17, 59), at(2026, 12, 27, 18, 0)),
                          (at(2026, 12, 27, 18, 0), at(2027, 1, 3, 18, 0)), (at(2026, 12, 28, 8, 0), at(2027, 1, 3, 18, 0))):
            self.assertEqual(gazette.next_reminder(now, 18), want)


class Site(unittest.TestCase):
    def setUp(self):
        FakeImmich.seen, FakeImmich.fail = [], False
        immich = self.enterContext(serve(FakeImmich))
        self.site = self.enterContext(serve(gazette.make_handler(gazette.Immich(immich, "cle"), "alice", frozenset({"moi"}))))

    def get(self, path, user="alice"):
        request = urllib.request.Request(self.site + path, headers={"Remote-User": user} if user else {})
        try:
            with urllib.request.urlopen(request) as answer:
                return answer.status, answer.headers.get_content_type(), answer.read().decode()
        except urllib.error.HTTPError as error:
            with error:
                return error.code, error.headers.get_content_type(), error.read().decode()

    def test_only_the_owner_sees_the_photos(self):
        for path in ("/", f"/photo/{UUID % 1}/preview", "/gazette.js"):
            for user in (None, "zoe"):
                self.assertEqual(self.get(path, user)[0], 403)
        self.assertEqual(FakeImmich.seen, [])
        self.assertEqual(self.get("/healthz", None)[0], 200)

    def test_page(self):
        status, _, body = self.get("/?jours=30")
        self.assertEqual(status, 200)
        self.assertEqual(body.count("<article"), 3)
        self.assertIn("&lt;b&gt;Marché&lt;/b&gt;", body)
        self.assertNotIn("<b>Marché", body)
        path, key, asked = FakeImmich.seen[0]
        self.assertEqual((path, key, asked["withPeople"]), ("/api/search/metadata", "cle", True))
        self.assertEqual(asked["visibility"], "timeline")
        self.assertIn('/preview?edited"', gazette.page([ASSETS[0] | {"isEdited": True}], 7, frozenset()))
        self.assertEqual(self.get("/?jours=9999")[0], 200)
        self.assertIn('aria-current=page>7 jours', self.get("/?jours=x")[2])

    def test_photo(self):
        self.assertEqual(self.get(f"/photo/{UUID % 1}/fullsize"), (200, "image/jpeg", "JPEG"))
        self.assertEqual(FakeImmich.seen[-1][:2], (f"/api/assets/{UUID % 1}/original", "cle"))
        self.assertEqual(self.get(f"/photo/{UUID % 9}/preview")[0], 502)  # pas une image
        self.get(f"/photo/{UUID % 1}/preview?edited")
        self.assertEqual(FakeImmich.seen[-1][0], f"/api/assets/{UUID % 1}/thumbnail?size=preview&edited=true")
        seen = len(FakeImmich.seen)
        for path in ("/photo/../preview", f"/photo/{UUID % 1}/original", "/photo/x/preview", "/api/users"):
            self.assertEqual(self.get(path)[0], 404)
        self.assertEqual(len(FakeImmich.seen), seen)

    def test_immich_down(self):
        FakeImmich.fail = True
        with contextlib.redirect_stdout(io.StringIO()) as log:
            self.assertEqual(self.get("/")[0], 502)
        self.assertEqual(log.getvalue(), "Immich : HTTPError 500\n")


if __name__ == "__main__":
    unittest.main()
