#!/usr/bin/env python3
"""Page de la maison : l'état des applis du foyer en mots simples, des fiches
« Que faire si… » et un formulaire qui prévient Sylvain par ntfy.

Une page, rendue côté serveur, sans bibliothèque hors de la bibliothèque
standard. L'état vient d'Uptime Kuma (/metrics, par kuma_summary.py du rôle
homepage, copié à côté) : un fil lit /metrics chaque minute et retient l'heure
du premier passage en panne de chaque appli (/metrics ne la donne pas), dans
un petit fichier d'état qui survit à un redémarrage. Uptime Kuma muet, ou
une appli absente de /metrics : la page dit « état inconnu », jamais « tout
marche ».

Routes : GET / (la page), GET /healthz, POST /prevenir (le formulaire, 303
vers /). Identité de l'auteur : l'en-tête Remote-User que badger (Pangolin)
pose après le SSO et qu'il efface s'il vient du client ; elle ne sert qu'à
signer le message et à limiter le débit, jamais à autoriser.

Configuration, par variables d'environnement : FOYER_SERVICES (liste JSON des
fenêtres, voir defaults du rôle), FOYER_ORIGIN (https://<domaine>, seule
origine acceptée en POST), FOYER_STATE (fichier d'état), FOYER_PORT,
FOYER_NTFY_URL et FOYER_NTFY_TOKEN (vides : formulaire indisponible),
KUMA_METRICS_URL et KUMA_API_KEY (vides : état inconnu).
"""

import html
import json
import os
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from collections import deque
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from zoneinfo import ZoneInfo

import kuma_summary as kuma

TZ = ZoneInfo("Europe/Paris")
POLL_SECONDS = 60
# Deux relevés manqués : le fil est mort ou bloqué, l'état n'est plus connu.
STALE_SECONDS = 3 * POLL_SECONDS
MAX_BODY = 4096
MAX_TEXT = 500
SUBJECTS = ("Quelque chose ne marche pas", "Demander un film ou une série", "Autre chose")
# Par personne, puis pour toute la maison : un message par minute suffit.
LIMIT_PER_USER, LIMIT_ALL, LIMIT_WINDOW = 5, 20, 600

UP, DOWN = "ok", "down"
UNKNOWN = "inconnu"


def log(message: str) -> None:
    print(message, file=sys.stderr, flush=True)


# --- État -------------------------------------------------------------------


class Etat:
    """Dernier relevé de /metrics et heure du premier passage en panne."""

    def __init__(self, services, url, key, path, fetcher=kuma.fetch, clock=time.time):
        self.services, self.url, self.key, self.path = services, url, key, path
        self.fetcher, self.clock = fetcher, clock
        self.lock = threading.Lock()
        self.checked = None  # heure du dernier relevé réussi
        self.status = {}  # moniteur -> UP ou DOWN ; absent : inconnu
        self.since = self._load()

    def _load(self) -> dict:
        try:
            with open(self.path, encoding="utf-8") as handle:
                data = json.load(handle)
            return {name: float(since) for name, since in data.items()}
        except (OSError, ValueError, AttributeError):
            return {}

    def _save(self) -> None:
        try:
            tmp = f"{self.path}.tmp"
            with open(tmp, "w", encoding="utf-8") as handle:
                json.dump(self.since, handle)
            os.replace(tmp, self.path)
        except OSError as err:
            log(f"état non écrit : {type(err).__name__}")

    def refresh(self) -> None:
        try:
            monitors = kuma.parse_monitors(self.fetcher(self.url, self.key))
            if not monitors:
                raise kuma.FetchError("aucune sonde lue")
        except kuma.FetchError as err:
            log(f"/metrics : {err}")
            with self.lock:
                self.checked = None
            return
        read = {monitor["name"]: monitor["status"] for monitor in monitors}
        now = self.clock()
        with self.lock:
            self.checked = now
            self.status = {}
            for service in self.services:
                name = service["moniteur"]
                value = read.get(name)
                if value is None:
                    continue  # absente : inconnue, l'heure de panne reste
                if value == kuma.STATUS_MAINTENANCE:
                    continue  # pas de maintenance dans ce dépôt : état inconnu plutôt que deviné
                self.status[name] = DOWN if value == kuma.STATUS_DOWN else UP
                if value == kuma.STATUS_DOWN:
                    self.since.setdefault(name, now)
                else:
                    self.since.pop(name, None)
            self._save()

    def snapshot(self) -> dict | None:
        """{moniteur: (état, depuis)} ; None si Uptime Kuma est muet."""
        with self.lock:
            if self.checked is None or self.clock() - self.checked > STALE_SECONDS:
                return None
            return {name: (state, self.since.get(name)) for name, state in self.status.items()}


