#!/usr/bin/env python3
"""Page Gazette : choisir des photos d'Immich à partager vers l'appli Famileo.

Propose les meilleures photos des derniers jours (personnes nommées, favoris,
une seule par rafale) avec un début de texte (date, ville, prénoms). La personne
corrige, puis partage la photo depuis la feuille de partage du téléphone.
Aucun appel à Famileo : ses conditions réservent l'envoi à son site et à son appli.

Onglet Voyages (si TREK_API_KEY) : pour un voyage terminé dans TREK, les photos
prises à ces dates, cochées si elles sont près d'un lieu du voyage ; l'album
n'est créé dans Immich qu'à l'appui sur le bouton.

Rien n'est gardé ici ; « déjà partagée » vit dans le navigateur. La page montre
la photothèque du compte de la clé d'API : seul GAZETTE_USER (Remote-User, posé
par Pangolin) la voit. Bibliothèque standard seule.

Environnement : IMMICH_URL, IMMICH_API_KEY (asset.read, asset.view,
asset.download, et pour les voyages album.read, album.create), IMMICH_PUBLIC_URL,
TREK_URL, TREK_API_KEY (portées trips, places, accommodations), TREK_ACCESS_TOKEN_ID
et TREK_ACCESS_TOKEN (jeton d'accès Pangolin de TREK), GAZETTE_USER, GAZETTE_SKIP_NAMES (prénoms tus, « a,b »),
GAZETTE_PORT (8080) ; rappel du dimanche si NTFY_TOKEN : NTFY_URL, NTFY_TOPIC,
GAZETTE_URL, GAZETTE_REMINDER_HOUR (18).
"""

import contextlib
import datetime
import html
import http.server
import json
import math
import os
import re
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

DAYS = (7, 14, 30)
MAX_PHOTOS = 24
BURST_SECONDS = 180
MAX_BYTES = 60 * 1024 * 1024
NEAR_KM = 30
MAX_FORM = 1024 * 1024
UUID = r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}"
PHOTO = re.compile(rf"/photo/({UUID})/(thumbnail|preview|fullsize)")
TRIP = re.compile(r"/voyage/(\d{1,9})")
WEEKDAYS = ("Lundi", "Mardi", "Mercredi", "Jeudi", "Vendredi", "Samedi", "Dimanche")
MONTHS = ("janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août",
          "septembre", "octobre", "novembre", "décembre")


def local_time(asset):
    # localDateTime : l'heure du lieu de la prise, écrite comme de l'UTC.
    return datetime.datetime.fromisoformat(asset["localDateTime"].replace("Z", "+00:00")).replace(tzinfo=None)


def first_names(asset, skip):
    names = []
    for person in asset.get("people") or []:
        first = (person.get("name") or "").split(" ")[0]
        if first and not person.get("isHidden") and first.lower() not in skip and first not in names:
            names.append(first)
    return names


def score(asset, skip):
    exif = asset.get("exifInfo") or {}
    return (4 * bool(asset.get("isFavorite")) + (exif.get("rating") or 0)
            + 2 * min(len(first_names(asset, skip)), 3) + bool(exif.get("city")) + 2 * bool(exif.get("description")))


def pick(assets, skip=frozenset(), limit=MAX_PHOTOS):
    """Une photo par rafale, puis les mieux notées, dans l'ordre des dates."""
    # Sans appareil ni ville : capture d'écran, image reçue. Gardée si quelqu'un y est nommé ou si elle est en favori.
    kept = [a for a in assets if a.get("type") == "IMAGE" and (
        a.get("isFavorite") or first_names(a, skip)
        or any((a.get("exifInfo") or {}).get(k) for k in ("make", "city")))]
    bursts = []
    for asset in sorted(kept, key=local_time):
        # Comptée depuis la première photo : enchaînée de proche en proche, une fête entière ne ferait qu'une rafale.
        if not bursts or (local_time(asset) - local_time(bursts[-1][0])).total_seconds() > BURST_SECONDS:
            bursts.append([])
        bursts[-1].append(asset)
    best = [max(burst, key=lambda a: score(a, skip)) for burst in bursts]
    best.sort(key=lambda a: (score(a, skip), a["localDateTime"]), reverse=True)
    return sorted(best[:limit], key=local_time, reverse=True)


