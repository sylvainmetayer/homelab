#!/usr/bin/env python3
"""Résume, en JSON pour le widget customapi de Homepage, l'état des sondes d'Uptime Kuma.

Uptime Kuma n'offre que deux lectures sans session : ses pages de statut,
publiques par nature (pas de page pour les sauvegardes, par décision), et
/metrics, au format Prometheus, derrière une clé d'API qui n'ouvre rien
d'autre. Homepage ne lit pas ce format : ce serveur interroge /metrics (la
clé ne quitte pas son environnement), garde la jauge monitor_status
(1 en ligne, 0 en panne, 2 en attente, 3 en maintenance) avec le nom et le
type de chaque sonde, ses temps de réponse et l'étiquette managedby, et sert :

- /down.json : {"items": [{"name", "status"}], "down", "monitors"}, les
  sondes en panne (ni les dossiers, type group, qui doublent leurs sondes,
  ni les sondes en pause, absentes de /metrics) ; aucune, un seul élément
  « Toutes les sondes » ;
- /backups.json : {"items": [{"name", "status"}], "late"}, une ligne par
  sonde push dont le nom commence par le préfixe des sauvegardes
  (« Backup ») : « OK » tant que la sauvegarde a poussé dans sa fenêtre,
  les autres en premier ;
- /maintenance.json : {"items": [{"name", "status"}], "failing"}, les sondes
  nommées dans KUMA_MAINTENANCE_MONITORS (liste JSON de noms exacts :
  vérificateurs apt, quota de la Storage Box, tests de restauration,
  rotation des secrets), celles qui ne sont pas « OK » d'abord, puis dans
  l'ordre de la liste ; une sonde absente de /metrics (renommée, supprimée
  ou en pause) est « Absente » ;
- /etat.json : le tout en une réponse pour l'outil « Ton homelab » du chat
  (rôle openwebui), avec les sondes les plus lentes et, par Homepage, les
  machines de Beszel. Le nom d'une sonde sans l'étiquette managedby (créée à
  la main dans l'interface) n'en sort pas : elle est seulement comptée.

Configuration, par variables d'environnement : KUMA_METRICS_URL (https://…
/metrics), KUMA_API_KEY, KUMA_SUMMARY_PORT (8080),
KUMA_SUMMARY_CACHE_SECONDS (60), KUMA_BACKUP_PREFIX (« Backup »),
KUMA_MAINTENANCE_MONITORS ([]), HOMEPAGE_URL (http://homepage:3000) et
HOMEPAGE_HOST_CARD (« groupe/nom » d'une carte Beszel ; vide, pas de machines).

/healthz répond 200 sans toucher à Uptime Kuma. Sans dépendance hors de la
bibliothèque standard.

`kuma_summary.py --parse < metrics.txt` imprime les trois résumés (tests).
"""

import base64
import http.client
import json
import os
import re
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

# Plafond de /metrics (quelques centaines de Kio pour une centaine de
# sondes) : au-delà, refus plutôt qu'un conteneur à 64 Mio poussé au bout.
MAX_BYTES = 8 * 1024 * 1024
FETCH_TIMEOUT = 20

STATUS_DOWN, STATUS_UP, STATUS_PENDING, STATUS_MAINTENANCE = 0, 1, 2, 3
BACKUP_LABELS = {
    STATUS_UP: "OK",
    STATUS_DOWN: "En retard",
    STATUS_PENDING: "En attente",
    STATUS_MAINTENANCE: "Maintenance",
}

SAMPLE = re.compile(r"^monitor_status\{(?P<labels>.*)\}\s+(?P<value>\S+)(?:\s+\d+)?$")
TIME = re.compile(r"^monitor_response_time(?P<average>_seconds)?\{(?P<labels>.*)\}\s+(?P<value>\S+)$")
LABEL = re.compile(r'(?P<name>[A-Za-z_]\w*)="(?P<value>(?:[^"\\]|\\.)*)"\s*,?\s*')
ESCAPES = {"\\\\": "\\", '\\"': '"', "\\n": "\n"}


def _unescape(value: str) -> str:
    return re.sub(r"\\[\\\"n]", lambda match: ESCAPES[match.group()], value)


def parse_labels(text: str) -> dict:
    """Étiquettes d'un échantillon Prometheus ; ValueError si mal formées."""
    labels = {}
    position = 0
    while position < len(text):
        match = LABEL.match(text, position)
        if not match:
            raise ValueError("étiquettes mal formées")
        labels[match.group("name")] = _unescape(match.group("value"))
        position = match.end()
    return labels