def when(since: float, now: float) -> str:
    then, today = datetime.fromtimestamp(since, TZ), datetime.fromtimestamp(now, TZ)
    clock = f"{then.hour} h {then.minute:02d}"
    days = (today.date() - then.date()).days
    if days <= 0:
        return clock
    return f"hier à {clock}" if days == 1 else f"le {then:%d/%m} à {clock}"


def view(services: list, snapshot: dict | None, now: float) -> dict:
    """Titre, phrase et fenêtres [(service, classe css, texte)] de la page."""
    if snapshot is None:
        windows = [(s, "nc", "État inconnu") for s in services]
        return {
            "titre": "L'état des services est inconnu",
            "phrase": "Cette page n'arrive pas à le lire : elle ne dit donc ni oui ni non. "
            "Touchez une fenêtre pour essayer. Si ça dure, prévenez Sylvain, en bas.",
            "fenetres": windows,
        }
    states = [snapshot.get(s["moniteur"], (UNKNOWN, None)) for s in services]
    cut = [s for s in services if not s.get("dehors")]
    cut = bool(cut) and all(snapshot.get(s["moniteur"], (UNKNOWN,))[0] == DOWN for s in cut)
    down = [(s, since) for s, (state, since) in zip(services, states) if state == DOWN]
    if cut:
        # Tout ce qui est à la maison tombe ensemble : courant ou Internet.
        first = min(since for s, (_, since) in zip(services, states) if not s.get("dehors"))
        title = "La maison ne répond plus"
        phrase = f"Depuis {when(first, now)} : sans doute le courant ou Internet. Regardez les deux premières fiches, plus bas."
    elif down:
        phrase = "Sylvain est prévenu, vous n'avez rien à faire."
        if len(down) == 1:
            service, since = down[0]
            title = service.get("panne") or f"{service['nom']} est en panne"
            phrase = f"Depuis {when(since, now)}. {phrase}" + (f" {service['note']}" if service.get("note") else "")
        else:
            title = "Plusieurs services sont en panne"
            phrase = f"Les fenêtres éteintes ne marchent pas pour l'instant. {phrase}"
    elif any(state == UNKNOWN for state, _ in states):
        title, phrase = "L'état de certains services est inconnu", "Les fenêtres grises : leur état n'est pas lu."
    else:
        title = "Tout marche"
        phrase = "Une fenêtre allumée, c'est un service qui marche. Touchez-la pour l'ouvrir."
    windows = []
    for service, (state, since) in zip(services, states):
        if state == DOWN:
            label = "Coupé" if cut and not service.get("dehors") else "En panne"
            windows.append((service, "off", f"{label} depuis {when(since, now)}"))
        elif state == UNKNOWN:
            windows.append((service, "nc", "État inconnu"))
        else:
            windows.append((service, "", service["phrase"]))
    return {"titre": title, "phrase": phrase, "fenetres": windows}


# --- Formulaire -------------------------------------------------------------


class Limiter:
    """Au plus `maximum` envois par `window` secondes et par clé."""

    def __init__(self, maximum, window, clock=time.monotonic):
        self.maximum, self.window, self.clock = maximum, window, clock
        self.hits = {}
        self.lock = threading.Lock()

    def allow(self, key: str) -> bool:
        with self.lock:
            now = self.clock()
            if len(self.hits) > 200:  # clés rares : on repart de zéro plutôt que de grossir
                self.hits.clear()
            queue = self.hits.setdefault(key, deque())
            while queue and now - queue[0] > self.window:
                queue.popleft()
            if len(queue) >= self.maximum:
                return False
            queue.append(now)
            return True


def clean(text: str) -> str:
    """Le message sans caractères de contrôle (sauf les retours à la ligne), coupé à MAX_TEXT."""
    kept = "".join(c for c in text.replace("\r\n", "\n") if c == "\n" or c.isprintable())
    return kept.strip()[:MAX_TEXT]


def publish(url: str, token: str, title: str, message: str) -> bool:
    """Publie sur ntfy (JSON : le topic est dans le corps) ; le jeton ne part que vers ntfy."""
    body = json.dumps({"topic": "foyer", "title": title, "message": message, "tags": ["house"]}).encode()
    request = urllib.request.Request(
        url, data=body, headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"}
    )
    try:
        with urllib.request.urlopen(request, timeout=10):  # noqa: S310 (URL de la configuration)
            return True
    except (OSError, ValueError) as err:
        log(f"ntfy : {type(err).__name__}")
        return False