def caption(asset, skip=frozenset()):
    when, exif = local_time(asset), asset.get("exifInfo") or {}
    day = "1er" if when.day == 1 else str(when.day)
    text = f"{WEEKDAYS[when.weekday()]} {day} {MONTHS[when.month - 1]}"
    if exif.get("city"):
        text += f", à {exif['city']}"
    names = first_names(asset, skip)
    if names:
        text += ", avec " + (" et ".join(filter(None, [", ".join(names[:-1]), names[-1]])))
    description = (exif.get("description") or "").strip()
    return f"{text}. {description}".strip()


def next_reminder(now, hour, daily=False):
    """Prochain dimanche (ou prochain jour) à l'heure dite, strictement après `now`."""
    target = (now + datetime.timedelta(days=0 if daily else 6 - now.weekday())).replace(hour=hour, minute=0, second=0, microsecond=0)
    return target if target > now else target + datetime.timedelta(days=1 if daily else 7)


def distance_km(a, b):
    lat1, lng1, lat2, lng2 = map(math.radians, (*a, *b))
    h = math.sin((lat2 - lat1) / 2) ** 2 + math.cos(lat1) * math.cos(lat2) * math.sin((lng2 - lng1) / 2) ** 2
    return 12742 * math.asin(min(1, math.sqrt(h)))


def trip_points(trip):
    stops = [p for day in trip.get("days") or [] for p in day.get("places") or []]
    stops += trip.get("unplanned_places") or []  # les lieux du voyage posés sur aucun jour
    return [(p["lat"], p["lng"]) for p in stops + (trip.get("accommodations") or [])
            if p.get("lat") is not None and p.get("lng") is not None]


def sort_by_place(assets, points):
    """(près d'un lieu du voyage, loin de tous, sans position), dans l'ordre des dates."""
    near, far, unknown = [], [], []
    for asset in sorted(assets, key=local_time):
        exif = asset.get("exifInfo") or {}
        here = (exif.get("latitude"), exif.get("longitude"))
        if None in here:
            unknown.append(asset)
        else:
            (near if any(distance_km(here, p) <= NEAR_KM for p in points) else far).append(asset)
    return near, far, unknown


def past_trips(trips, today):
    done = [t for t in trips if t.get("start_date") and t.get("end_date") and t["end_date"] < today.isoformat()]
    return sorted(done, key=lambda t: t["end_date"], reverse=True)


class Trek:
    def __init__(self, url, key, token_id="", token=""):
        self.url = url.rstrip("/")
        # Jeton Pangolin : ces routes demandent son authentification même depuis la maison (website_gazette.tf).
        self.headers = {"Authorization": f"Bearer {key}", "P-Access-Token-Id": token_id, "P-Access-Token": token}

    def get(self, path):
        request = urllib.request.Request(f"{self.url}/api/v1/trips{path}", headers=self.headers)
        with urllib.request.urlopen(request, timeout=30) as answer:
            return json.load(answer)


class Immich:
    def __init__(self, url, key):
        self.url, self.key = url.rstrip("/"), key

    def open(self, path, body=None):
        headers = {"x-api-key": self.key, "Accept": "*/*"}
        if body is not None:
            body, headers["Content-Type"] = json.dumps(body).encode(), "application/json"
        return urllib.request.urlopen(urllib.request.Request(self.url + "/api" + path, body, headers), timeout=30)

    def recent(self, days):
        after = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(days=days)
        # shortcut: les 1000 plus récentes seulement (une page), à paginer si un mois en compte davantage.
        # visibility : sans elle, Immich rend aussi les photos archivées et masquées.
        body = {"takenAfter": after.isoformat().replace("+00:00", "Z"), "type": "IMAGE", "visibility": "timeline",
                "withExif": True, "withPeople": True, "size": 1000}
        with self.open("/search/metadata", body) as answer:
            return json.load(answer)["assets"]["items"]

    def between(self, start, end):
        """Photos et vidéos des jours `start` à `end` compris, à l'heure du lieu de la prise."""
        first, last = datetime.date.fromisoformat(start), datetime.date.fromisoformat(end)
        # Un jour de marge de chaque côté : takenAfter et takenBefore sont en UTC.
        body = {"takenAfter": f"{first - datetime.timedelta(days=1)}T00:00:00.000Z",
                "takenBefore": f"{last + datetime.timedelta(days=2)}T00:00:00.000Z",
                "visibility": "timeline", "withExif": True, "size": 1000}
        found, page = [], 1
        while page:
            with self.open("/search/metadata", body | {"page": int(page)}) as answer:
                assets = json.load(answer)["assets"]
            found += assets["items"]
            page = assets.get("nextPage")
        return [a for a in found if first <= local_time(a).date() <= last]

    def album_named(self, name):
        with self.open("/albums?" + urllib.parse.urlencode({"name": name, "isOwned": "true"})) as answer:
            return next(iter(json.load(answer)), None)

    def create_album(self, name, ids):
        with self.open("/albums", {"albumName": name, "assetIds": ids}) as answer:
            return json.load(answer)["id"]