def parse_monitors(text: str) -> list:
    """[{name, type, status, managed, ms, usual_ms}] des jauges de text ; les lignes illisibles sont ignorées."""
    monitors = []
    times = parse_times(text)
    for line in text.splitlines():
        match = SAMPLE.match(line.strip())
        if not match:
            continue
        try:
            labels = parse_labels(match.group("labels"))
            status = int(float(match.group("value")))
        except (ValueError, OverflowError):  # NaN, +Inf
            continue
        name = labels.get("monitor_name", "")
        if name:
            monitors.append({"name": name, "type": labels.get("monitor_type", ""), "status": status,
                             "managed": labels.get("managedby", "") not in ("", "null"),
                             **times.get(labels.get("monitor_id"), {})})
    return monitors


def parse_times(text: str) -> dict:
    """{monitor_id: {ms, usual_ms}} : la dernière réponse et la moyenne sur 30 jours."""
    times = {}
    for line in text.splitlines():
        match = TIME.match(line.strip())
        if not match:
            continue
        try:
            labels = parse_labels(match.group("labels"))
            value = float(match.group("value"))
            if match.group("average"):
                if labels.get("window") != "30d":
                    continue
                key, value = "usual_ms", round(value * 1000)
            else:
                key, value = "ms", round(value)
        except (ValueError, OverflowError):
            continue
        if value > 0:
            times.setdefault(labels.get("monitor_id"), {})[key] = value
    return times


def summarize_down(monitors: list) -> dict:
    probes = [monitor for monitor in monitors if monitor["type"] != "group"]
    down = sorted((monitor["name"] for monitor in probes if monitor["status"] == STATUS_DOWN), key=str.casefold)
    items = [{"name": name, "status": "En panne"} for name in down]
    if not items:
        items = [{"name": "Toutes les sondes", "status": f"en ligne ({len(probes)})"}]
    return {"items": items, "down": len(down), "monitors": len(probes)}


def summarize_backups(monitors: list, prefix: str) -> dict:
    backups = []
    for monitor in monitors:
        if monitor["type"] == "push" and monitor["name"].startswith(prefix):
            name = monitor["name"][len(prefix):].strip() or monitor["name"]
            # Les sauvegardes qui ne sont pas « OK » d'abord, puis par nom.
            backups.append((monitor["status"] == STATUS_UP, name.casefold(), name, monitor["status"]))
    items = [
        {"name": name, "status": BACKUP_LABELS.get(status, "Inconnu")}
        for _, _, name, status in sorted(backups)
    ]
    return {"items": items, "late": sum(1 for ok, *_ in backups if not ok)}


MAINTENANCE_LABELS = {
    STATUS_UP: "OK",
    STATUS_DOWN: "En défaut",
    STATUS_PENDING: "En attente",
    STATUS_MAINTENANCE: "Maintenance",
}


def summarize_maintenance(monitors: list, names: list) -> dict:
    status = {monitor["name"]: monitor["status"] for monitor in monitors}
    rows = []
    for position, name in enumerate(names):
        label = MAINTENANCE_LABELS.get(status[name], "Inconnu") if name in status else "Absente"
        rows.append((label != "OK", position, name, label))
    # Les sondes qui ne sont pas « OK » d'abord (True trie après False).
    rows.sort(key=lambda row: (not row[0], row[1]))
    return {
        "items": [{"name": name, "status": label} for _, _, name, label in rows],
        "failing": sum(1 for failing, *_ in rows if failing),
    }