MESSAGES = {
    "ok": "C'est envoyé. Sylvain a reçu votre message.",
    "vide": "Le message est vide : écrivez ce qui ne va pas.",
    "limite": "Trop de messages d'un coup. Attendez dix minutes, ou appelez Sylvain.",
    "indisponible": "L'envoi n'a pas marché. Prévenez Sylvain autrement.",
}

# --- Page -------------------------------------------------------------------

STYLE = """
:root{color-scheme:light dark;--bg:light-dark(#fff,#1d1416);--ink:light-dark(#2a1518,#f6e9e4);--wall:light-dark(#b8432f,#6d2520);--roof:light-dark(#4a1c22,#2c1014);--sky:light-dark(#8fd3e8,#10242f);--lit:#ffd65c;--off:#2b1a1e;--nc:#5d4d50;--door:light-dark(#0e5a63,#0c4a52);--line:light-dark(#dccbc6,#4b3438)}
*{box-sizing:border-box;min-width:0}
body{margin:0;background:var(--bg);color:var(--ink);font:17px/1.55 "Atkinson Hyperlegible",Verdana,sans-serif;overflow-x:clip}
h1,h2,summary,button,.f b{font-family:Gabarito,"Trebuchet MS",sans-serif}
.in{max-width:1080px;margin:auto;padding-inline:16px}
.sky{background:var(--sky);padding-top:26px}
.sky svg{display:block;width:100%;height:clamp(56px,11vw,120px)}
.wall{background:var(--wall);color:#fff;padding-block:26px 0}
h1{font-size:clamp(32px,5.4vw,52px);line-height:1.05;margin:0 0 8px;text-wrap:balance}
.wall p{margin:0 0 22px;max-width:62ch}
.fs{list-style:none;margin:0;padding:0;display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:18px}
.f{display:flex;flex-direction:column;justify-content:flex-end;min-height:148px;padding:12px;border:7px solid #fff;border-bottom-width:14px;color:#2a1518;text-decoration:none;
 background:linear-gradient(#fff,#fff) 50% 0/5px 42px no-repeat,linear-gradient(#ffe9a3,var(--lit))}
.f b{font-size:22px;line-height:1.1}.f span{font-size:15px;line-height:1.3;margin-top:4px}
.f.off{color:#fff;background:linear-gradient(#fff,#fff) 50% 0/5px 42px no-repeat,var(--off)}
.f.nc{color:#fff;background:linear-gradient(#fff,#fff) 50% 0/5px 42px no-repeat,var(--nc)}
.f:hover b{text-decoration:underline}
.sol{height:22px;margin-top:28px;background:var(--roof)}
h2{font-size:32px;line-height:1.05;margin:0 0 16px}
.bas{padding-block:44px}
details{border-top:2px solid var(--line)}details:last-of-type{border-bottom:2px solid var(--line)}
summary{font-size:21px;font-weight:700;padding:13px 0;cursor:pointer}
details ol{margin:0 0 18px;padding-left:1.4em;max-width:66ch}li+li{margin-top:5px}.fs li+li{margin:0}
.jamais{margin:-6px 0 20px;max-width:66ch;font-weight:700}
.porte{background:var(--door);color:#fff;padding-block:44px}
form{display:grid;gap:14px;max-width:640px}
label{display:grid;gap:5px;font-weight:700}
select,textarea{font:16px/1.4 inherit;font-family:inherit;padding:11px;border:0;border-radius:6px;background:#fff;color:#2a1518;color-scheme:light;width:100%}
form button{justify-self:start;min-height:48px;padding:0 26px;border:0;border-radius:24px;background:var(--lit);color:#2a1518;font-size:18px;font-weight:700;cursor:pointer}
.msg{margin:0 0 14px;font-weight:700}
:focus-visible{outline:3px solid #fff;outline-offset:3px;box-shadow:0 0 0 7px #2a1518}
@media(max-width:760px){.fs{grid-template-columns:repeat(2,minmax(0,1fr));gap:12px}.f{min-height:128px;padding:9px}.f b{font-size:19px}}
"""

ROOF = (
    '<svg viewBox="0 0 1200 120" preserveAspectRatio="none" aria-hidden="true">'
    '<path d="M840 6h70v90h-70z" fill="var(--wall)"/><path d="M832 0h86v14h-86z" fill="var(--roof)"/>'
    '<path d="M0 120 130 34h940l130 86z" fill="var(--roof)"/>'
    '<path d="M0 120 130 34h940l12 8H140L22 120z" fill="#ffffff22"/></svg>'
)

