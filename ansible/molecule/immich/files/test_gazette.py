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
from unittest import mock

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


def placed(n, when, lat, lng, **more):
    item = asset(n, when, **more)
    item["exifInfo"] |= {"latitude": lat, "longitude": lng}
    return item


TRIP_PAGES = {
    1: [placed(21, "2026-06-14T10:00:00.000Z", 43.77, 11.25), placed(22, "2026-06-15T10:00:00.000Z", 48.85, 2.35),
        asset(23, "2026-06-16T10:00:00.000Z")],
    # 24 : veille du départ, rendue par la marge d'un jour ; 25 : dernier soir, près de l'hôtel.
    2: [placed(24, "2026-06-13T23:00:00.000Z", 43.77, 11.25), placed(25, "2026-06-16T23:30:00.000Z", 43.0, 11.0, type="VIDEO")],
}
TRIPS = [
    {"id": 3, "title": "Noël <2026>", "start_date": "2999-12-20", "end_date": "2999-12-27"},
    {"id": 12, "title": "Toscane & co", "start_date": "2026-06-14", "end_date": "2026-06-16"},
    {"id": 7, "title": "Idée sans dates", "start_date": None, "end_date": None},
]
TRIP = TRIPS[1] | {"days": [{"places": [{"lat": 43.76, "lng": 11.25}, {"lat": None, "lng": None}]}],
                   "accommodations": [{"lat": 43.01, "lng": 11.01}]}


class FakeTrek:
    def get(self, path):
        return {"trips": TRIPS} if not path else TRIP


class FakeImmich(http.server.BaseHTTPRequestHandler):
    seen, fail, albums = [], 0, []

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
            return self.answer(self.fail)
        if self.path == "/api/albums":
            return self.answer(201, json.dumps({"id": UUID % 50}).encode(), Content_Type="application/json")
        # Les voyages lisent page par page, la gazette une seule.
        items = {"items": ASSETS} if "page" not in body else {"items": TRIP_PAGES[body["page"]], "nextPage": "2" if body["page"] == 1 else None}
        self.answer(200, json.dumps({"assets": items}).encode(), Content_Type="application/json")

    def do_GET(self):
        self.seen.append((self.path, self.headers["x-api-key"], None))
        if self.path.startswith("/api/albums?"):
            return self.answer(200, json.dumps(self.albums).encode(), Content_Type="application/json")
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
        self.assertEqual(gazette.next_reminder(at(2026, 12, 28, 8, 0), 18, daily=True), at(2026, 12, 28, 18, 0))
        self.assertEqual(gazette.next_reminder(at(2026, 12, 28, 18, 0), 18, daily=True), at(2026, 12, 29, 18, 0))

    def test_distance(self):
        self.assertAlmostEqual(gazette.distance_km((48.8566, 2.3522), (44.8378, -0.5792)), 499, delta=2)

    def test_unplanned_places_count(self):
        self.assertEqual(gazette.trip_points({"unplanned_places": [{"lat": 1.0, "lng": 2.0}]}), [(1.0, 2.0)])

    def test_trek_sends_the_pangolin_token(self):
        with mock.patch.object(urllib.request, "urlopen", return_value=io.BytesIO(b"{}")) as opened:
            gazette.Trek("https://trek.test/", "cle", "id", "jeton").get("/12")
        request = opened.call_args.args[0]
        self.assertEqual(request.full_url, "https://trek.test/api/v1/trips/12")
        self.assertEqual(request.headers, {"Authorization": "Bearer cle", "P-access-token-id": "id", "P-access-token": "jeton"})

    def test_trip_reminder_the_day_after_the_return(self):
        sent = []
        with mock.patch.object(gazette, "notify", lambda env, *args: sent.append(args)):
            for day in (16, 17, 18):
                gazette.remind_trips(FakeTrek(), {}, datetime.date(2026, 6, day))
        self.assertEqual([args[2] for args in sent], ["/voyage/12"])