def summarize_state(monitors: list, prefix: str, maintenance: list, hosts: list | None) -> dict:
    """Tout l'état en une réponse, pour un modèle en ligne : aucun nom de sonde créée à la main."""
    probes = [monitor for monitor in monitors if monitor["type"] != "group"]
    known = [monitor for monitor in probes if monitor.get("managed")]
    others = [monitor for monitor in probes if not monitor.get("managed")]
    backups = summarize_backups(known, prefix)["items"]
    slowest = sorted((monitor for monitor in known if monitor.get("ms")), key=lambda m: -m["ms"])[:5]
    return {
        "sondes": {
            "en_ligne": sum(m["status"] == STATUS_UP for m in known),
            "en_panne": sorted(m["name"] for m in known if m["status"] == STATUS_DOWN),
            "en_attente": sorted(m["name"] for m in known if m["status"] == STATUS_PENDING),
            "en_maintenance": sorted(m["name"] for m in known if m["status"] == STATUS_MAINTENANCE),
            "autres_sans_nom": {"total": len(others), "en_panne": sum(m["status"] == STATUS_DOWN for m in others)},
        },
        "sauvegardes": {
            "vues": len(backups),
            "a_regarder": [item for item in backups if item["status"] != "OK"],
        },
        "controles_a_regarder": [
            item for item in summarize_maintenance(known, maintenance)["items"] if item["status"] != "OK"
        ],
        "reponses_les_plus_lentes": [
            {"nom": m["name"], "ms": m["ms"], "habituel_ms": m.get("usual_ms")} for m in slowest
        ],
        "machines": hosts if hosts is not None else "illisibles pour le moment",
        "a_savoir": "Uptime Kuma oublie ses sondes poussées (sauvegardes, contrôles) quand il redémarre : "
                    "chacune revient à son prochain signal, souvent la nuit suivante. Peu de sauvegardes vues, ou "
                    "un contrôle « Absente », ne veut donc pas dire qu'elles ont échoué.",
    }


def summarize_hosts(reply: dict) -> list:
    """Les machines de Beszel : rien de leur adresse ni de leurs comptes."""
    hosts = []
    for item in reply["items"]:
        # Éteinte, Beszel garde ses dernières mesures : ne pas les donner pour actuelles.
        info = (item.get("info") or {}) if item.get("status") == "up" else {}
        hosts.append({
            "nom": item["name"],
            "etat": {"up": "allumée", "down": "injoignable", "paused": "en pause"}.get(item.get("status"), "inconnu"),
            "processeur_pct": info.get("cpu"),
            "memoire_pct": info.get("mp"),
            "disque_pct": info.get("dp"),
            "charge_1_5_15_min": info.get("la"),
            "allumee_depuis_jours": round(info["u"] / 86400, 1) if "u" in info else None,
        })
    return sorted(hosts, key=lambda host: host["nom"])


def fetch_hosts(url: str, card: str) -> list | None:
    """Par la carte Beszel de Homepage, qui garde le mot de passe ; None si elle ne répond pas."""
    group, _, service = card.partition("/")
    if not service:
        return None
    query = urllib.parse.urlencode({"group": group, "service": service, "index": 0, "endpoint": "systems"})
    try:
        # http:// : le réseau privé du projet, sans secret dans la demande.
        with _OPENER.open(f"{url}/api/services/proxy?{query}", timeout=10) as response:  # noqa: S310
            return summarize_hosts(json.loads(response.read(MAX_BYTES)))
    except (OSError, http.client.HTTPException, ValueError, KeyError, TypeError, AttributeError) as err:
        log(f"machines : {type(err).__name__}")
        return None


def parse_names(value: str) -> list:
    """Liste JSON de noms ; illisible ou d'un autre type, liste vide."""
    try:
        names = json.loads(value or "[]")
    except ValueError:
        return []
    return [name for name in names if isinstance(name, str)] if isinstance(names, list) else []