FICHES = """
<details open><summary>Il n'y a plus d'Internet</summary><ol><li>Débranchez la prise de la box, comptez jusqu'à dix, rebranchez.</li><li>Attendez dix minutes.</li><li>Toujours rien : passez votre téléphone en 4G. Cette page marche encore, elle n'est pas hébergée à la maison.</li><li>Prévenez Sylvain avec le formulaire, en bas.</li></ol><p class="jamais">N'appuyez jamais sur le bouton « reset » de la box : il efface ses réglages.</p></details>
<details><summary>Le courant vient de revenir</summary><ol><li>Attendez vingt minutes. La box, le boîtier à disques et le petit serveur reviennent seuls en général.</li><li>Regardez le serveur principal. Il ne se rallume pas seul : s'il est éteint, appuyez une fois, brièvement, sur son bouton.</li><li>Attendez encore dix minutes, puis revenez voir les fenêtres de cette page.</li><li>Toujours rien : prévenez Sylvain avec le formulaire, en bas.</li></ol></details>
<details><summary>Un film ne démarre pas</summary><ol><li>Regardez la fenêtre « Films et séries » en haut. Si elle est éteinte, il n'y a rien à faire de votre côté.</li><li>Si elle est allumée, fermez l'application et rouvrez-la.</li><li>Essayez un autre film. Si celui-là marche, donnez le titre du premier dans le formulaire.</li></ol></details>
<details><summary>Je n'arrive plus à me connecter</summary><ol><li>Utilisez l'appareil où vous vous connectez d'habitude : votre clé d'accès y est enregistrée.</li><li>Téléphone perdu ou changé : demandez à Sylvain un code de connexion. Il ne sert qu'une fois.</li><li>Ne créez pas de nouveau compte.</li></ol></details>
<details><summary>Sylvain n'est pas là</summary><ol><li>Notez ce qui ne marche pas et depuis quelle heure. Prenez les voyants en photo.</li><li>Pour les photos seulement : débranchez le petit serveur, comptez jusqu'à dix, rebranchez. Pas entre 1 h et 5 h du matin.</li><li>Pour le reste, laissez tel quel : un service arrêté quelques jours abîme moins vos données qu'un geste de trop.</li></ol><p class="jamais">Ne débranchez pas le boîtier à disques ni le serveur principal, ne sortez jamais un disque et n'appuyez sur aucun bouton « reset ».</p></details>
"""

RELOAD = (
    "setTimeout(function r(){var t=document.getElementById('texte');"
    "if(t&&t.value)setTimeout(r,60000);else location.reload()},60000)"
)


def esc(text) -> str:
    return html.escape(str(text), quote=True)


def render(services: list, snapshot: dict | None, now: float, notice: str = "", can_send: bool = True) -> str:
    page = view(services, snapshot, now)
    windows = "".join(
        f'<li><a class="f {css}" href="{esc(service["url"])}"><b>{esc(service["nom"])}</b><span>{esc(text)}</span></a></li>'
        for service, css, text in page["fenetres"]
    )
    message = f'<p class="msg" role="status">{esc(MESSAGES[notice])}</p>' if notice in MESSAGES else ""
    if can_send:
        options = "".join(f"<option>{esc(subject)}</option>" for subject in SUBJECTS)
        form = (
            '<form method="post" action="/prevenir">'
            f'<label for="sujet">C\'est pour…<select id="sujet" name="sujet">{options}</select></label>'
            '<label for="texte">Votre message<textarea id="texte" name="texte" rows="4" required '
            f'maxlength="{MAX_TEXT}" placeholder="Quoi, et depuis quelle heure"></textarea></label>'
            "<button>Envoyer</button></form>"
        )
    else:
        form = '<p class="msg">Le formulaire ne marche pas pour l\'instant. Prévenez Sylvain autrement.</p>'
    return f"""<!DOCTYPE html>
<html lang="fr"><head><meta charset="utf-8">
<title>{esc(page["titre"])}</title>
<meta name="viewport" content="width=device-width">
<meta name="robots" content="noindex">
<link href="https://fonts.googleapis.com/css2?family=Gabarito:wght@500;700&family=Atkinson+Hyperlegible:wght@400;700&display=swap" rel="stylesheet">
<style>{STYLE}</style></head><body>
<header>
<div class="sky">{ROOF}</div>
<div class="wall"><div class="in"><div aria-live="polite"><h1>{esc(page["titre"])}</h1><p>{esc(page["phrase"])}</p></div>
<ul class="fs">{windows}</ul></div><div class="sol"></div></div>
</header>
<main>
<section class="bas in"><h2>Que faire si…</h2>{FICHES}</section>
<section class="porte" id="prevenir"><div class="in"><h2>Prévenir Sylvain</h2>{message}{form}</div></section>
</main>
<script>{RELOAD}</script>
</body></html>
"""