class Site(unittest.TestCase):
    def setUp(self):
        FakeImmich.seen, FakeImmich.fail, FakeImmich.albums = [], False, []
        immich = self.enterContext(serve(FakeImmich))
        self.site = self.enterContext(serve(gazette.make_handler(gazette.Immich(immich, "cle"), "alice", frozenset({"moi"}),
                                                                         FakeTrek(), "https://photos.test")))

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

    def post(self, path, fields, **headers):
        body = urllib.parse.urlencode(fields, doseq=True).encode()
        request = urllib.request.Request(self.site + path, body, {"Remote-User": "alice", "Sec-Fetch-Site": "same-origin"} | headers)
        try:
            with urllib.request.urlopen(request) as answer:
                return answer.status, answer.read().decode()
        except urllib.error.HTTPError as error:
            with error:
                return error.code, error.read().decode()

    def test_trips(self):
        status, _, body = self.get("/voyages")
        self.assertEqual(status, 200)
        self.assertEqual(body.count("<li>"), 1)
        self.assertIn('<a href="/voyage/12">Toscane &amp; co</a>, du 14 juin 2026 au 16 juin 2026', body)
        self.assertIn('href="/voyages"', self.get("/")[2])
        self.assertEqual(self.get("/voyages", "zoe")[0], 403)

    def test_trip(self):
        body = self.get("/voyage/12")[2]
        self.assertEqual([n for n in range(21, 26) if f'value="{UUID % n}" checked' in body], [21, 25])
        self.assertEqual([n for n in range(21, 26) if f'value="{UUID % n}">' in body], [22, 23])
        for title in ("Près des lieux du voyage (2)", "Loin des lieux notés (1)", "Sans position (1)"):
            self.assertIn(title, body)
        self.assertNotIn("porte déjà ce nom", body)
        FakeImmich.albums = [{"id": UUID % 60}]
        self.assertIn(f"https://photos.test/albums/{UUID % 60}", self.get("/voyage/12")[2])
        for unknown in (3, 7, 99):  # à venir, sans dates, inexistant
            self.assertEqual(self.get(f"/voyage/{unknown}")[0], 404)

    def test_album_is_created_only_on_demand(self):
        self.get("/voyage/12")
        self.assertFalse([p for p, _, body in FakeImmich.seen if p == "/api/albums"])
        fields = {"nom": " Toscane ", "id": [UUID % 21, UUID % 21, "../users", UUID % 25]}
        for headers in ({"Remote-User": "zoe"}, {"Sec-Fetch-Site": "cross-site"}, {"Sec-Fetch-Site": ""}):
            self.assertEqual(self.post("/voyage/12", fields, **headers)[0], 403)
        self.assertEqual(self.post("/voyage/12", {"nom": "x"})[0], 400)
        self.assertEqual(self.post("/voyages", fields)[0], 404)
        self.assertFalse([p for p, _, body in FakeImmich.seen if p == "/api/albums"])
        status, body = self.post("/voyage/12", fields)
        self.assertEqual(status, 200)
        self.assertIn(f"https://photos.test/albums/{UUID % 50}", body)
        self.assertEqual(FakeImmich.seen[-1], ("/api/albums", "cle", {"albumName": "Toscane", "assetIds": [UUID % 21, UUID % 25]}))

    def test_no_trips_without_a_trek_key(self):
        with serve(gazette.make_handler(gazette.Immich("http://127.0.0.1:9", "cle"), "alice", frozenset())) as self.site:
            self.assertEqual([self.get("/voyages")[0], self.get("/voyage/12")[0], self.post("/voyage/12", {})[0]], [404] * 3)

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
        for status, title in ((500, "Immich ne répond pas"), (401, "Immich : clé refusée"), (403, "Immich : clé refusée")):
            FakeImmich.fail = status
            with contextlib.redirect_stdout(io.StringIO()) as log:
                answer = self.get("/")
            self.assertEqual(answer[0], 502)
            self.assertIn(title, answer[2])
            self.assertEqual(log.getvalue(), f"Immich : HTTPError {status}\n")


if __name__ == "__main__":
    unittest.main()