class FetchError(Exception):
    """/metrics injoignable ou refusé ; le message ne cite ni l'URL ni la clé."""


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    """urllib renverrait l'en-tête Authorization (la clé) à la cible d'une
    redirection, http:// ou autre hôte compris : aucune n'est suivie (HTTP 3xx)."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


_OPENER = urllib.request.build_opener(_NoRedirect)


def fetch(url: str, key: str) -> str:
    if not url.startswith("https://"):
        raise FetchError("URL d'Uptime Kuma pas en https")
    # Basic : Uptime Kuma lit la clé dans le mot de passe, ignore l'utilisateur.
    token = base64.b64encode(f"homepage:{key}".encode()).decode()
    request = urllib.request.Request(
        url, headers={"User-Agent": "homepage-kuma-summary", "Authorization": f"Basic {token}"}
    )
    try:
        # https vérifié plus haut, aucune redirection suivie (_NoRedirect).
        with _OPENER.open(request, timeout=FETCH_TIMEOUT) as response:  # noqa: S310
            data = response.read(MAX_BYTES + 1)
    except urllib.error.HTTPError as err:
        raise FetchError(f"HTTP {err.code}") from None
    # URLError dérive d'OSError.
    except (OSError, http.client.HTTPException, ValueError) as err:
        raise FetchError(type(err).__name__) from None
    if len(data) > MAX_BYTES:
        raise FetchError("réponse trop grosse")
    text = data.decode("utf-8", errors="replace")
    if "monitor_status" not in text:
        # Une page de connexion ou d'erreur n'est pas /metrics.
        raise FetchError("réponse sans monitor_status")
    return text


class Cache:
    """Les sondes lues, gardées ttl secondes ; périmées, servies si Uptime Kuma tombe."""

    def __init__(self, url: str, key: str, ttl: float, fetcher=fetch, clock=time.monotonic):
        self.url = url
        self.key = key
        self.ttl = ttl
        self.fetcher = fetcher
        self.clock = clock
        self.entry = None
        self.lock = threading.Lock()

    def monitors(self) -> list:
        with self.lock:
            now = self.clock()
            if self.entry and now - self.entry[0] < self.ttl:
                return self.entry[1]
            try:
                monitors = parse_monitors(self.fetcher(self.url, self.key))
                if not monitors:
                    # Rien de lisible : une erreur, pas « toutes en ligne (0) ».
                    raise FetchError("aucune sonde lue")
            except FetchError as err:
                if self.entry:
                    log(f"/metrics : {err}, copie de {int(now - self.entry[0])} s servie")
                    return self.entry[1]
                raise
            self.entry = (now, monitors)
            return monitors


def log(message: str) -> None:
    print(message, file=sys.stderr, flush=True)


def make_handler(cache: Cache, prefix: str, maintenance: list | None = None, hosts=lambda: None):
    routes = {
        "/down.json": summarize_down,
        "/backups.json": lambda monitors: summarize_backups(monitors, prefix),
        "/maintenance.json": lambda monitors: summarize_maintenance(monitors, maintenance or []),
        "/etat.json": lambda monitors: {
            **summarize_state(monitors, prefix, maintenance or [], hosts()),
            # Uptime Kuma en panne, le cache sert sa copie sans limite d'âge.
            "releve_il_y_a_s": int(cache.clock() - cache.entry[0]),
        },
    }

    class Handler(BaseHTTPRequestHandler):
        server_version = "kuma-summary"
        sys_version = ""

        def do_GET(self):  # noqa: N802 (nom imposé par http.server)
            path = self.path.split("?", 1)[0]
            if path == "/healthz":
                self.reply(200, b"ok\n", "text/plain; charset=utf-8")
                return
            summarize = routes.get(path)
            if summarize is None:
                self.reply(404, b"inconnu\n", "text/plain; charset=utf-8")
                return
            try:
                monitors = cache.monitors()
            except FetchError as err:
                log(f"/metrics : {err}")
                self.reply(502, b'{"error": "Uptime Kuma indisponible"}\n', "application/json")
                return
            body = json.dumps(summarize(monitors), ensure_ascii=False).encode()
            self.reply(200, body, "application/json; charset=utf-8")

        def reply(self, status: int, body: bytes, content_type: str) -> None:
            self.send_response(status)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, format, *args):  # noqa: A002 (signature de http.server)
            log(f"{self.address_string()} {format % args}")

    return Handler


def main() -> None:
    prefix = os.environ.get("KUMA_BACKUP_PREFIX", "Backup ")
    maintenance = parse_names(os.environ.get("KUMA_MAINTENANCE_MONITORS", ""))
    if sys.argv[1:] == ["--parse"]:
        monitors = parse_monitors(sys.stdin.read())
        print(json.dumps({"down": summarize_down(monitors), "backups": summarize_backups(monitors, prefix),
                          "maintenance": summarize_maintenance(monitors, maintenance)},
                         ensure_ascii=False, indent=2))
        return
    url = os.environ.get("KUMA_METRICS_URL", "")
    key = os.environ.get("KUMA_API_KEY", "")
    port = int(os.environ.get("KUMA_SUMMARY_PORT", "8080"))
    ttl = float(os.environ.get("KUMA_SUMMARY_CACHE_SECONDS", "60"))
    cache = Cache(url, key, ttl)
    homepage = os.environ.get("HOMEPAGE_URL", "http://homepage:3000")  # NOSONAR
    card = os.environ.get("HOMEPAGE_HOST_CARD", "")
    handler = make_handler(cache, prefix, maintenance, lambda: fetch_hosts(homepage, card))
    server = ThreadingHTTPServer(("", port), handler)
    log(f"kuma-summary sur le port {port}")
    # HTTP sans TLS : réseaux privés de l'hôte, sans port publié.
    server.serve_forever()  # NOSONAR


if __name__ == "__main__":
    main()
