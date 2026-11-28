#!/usr/bin/env python3
"""Sert, filtrés, les agendas iCal que lit le widget calendar de Homepage.

Le widget affiche chaque tâche (VTODO) comme un événement daté de
l'instant présent : l'agenda partagé Top nous en a des dizaines, qui
cachent les vrais événements. Ce serveur récupère chaque agenda en amont
(l'URL de partage, secrète, ne quitte pas son environnement), en retire les
composants VTODO et VJOURNAL, et rend le reste tel quel (en-têtes du
VCALENDAR, VTIMEZONE, VEVENT, lignes repliées et fins de ligne d'origine).

Configuration, par variables d'environnement :
- ICAL_FEED_<NOM>=https://… : un agenda, servi en /<nom>.ics, <nom> en
  minuscules, « _ » devenu « - » (ICAL_FEED_TOP_NOUS -> /top-nous.ics) ;
- ICAL_FILTER_PORT (8080), ICAL_FILTER_CACHE_SECONDS (300).

/healthz répond 200 sans toucher aux agendas. Sans dépendance hors de la
bibliothèque standard.

`ical_filter.py --filter < agenda.ics` filtre l'entrée standard (tests).
"""

import http.client
import os
import re
import sys
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

TEXT = "text/plain; charset=utf-8"
DROPPED = {b"VTODO", b"VJOURNAL"}
FEED_PREFIX = "ICAL_FEED_"
# Une ligne physique et sa fin de ligne, comme bytes.splitlines(keepends=True).
LINE = re.compile(rb"[^\r\n]*(?:\r\n|\r|\n)|[^\r\n]+")
# Plafond d'un agenda en amont (un agenda réel pèse quelques dizaines de
# Kio) : au-delà, refus plutôt qu'un conteneur à
# 64 Mio poussé au bout de sa mémoire.
MAX_BYTES = 2 * 1024 * 1024
FETCH_TIMEOUT = 20


def _logical_lines(data: bytes):
    """(début, fin, contenu déplié) de chaque ligne logique de data.

    Une ligne logique : une ligne et ses continuations, qui commencent par
    une espace ou une tabulation. Fins de ligne de bytes.splitlines (CRLF,
    LF, CR). Parcours paresseux : pas de liste de toutes les lignes en mémoire.
    """
    start = end = None
    parts = []
    for match in LINE.finditer(data):
        line = match.group()
        if start is not None and line[:1] in (b" ", b"\t"):
            parts.append(line.rstrip(b"\r\n"))
            end = match.end()
            continue
        if start is not None:
            yield start, end, b"".join(parts)
        start, end, parts = match.start(), match.end(), [line.rstrip(b"\r\n")]
    if start is not None:
        yield start, end, b"".join(parts)


def filter_calendar(data: bytes) -> bytes:
    """Retire de data les composants VTODO et VJOURNAL (et ce qu'ils contiennent).

    Lit les lignes logiques sans les déplier dans le résultat : ce qui reste
    est recopié octet pour octet, par tranches de data (pas ligne à ligne :
    un agenda au plafond MAX_BYTES tient dans les 64 Mio du conteneur).
    """
    view = memoryview(data)
    kept = []
    depth = 0  # imbrication dans le composant retiré (VALARM d'un VTODO…)
    keep_from = 0  # début de la tranche gardée en cours
    for start, end, logical in _logical_lines(data):
        name, _, value = logical.partition(b":")
        name = name.strip().upper()
        if depth:
            if name == b"BEGIN":
                depth += 1
            elif name == b"END":
                depth -= 1
                if not depth:
                    keep_from = end
        elif name == b"BEGIN" and value.strip().upper() in DROPPED:
            kept.append(view[keep_from:start])
            depth = 1
    if not depth:
        kept.append(view[keep_from:])
    return b"".join(kept)


def feeds_from_env(environ) -> dict:
    """{slug: url} des variables ICAL_FEED_<NOM> non vides."""
    feeds = {}
    for key, url in environ.items():
        if key.startswith(FEED_PREFIX) and url:
            slug = key[len(FEED_PREFIX):].lower().replace("_", "-")
            feeds[slug] = url
    return feeds


class FeedError(Exception):
    """Agenda en amont injoignable ou invalide ; le message ne cite pas l'URL."""