STYLE = """
:root{color-scheme:light dark;font:17px/1.5 system-ui,sans-serif}
body{margin:0 auto;max-width:40rem;padding:1rem}
h1{font-size:1.5rem;margin:.5rem 0}
nav{display:flex;gap:.5rem;margin:1rem 0}
nav a,button{font:inherit;min-height:44px;padding:0 1rem;display:inline-flex;align-items:center;border-radius:8px;border:1px solid GrayText;color:inherit;background:none;text-decoration:none}
nav a[aria-current]{background:CanvasText;color:Canvas}
article{margin:0 0 2.5rem}
img{display:block;width:100%;height:auto;border-radius:8px;background:color-mix(in srgb,CanvasText 10%,Canvas)}
textarea{box-sizing:border-box;width:100%;font:inherit;padding:.6rem;margin:.6rem 0;border-radius:8px;field-sizing:content;min-height:4.5rem}
button.go{background:#0b5cad;border-color:#0b5cad;color:#fff;font-weight:600}
.sent img{opacity:.45}
.state{margin-left:.7rem}
fieldset{border:0;padding:0;margin:0 0 2rem}
legend{font-weight:600;padding:0}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(6.5rem,1fr));gap:.4rem;margin-top:.6rem}
.grid label{position:relative}
.grid img{aspect-ratio:1;object-fit:cover}
.grid input{position:absolute;top:.4rem;left:.4rem;width:1.5rem;height:1.5rem}
label:has(input:not(:checked)) img{opacity:.45}
input[name=nom]{box-sizing:border-box;width:100%;font:inherit;padding:.6rem;margin:.3rem 0 1rem}
li{margin:.6rem 0}
"""

SCRIPT = """
const key = 'gazette-partagees', sent = new Set(JSON.parse(localStorage.getItem(key) || '[]'));
for (const card of document.querySelectorAll('article')) {
  const id = card.dataset.id, button = card.querySelector('button'), state = card.querySelector('.state'), text = card.querySelector('textarea');
  const mark = () => { card.classList.add('sent'); state.textContent = 'Déjà partagée'; };
  if (sent.has(id)) mark();
  let file;
  button.addEventListener('click', async () => {
    try {
      // Le texte est aussi copié : une appli peut ignorer celui de la feuille de partage.
      await navigator.clipboard.writeText(text.value).catch(() => {});
      if (!file) {
        state.textContent = 'Chargement de la photo…';
        const answer = await fetch(card.dataset.photo);
        if (!answer.ok) throw new Error('photo');
        // Redessinée : la copie perd les métadonnées de la photo, dont le lieu exact, et garde le bon sens. 4096 px couvrent une page A4.
        const image = await createImageBitmap(await answer.blob()), canvas = document.createElement('canvas');
        const scale = Math.min(1, 4096 / Math.max(image.width, image.height));
        canvas.width = Math.round(image.width * scale);
        canvas.height = Math.round(image.height * scale);
        canvas.getContext('2d').drawImage(image, 0, 0, canvas.width, canvas.height);
        const copy = await new Promise(done => canvas.toBlob(done, 'image/jpeg', 0.92));
        if (!copy) throw new Error('photo');
        file = new File([copy], `gazette-${id.slice(0, 8)}.jpg`, {type: 'image/jpeg'});
      }
      if (!navigator.canShare?.({files: [file]})) {
        state.textContent = 'Ce navigateur ne sait pas partager une photo : ouvre la page sur ton téléphone.';
        return;
      }
      await navigator.share({files: [file], text: text.value});
      sent.add(id);
      localStorage.setItem(key, JSON.stringify([...sent].slice(-500)));
      mark();
    } catch (e) {
      // Chargement trop long : le navigateur veut un nouvel appui avant d'ouvrir le partage.
      state.textContent = e.name === 'NotAllowedError' ? 'Photo prête, appuie encore.' : e.name === 'AbortError' ? '' : 'La photo n’a pas pu être chargée.';
    }
  });
}
"""