# --- Serveur ----------------------------------------------------------------

HEADERS = {
    "Cache-Control": "no-store",
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer",
    "Content-Security-Policy": (
        "default-src 'none'; style-src 'unsafe-inline' https://fonts.googleapis.com; font-src https://fonts.gstatic.com; "
        "script-src 'unsafe-inline'; form-action 'self'; base-uri 'none'; frame-ancestors 'none'"
    ),
}


def make_handler(config: dict, etat: Etat, limiter: Limiter, everyone: Limiter, clock=time.time):
    can_send = bool(config["ntfy_url"] and config["ntfy_token"])

    class Handler(BaseHTTPRequestHandler):
        server_version = "foyer"
        sys_version = ""

        def reply(self, status: int, body: bytes, content_type: str, location: str = "") -> None:
            self.send_response(status)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            if location:
                self.send_header("Location", location)
            for name, value in HEADERS.items():
                self.send_header(name, value)
            self.end_headers()
            self.wfile.write(body)

        def text(self, status: int, message: str) -> None:
            self.reply(status, f"{message}\n".encode(), "text/plain; charset=utf-8")

        def do_GET(self):  # noqa: N802 (nom imposé par http.server)
            parsed = urllib.parse.urlsplit(self.path)
            if parsed.path == "/healthz":
                self.text(200, "ok")
            elif parsed.path == "/":
                notice = urllib.parse.parse_qs(parsed.query).get("envoi", [""])[0]
                page = render(config["services"], etat.snapshot(), clock(), notice, can_send)
                self.reply(200, page.encode(), "text/html; charset=utf-8")
            else:
                self.text(404, "inconnu")

        def do_POST(self):  # noqa: N802
            if self.path != "/prevenir":
                self.text(404, "inconnu")
            elif self.headers.get("Origin") != config["origin"]:
                # Un autre site ne peut pas faire poster le navigateur d'un habitant.
                self.text(403, "origine refusée")
            else:
                self.send_message()

        def send_message(self) -> None:
            try:
                length = int(self.headers.get("Content-Length", ""))
            except ValueError:
                self.text(411, "longueur requise")
                return
            if not 0 <= length <= MAX_BODY:
                self.text(413, "message trop long")
                return
            form = urllib.parse.parse_qs(self.rfile.read(length).decode("utf-8", errors="replace"))
            subject = form.get("sujet", [""])[0]
            text = clean(form.get("texte", [""])[0])
            user = clean(self.headers.get("Remote-User", ""))[:64] or "inconnu"
            if subject not in SUBJECTS:
                self.text(400, "sujet inconnu")
                return
            if not can_send:
                result = "indisponible"
            elif not text:
                result = "vide"
            elif not (limiter.allow(user) and everyone.allow("*")):
                result = "limite"
            elif publish(config["ntfy_url"], config["ntfy_token"], f"Foyer : {subject}", f"{user} : {text}"):
                result = "ok"
            else:
                result = "indisponible"
            self.reply(303, b"", "text/plain", location=f"/?envoi={result}#prevenir")

        def log_message(self, format, *args):  # noqa: A002 (signature de http.server)
            log(f"{self.address_string()} {format % args}")

    return Handler


def poll(etat: Etat) -> None:
    while True:
        etat.refresh()
        time.sleep(POLL_SECONDS)


def main() -> None:
    env = os.environ.get
    config = {
        "services": json.loads(env("FOYER_SERVICES", "[]")),
        "origin": env("FOYER_ORIGIN", ""),
        "ntfy_url": env("FOYER_NTFY_URL", ""),
        "ntfy_token": env("FOYER_NTFY_TOKEN", ""),
    }
    etat = Etat(config["services"], env("KUMA_METRICS_URL", ""), env("KUMA_API_KEY", ""), env("FOYER_STATE", "/data/etat.json"))
    threading.Thread(target=poll, args=(etat,), daemon=True).start()
    handler = make_handler(config, etat, Limiter(LIMIT_PER_USER, LIMIT_WINDOW), Limiter(LIMIT_ALL, LIMIT_WINDOW))
    port = int(env("FOYER_PORT", "8080"))
    log(f"foyer sur le port {port}")
    # HTTP sans TLS : derrière le Traefik de Pangolin, sur le réseau de la pile, sans port publié.
    ThreadingHTTPServer(("", port), handler).serve_forever()  # NOSONAR


if __name__ == "__main__":
    main()