def fetch(url: str) -> bytes:
    if not url.startswith("https://"):
        raise FeedError("URL en amont pas en https")
    request = urllib.request.Request(url, headers={"User-Agent": "homepage-ical-filter"})
    try:
        with urllib.request.urlopen(request, timeout=FETCH_TIMEOUT) as response:  # noqa: S310 (https vérifié)
            # urllib suit une redirection vers http:// : refusée aussi.
            if not response.url.startswith("https://"):
                raise FeedError("redirection hors de https")
            data = response.read(MAX_BYTES + 1)
    except urllib.error.HTTPError as err:
        raise FeedError(f"HTTP {err.code}") from None
    except (OSError, http.client.HTTPException, ValueError) as err:
        # OSError couvre URLError. HTTPException : réponse tronquée (IncompleteRead), en-têtes invalides ;
        # ValueError : URL mal formée. Sans elles, ni copie périmée ni 502.
        raise FeedError(type(err).__name__) from None
    if len(data) > MAX_BYTES:
        raise FeedError("agenda trop gros")
    if not data.lstrip(b"\xef\xbb\xbf \t\r\n").upper().startswith(b"BEGIN:VCALENDAR"):
        # Une page HTML (partage retiré, page de connexion) n'est pas un agenda.
        raise FeedError("réponse sans BEGIN:VCALENDAR")
    return filter_calendar(data)


class Cache:
    """Un agenda filtré par slug, gardé ttl secondes ; périmé, servi si l'amont tombe."""

    def __init__(self, feeds: dict, ttl: float, fetcher=fetch, clock=time.monotonic):
        self.feeds = feeds
        self.ttl = ttl
        self.fetcher = fetcher
        self.clock = clock
        self.entries = {}
        # Un verrou par agenda : un seul téléchargement à la fois de chacun,
        # sans qu'un amont lent (FETCH_TIMEOUT) bloque la copie de l'autre.
        self.locks = {slug: threading.Lock() for slug in feeds}

    def get(self, slug: str) -> bytes:
        with self.locks[slug]:
            entry = self.entries.get(slug)
            now = self.clock()
            if entry and now - entry[0] < self.ttl:
                return entry[1]
            try:
                body = self.fetcher(self.feeds[slug])
            except FeedError as err:
                if entry:
                    log(f"{slug} : {err}, copie de {int(now - entry[0])} s servie")
                    return entry[1]
                raise
            self.entries[slug] = (now, body)
            return body


def log(message: str) -> None:
    print(message, file=sys.stderr, flush=True)


def make_handler(cache: Cache):
    class Handler(BaseHTTPRequestHandler):
        server_version = "ical-filter"
        sys_version = ""

        def do_GET(self):  # noqa: N802 (nom imposé par http.server)
            path = self.path.split("?", 1)[0]
            if path == "/healthz":
                self.reply(200, b"ok\n", TEXT)
                return
            slug = path[1:].removesuffix(".ics") if path.endswith(".ics") else None
            if slug not in cache.feeds:
                self.reply(404, b"agenda inconnu\n", TEXT)
                return
            try:
                body = cache.get(slug)
            except FeedError as err:
                log(f"{slug} : {err}")
                self.reply(502, b"agenda en amont indisponible\n", TEXT)
                return
            self.reply(200, body, "text/calendar; charset=utf-8")

        def reply(self, status: int, body: bytes, content_type: str) -> None:
            self.send_response(status)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, format, *args):  # noqa: A002 (signature de http.server)
            # Le chemin seul (un slug), jamais l'URL en amont.
            log(f"{self.address_string()} {format % args}")

    return Handler


# 0 ou serve_forever, un échec lève une exception.
def main() -> int:  # NOSONAR
    if sys.argv[1:] == ["--filter"]:
        sys.stdout.buffer.write(filter_calendar(sys.stdin.buffer.read()))
        return 0
    feeds = feeds_from_env(os.environ)
    port = int(os.environ.get("ICAL_FILTER_PORT", "8080"))
    ttl = float(os.environ.get("ICAL_FILTER_CACHE_SECONDS", "300"))
    cache = Cache(feeds, ttl)
    server = ThreadingHTTPServer(("", port), make_handler(cache))
    log(f"ical-filter : {', '.join(sorted(feeds)) or 'aucun agenda'} sur le port {port}")
    # HTTP sur le réseau privé du projet (Homepage seul, aucun port publié).
    server.serve_forever()  # NOSONAR
    return 0


if __name__ == "__main__":
    sys.exit(main())