TRIP_SCRIPT = """
for (const all of document.querySelectorAll('input.all')) {
  const boxes = [...all.closest('fieldset').querySelectorAll('input[name=id]')];
  all.addEventListener('change', () => boxes.forEach(box => { box.checked = all.checked; }));
}
// Un second appui pendant la création ferait un second album.
document.querySelector('form')?.addEventListener('submit', e => { e.target.querySelector('button').disabled = true; });
"""


def french_date(day):
    when = datetime.date.fromisoformat(day)
    return f"{'1er' if when.day == 1 else when.day} {MONTHS[when.month - 1]} {when.year}"


def trips_page(trips):
    items = "".join(f'<li><a href="/voyage/{int(t["id"])}">{html.escape(t["title"])}</a>, '
                    f'du {french_date(t["start_date"])} au {french_date(t["end_date"])}</li>' for t in trips)
    return f'<h1>Voyages</h1><nav><a href="/">Gazette</a></nav><p>Choisis un voyage terminé pour préparer son album.</p>' \
           f'<ul>{items or "<li>Aucun voyage terminé dans TREK.</li>"}</ul>'


def trip_page(trip, groups, has_points, album_url):
    def grid(title, assets, checked):
        if not assets:
            return ""
        cells = "".join(
            f'<label><input type="checkbox" name="id" value="{html.escape(a["id"])}"{" checked" if checked else ""}>'
            f'<img src="/photo/{html.escape(a["id"])}/thumbnail" alt="{html.escape(("Vidéo, " if a.get("type") == "VIDEO" else "") + caption(a))}" loading="lazy"></label>'
            for a in assets)
        return (f'<fieldset><legend>{title} ({len(assets)})</legend><label><input type="checkbox" class="all"{" checked" if checked else ""}> Tout cocher</label>'
                f'<div class="grid">{cells}</div></fieldset>')

    near, far, unknown = groups
    title = html.escape(trip["title"])
    notes = "" if has_points else "<p>Ce voyage n’a aucun lieu avec une position dans TREK : à toi de cocher.</p>"
    if album_url:
        notes += f'<p>Un album porte déjà ce nom : <a href="{html.escape(album_url)}">l’ouvrir dans Immich</a>. En créer un ici en ajoute un second.</p>'
    form = (f'<form method="post"><label>Nom de l’album <input name="nom" required maxlength="200" value="{title}"></label>'
            + grid("Près des lieux du voyage", near, True) + grid("Loin des lieux notés", far, False) + grid("Sans position", unknown, False)
            + '<button class="go">Créer l’album dans Immich</button></form>')
    return (f'<h1>{title}</h1><nav><a href="/voyages">Voyages</a></nav><p>Du {french_date(trip["start_date"])} au {french_date(trip["end_date"])}.</p>{notes}'
            + (form if near or far or unknown else "<p>Aucune photo à ces dates.</p>") + '<script src="/voyages.js"></script>')


def page(assets, days, skip, trips=False):
    links = "".join(f'<a href="/?jours={d}"{" aria-current=page" if d == days else ""}>{d} jours</a>' for d in DAYS)
    links += '<a href="/voyages">Voyages</a>' * trips
    cards = "".join(
        f'<article data-id="{html.escape(a["id"])}" data-photo="/photo/{html.escape(a["id"])}/fullsize{query}">'
        f'<img src="/photo/{html.escape(a["id"])}/preview{query}" alt="{html.escape(caption(a, skip))}" loading="lazy"'
        + (f' width="{a["width"]}" height="{a["height"]}"' if a.get("width") and a.get("height") else "")
        + f'><textarea aria-label="Texte de la photo" rows="3">{html.escape(caption(a, skip))}</textarea>'
        f'<button type="button" class="go">Partager</button><span class="state" role="status"></span></article>'
        # Recadrée ou pivotée dans Immich : sans ?edited, il rend la version d'avant.
        for a in assets for query in ["?edited" if a.get("isEdited") else ""])
    return (f'<h1>Gazette</h1><p>Corrige le texte, puis partage vers Famileo. Le texte est copié : colle-le si l’appli ne le reprend pas.</p>'
            f'<nav aria-label="Période">{links}</nav>{cards or "<p>Aucune photo sur cette période.</p>"}<script src="/gazette.js"></script>')


def failure(service, error):
    """Titre et conseil : une clé refusée ne se règle pas en réessayant."""
    if getattr(error, "code", None) in (401, 403):
        return (f"<h1>{service} : clé refusée</h1><p>La clé d'API est fausse, supprimée, ou il lui manque un droit. "
                "Réessayer n'y changera rien : refais la clé avec les droits demandés.</p>")
    return f"<h1>{service} ne répond pas</h1><p>Réessaie dans quelques minutes.</p>"


def make_handler(immich, user, skip, trek=None, public_url=""):
    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass  # ni identifiant de photo ni adresse dans les journaux

        def reply(self, status, body, ctype="text/html; charset=utf-8", cache="no-store"):
            if ctype.startswith("text/html"):
                body = ('<!doctype html><html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width">'
                        f'<title>Gazette</title><style>{STYLE}</style></head><body>{body}</body></html>')
            data = body if isinstance(body, bytes) else body.encode()
            self.send_response(status)
            for name, value in (("Content-Type", ctype), ("Content-Length", str(len(data))), ("Cache-Control", cache),
                                ("X-Content-Type-Options", "nosniff"), ("Referrer-Policy", "no-referrer"),
                                ("Content-Security-Policy", "default-src 'none'; img-src 'self'; script-src 'self'; connect-src 'self'; style-src 'unsafe-inline'; form-action 'self'; base-uri 'none'; frame-ancestors 'none'")):
                self.send_header(name, value)
            # Image abandonnée par le téléphone (page quittée) : rien à signaler.
            with contextlib.suppress(ConnectionError):
                self.end_headers()
                self.wfile.write(data)

        def trips(self):
            return past_trips(trek.get("")["trips"], datetime.date.today())

        def show_trip(self, number):
            # Par la liste : un voyage à venir ou inconnu n'a pas de page.
            trip = next((t for t in self.trips() if t["id"] == number), None)
            if not trip:
                return self.reply(404, "<h1>Voyage introuvable</h1>")
            points = trip_points(trek.get(f"/{number}?include=places,accommodations"))
            groups = sort_by_place(immich.between(trip["start_date"], trip["end_date"]), points)
            album = immich.album_named(trip["title"])
            self.reply(200, trip_page(trip, groups, bool(points), f"{public_url}/albums/{album['id']}" if album else ""))

        def do_POST(self):
            # Sec-Fetch-Site : posé par le navigateur, un autre site ne peut pas créer d'album à la place de la personne.
            if self.headers.get("Remote-User") != user or self.headers.get("Sec-Fetch-Site") != "same-origin":
                return self.reply(403, "<h1>Page réservée</h1>")
            size = self.headers.get("Content-Length", "")
            if not trek or not TRIP.fullmatch(self.path):
                return self.reply(404, "<h1>Introuvable</h1>")
            if not size.isdecimal() or int(size) > MAX_FORM:
                return self.reply(413, "<h1>Demande trop longue</h1>")
            form = urllib.parse.parse_qs(self.rfile.read(int(size)).decode("utf-8", "replace"))
            name = form.get("nom", [""])[0].strip()[:200]
            ids = list(dict.fromkeys(i for i in form.get("id", []) if re.fullmatch(UUID, i)))
            if not name or not ids:
                return self.reply(400, "<h1>Rien à créer</h1><p>Il faut un nom et au moins une photo cochée.</p>")
            try:
                album = immich.create_album(name, ids)
            except (OSError, ValueError, KeyError) as error:
                print(f"Album : {type(error).__name__} {getattr(error, 'code', '')}", flush=True)
                return self.reply(502, "<h1>Album non créé</h1><p>Vérifie dans Immich avant de recommencer.</p>" + failure("Immich", error).replace("h1>", "h2>"))
            count = f"{len(ids)} photo{'s' if len(ids) > 1 else ''}"
            self.reply(200, f'<h1>Album créé</h1><p>« {html.escape(name)} », {count}.</p>'
                            f'<nav><a href="{html.escape(public_url)}/albums/{html.escape(album)}">Ouvrir dans Immich</a><a href="/voyages">Voyages</a></nav>')

        def do_GET(self):
            url = urllib.parse.urlsplit(self.path)
            if url.path == "/healthz":
                return self.reply(200, "ok", "text/plain")
            if self.headers.get("Remote-User") != user:
                return self.reply(403, "<h1>Page réservée</h1><p>Cette page montre une photothèque personnelle.</p>")
            if url.path == "/gazette.js":
                return self.reply(200, SCRIPT, "text/javascript; charset=utf-8")
            if url.path == "/voyages.js":
                return self.reply(200, TRIP_SCRIPT, "text/javascript; charset=utf-8")
            photo, trip = PHOTO.fullmatch(url.path), trek and TRIP.fullmatch(url.path)
            if not photo and not trip and url.path != "/" and not (trek and url.path == "/voyages"):
                return self.reply(404, "<h1>Introuvable</h1>")
            try:
                if trip:
                    return self.show_trip(int(trip[1]))
                if url.path == "/voyages":
                    return self.reply(200, trips_page(self.trips()))
                if photo:
                    edited = "&edited=true" * (url.query == "edited")
                    with immich.open(f"/assets/{photo[1]}/thumbnail?size={photo[2]}{edited}") as answer:
                        ctype, data = answer.headers.get_content_type(), answer.read(MAX_BYTES + 1)
                    if not ctype.startswith("image/") or ctype == "image/svg+xml" or len(data) > MAX_BYTES:
                        return self.reply(502, "<h1>Photo illisible</h1>")
                    return self.reply(200, data, ctype, "private, max-age=86400")
                asked = urllib.parse.parse_qs(url.query).get("jours", [""])[0]
                days = int(asked) if asked in map(str, DAYS) else DAYS[0]
                self.reply(200, page(pick(immich.recent(days), skip), days, skip, bool(trek)))
            except (OSError, ValueError, KeyError) as error:  # URLError est un OSError
                service = "TREK ou Immich" if url.path.startswith("/voyage") else "Immich"
                print(f"{service} : {type(error).__name__} {getattr(error, 'code', '')}", flush=True)
                self.reply(502, failure(service, error))

    return Handler


def notify(env, title, message, path, tag):
    body = {"topic": env["NTFY_TOPIC"], "title": title, "click": env["GAZETTE_URL"] + path, "tags": [tag], "message": message}
    urllib.request.urlopen(urllib.request.Request(env["NTFY_URL"], json.dumps(body).encode(), {
        "Authorization": f"Bearer {env['NTFY_TOKEN']}", "Content-Type": "application/json"}), timeout=30).close()


def remind_photos(immich, skip, env):
    count = len(pick(immich.recent(DAYS[0]), skip))
    if count:
        notify(env, "Gazette", f"{count} photo{'s' if count > 1 else ''} de la semaine à choisir pour Famileo.", "", "newspaper")


def remind_trips(trek, env, today):
    # shortcut: rien n'est mémorisé, un conteneur arrêté à cette heure-là saute le rappel ; la page liste toujours le voyage.
    yesterday = (today - datetime.timedelta(days=1)).isoformat()
    for trip in past_trips(trek.get("")["trips"], today):
        if trip["end_date"] == yesterday:
            notify(env, "Album de voyage", f"« {trip['title']} » est terminé : choisis les photos de son album.", f"/voyage/{trip['id']}", "luggage")


def remind(immich, skip, env, trek):
    hour = int(env.get("GAZETTE_REMINDER_HOUR", "18"))
    while True:
        target = next_reminder(datetime.datetime.now(), hour, daily=bool(trek))
        # Heure murale relue chaque minute : une attente d'un bloc raterait le changement d'heure.
        while datetime.datetime.now() < target:
            time.sleep(60)
        jobs = [lambda: remind_photos(immich, skip, env)] if target.weekday() == 6 else []
        jobs += [lambda: remind_trips(trek, env, target.date())] if trek else []
        for job in jobs:
            try:
                job()
            except Exception as error:  # un fil mort (IncompleteRead, réponse inattendue) ne rappellerait plus jamais
                print(f"Rappel non envoyé : {type(error).__name__} {getattr(error, 'code', '')}", flush=True)


def main():
    env = os.environ
    immich = Immich(env["IMMICH_URL"], env["IMMICH_API_KEY"])
    skip = frozenset(n.strip().lower() for n in env.get("GAZETTE_SKIP_NAMES", "").split(",") if n.strip())
    trek = Trek(env["TREK_URL"], env["TREK_API_KEY"], env.get("TREK_ACCESS_TOKEN_ID", ""),
                env.get("TREK_ACCESS_TOKEN", "")) if env.get("TREK_API_KEY") else None
    if env.get("NTFY_TOKEN"):
        threading.Thread(target=remind, args=(immich, skip, env, trek), daemon=True).start()
    # Le TLS est celui de Pangolin.
    http.server.ThreadingHTTPServer(("", int(env.get("GAZETTE_PORT", "8080"))), make_handler(immich, env["GAZETTE_USER"], skip, trek, env.get("IMMICH_PUBLIC_URL", ""))).serve_forever()  # NOSONAR


if __name__ == "__main__":
    main()
