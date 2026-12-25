#!/usr/bin/python3
"""Factures OVH vers Papra (rôle papra, papra-ovh.timer).

Liste les factures du compte OVH (GET /me/bill, puis GET /me/bill/{id}),
télécharge le PDF de chacune des nouvelles et le dépose dans le dossier
d'ingestion de l'organisation Papra, que Papra importe puis vide.

  - Signature de l'API OVH v1 (python-ovh, client.py) : en-tête X-Ovh-Signature
    = "$1$" + SHA-1 de "secret+consumer+MÉTHODE+URL+corps+horodatage", horodatage
    corrigé de la dérive d'horloge (GET /auth/time, sans signature).
  - Jamais deux fois la même facture : l'identifiant n'entre dans l'état
    (state_file) qu'une fois le PDF déposé. Un arrêt entre le dépôt et l'état
    redépose le même fichier au passage suivant (Papra écarte un doublon
    exact par son SHA-256) : un doublon possible, jamais une perte.
  - Les factures datées avant config["since"] ne sont jamais téléchargées
    (notées « old » dans l'état, pour ne pas relire leur détail chaque jour).
  - pdfUrl porte un jeton : jamais journalisée, HTTPS seulement, hôte dans
    config["allowed_hosts"], redirections comprises, aucun en-tête de
    signature envoyé. Le contenu doit commencer par %PDF- et finir par %%EOF,
    et ne pas dépasser config["max_bytes"].
  - Un échec sur une facture n'arrête pas les autres ; le passage finit en
    échec (unité failed, push « down » Uptime Kuma). Un passage sans erreur
    pousse « up », même sans facture nouvelle : le moniteur tombe si le
    timer ne tourne plus.

Bibliothèque standard seule. La configuration (clés OVH, URL du push) est un
fichier JSON 0600 du compte de l'unité, jamais la ligne de commande ; aucune
clé ni URL à jeton n'est affichée.

Usage :
  papra_ovh_bills.py --config /etc/papra-ovh.json [--dry-run]
"""

import argparse
import datetime
import hashlib
import http.client
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

BILL_ID_RE = re.compile(r"^[A-Za-z0-9_-]{1,40}$")
RETRY_DELAYS = (1, 3)  # secondes ; 429, 5xx et erreurs réseau seulement
MAX_REDIRECTS = 3
API_TIMEOUT = 30
DOWNLOAD_TIMEOUT = 60
MAX_LIST = 5000  # garde-fou sur la réponse de la liste


class BillError(Exception):
    """Échec sur une facture ou sur l'API : le message ne porte ni clé ni URL."""

    retry = False  # vrai : fetch() réessaie


def log(message):
    print(message, flush=True)


def load_config(path):
    # Chemin donné par l'unité systemd (ou le test), jamais par OVH.
    with open(path, encoding="utf-8") as f:  # NOSONAR
        config = json.load(f)
    config["since"] = datetime.date.fromisoformat(config["since"])
    config["max_bytes"] = int(config.get("max_bytes", 26214400))
    config["endpoint"] = config.get("endpoint", "https://eu.api.ovh.com/1.0").rstrip("/")
    config["ignored"] = {str(i) for i in config.get("ignored", [])}
    config["allowed_hosts"] = {h.strip().lower() for h in config.get("allowed_hosts", []) if h.strip()}
    return config


def check_url(url, allowed_hosts):
    """HTTPS, hôte attendu, port 443, sans identifiants : sinon BillError."""
    parts = urllib.parse.urlsplit(url)
    if (
        parts.scheme != "https"
        or (parts.hostname or "").lower() not in allowed_hosts
        or parts.port not in (None, 443)
        or parts.username is not None
    ):
        raise BillError(f"adresse refusée (https et hôte attendus ; hôte reçu : {(parts.hostname or '?')[:60]!r})")


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None  # 3xx : HTTPError, jamais suivi (les en-têtes signés ne partent pas ailleurs)


class CheckedRedirect(urllib.request.HTTPRedirectHandler):
    """Redirections du PDF : chacune revérifiée, bornée en nombre."""

    max_redirections = MAX_REDIRECTS

    def __init__(self, allowed_hosts):
        self.allowed_hosts = allowed_hosts

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        target = urllib.parse.urljoin(req.full_url, newurl)
        check_url(target, self.allowed_hosts)
        return super().redirect_request(req, fp, code, msg, headers, target)


def fetch_once(opener, request, limit):
    """Une tentative : le corps, ou BillError(retry=...) selon que l'erreur vaut
    un nouvel essai (429, 5xx, réseau) ou non (autre 4xx, 3xx, réponse trop grosse)."""
    try:
        with opener.open(request, timeout=DOWNLOAD_TIMEOUT) as response:
            body = response.read(limit + 1)
            # read(n) rend le début sans erreur quand le serveur coupe : octets restants = réponse tronquée.
            if len(body) <= limit and response.length:
                raise http.client.IncompleteRead(body)
    except urllib.error.HTTPError as error:
        error.close()
        failure = BillError(f"HTTP {error.code}")
        failure.retry = error.code == 429 or error.code >= 500
        raise failure from None
    except ValueError:
        raise BillError("réponse illisible") from None
    except (OSError, http.client.HTTPException) as error:  # URLError en dérive ; IncompleteRead, BadStatusLine
        failure = BillError(f"réseau ({type(error).__name__})")
        failure.retry = True
        raise failure from None
    if len(body) > limit:
        raise BillError(f"réponse de plus de {limit} octets")
    return body


def fetch(opener, request, limit, sleep=time.sleep):
    """Corps de la réponse (limit octets au plus, sinon BillError), avec deux
    nouveaux essais sur 429, 5xx et erreur réseau. Aucun message ne reprend
    l'adresse."""
    for delay in RETRY_DELAYS:
        try:
            return fetch_once(opener, request, limit)
        except BillError as error:
            if not error.retry:
                raise
        sleep(delay)
    return fetch_once(opener, request, limit)


class Ovh:
    def __init__(self, config, sleep=time.sleep, clock=time.time):
        self.config = config
        self.sleep = sleep
        self.clock = clock
        self.opener = urllib.request.build_opener(NoRedirect)
        self.delta = None

    def get(self, path, signed=True):
        url = self.config["endpoint"] + path
        headers = {"Accept": "application/json", "User-Agent": "papra-ovh-bills"}
        if signed:
            if self.delta is None:
                self.delta = int(self.get("/auth/time", signed=False)) - int(self.clock())
            now = str(int(self.clock()) + self.delta)
            # SHA-1 imposé par le protocole de l'API OVH, pas un choix.
            digest = hashlib.sha1(  # NOSONAR
                "+".join(
                    [self.config["application_secret"], self.config["consumer_key"], "GET", url, "", now]
                ).encode()
            ).hexdigest()
            headers.update(
                {
                    "X-Ovh-Application": self.config["application_key"],
                    "X-Ovh-Consumer": self.config["consumer_key"],
                    "X-Ovh-Timestamp": now,
                    "X-Ovh-Signature": "$1$" + digest,
                }
            )
        body = fetch(self.opener, urllib.request.Request(url, headers=headers), 4 * 1024 * 1024, self.sleep)  # NOSONAR - endpoint de la configuration
        try:
            return json.loads(body)
        except ValueError:
            raise BillError("réponse JSON illisible") from None


def download_pdf(url, config, sleep=time.sleep):
    check_url(url, config["allowed_hosts"])
    opener = urllib.request.build_opener(CheckedRedirect(config["allowed_hosts"]))
    request = urllib.request.Request(url, headers={"User-Agent": "papra-ovh-bills"})  # NOSONAR - hôte vérifié par check_url
    body = fetch(opener, request, config["max_bytes"], sleep)
    if not body.startswith(b"%PDF-") or b"%%EOF" not in body[-1024:]:
        raise BillError("le fichier téléchargé n'est pas un PDF complet")
    return body


def load_state(path):
    try:
        with open(path, encoding="utf-8") as f:  # NOSONAR
            state = json.load(f)
    except FileNotFoundError:
        return {}
    if not isinstance(state, dict):
        raise BillError("état illisible")  # jamais écrasé : tout serait redéposé
    return state


def save_state(path, state):
    """Écriture atomique : fichier voisin, fsync, rename."""
    directory = os.path.dirname(path)
    fd, tmp = tempfile.mkstemp(dir=directory, prefix=".state-")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(state, f, sort_keys=True)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, path)  # NOSONAR - tmp créé par mkstemp à côté de state_file (configuration)
    except BaseException:
        os.unlink(tmp)
        raise


def deliver(name, payload, dest_dir, tmp_dir):
    """Écrit dans tmp_dir (même système de fichiers) puis lie sous son nom final :
    Papra ne voit jamais un fichier à moitié écrit. Un nom déjà là (dépôt d'un
    passage interrompu, pas encore importé) compte pour déposé."""
    fd, tmp_path = tempfile.mkstemp(dir=tmp_dir, prefix=".ovh-")
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(payload)
            f.flush()
            os.fsync(f.fileno())
        try:
            os.link(tmp_path, os.path.join(dest_dir, name))  # NOSONAR - name = identifiant validé par BILL_ID_RE + date ISO
        except FileExistsError:
            pass
    finally:
        os.unlink(tmp_path)


def remove_stale_tmp(tmp_dir):
    # Restes d'un passage tué en pleine écriture : un seul passage à la fois (oneshot).
    for entry in os.scandir(tmp_dir):  # NOSONAR
        if entry.name.startswith(".ovh-") and entry.is_file(follow_symlinks=False):
            os.unlink(entry.path)


def bill_date(detail):
    return datetime.datetime.fromisoformat(str(detail["date"]).replace("Z", "+00:00")).date()


def handle_bill(bill_id, config, ovh, state, dry_run, sleep):
    """Une facture : 1 si déposée, 0 sinon (trop ancienne ou essai à blanc).
    Met à jour state ; lève BillError, KeyError, TypeError, ValueError ou OSError."""
    detail = ovh.get("/me/bill/" + urllib.parse.quote(bill_id, safe=""))
    day = bill_date(detail)
    if day < config["since"]:
        state[bill_id] = "old"
        return 0
    pdf = download_pdf(str(detail["pdfUrl"]), config, sleep)
    if dry_run:
        log(f"{bill_id} : à déposer ({len(pdf)} octets)")
        return 0
    deliver(f"OVH - {bill_id} - {day.isoformat()}.pdf", pdf, config["dest_dir"], config["tmp_dir"])
    state[bill_id] = "done"
    log(f"{bill_id} : déposée ({len(pdf)} octets)")
    return 1


def run(config, ovh, dry_run=False, sleep=time.sleep):
    """Un passage. Renvoie (déposées, erreurs)."""
    state = load_state(config["state_file"])
    if not dry_run:
        remove_stale_tmp(config["tmp_dir"])
    ids = ovh.get("/me/bill")
    if not isinstance(ids, list) or len(ids) > MAX_LIST:
        raise BillError("liste des factures inattendue")
    delivered, errors = 0, 0
    saved = dict(state)
    skipped = set(state) | config.get("ignored", set())
    for bill_id in sorted(str(i) for i in ids if str(i) not in skipped):
        try:
            if not BILL_ID_RE.match(bill_id):
                raise BillError("identifiant inattendu")
            gained = handle_bill(bill_id, config, ovh, state, dry_run, sleep)
        except (BillError, KeyError, TypeError, ValueError, OSError) as error:
            # Ni détail de la facture, ni adresse : l'identifiant et la nature de l'erreur.
            text = str(error) if isinstance(error, BillError) else type(error).__name__
            log(f"{bill_id[:40]} : échec ({text})")
            errors += 1
            continue
        delivered += gained
        if gained:
            save_state(config["state_file"], state)  # après chaque dépôt : un arrêt ne redépose rien
            saved = dict(state)
    if not dry_run and state != saved:  # les factures anciennes, en une écriture
        save_state(config["state_file"], state)
    return delivered, errors


def push(config, status, message):
    """Par uptime-push : l'URL (jeton du moniteur) sur stdin, jamais sur la ligne de commande."""
    url = config.get("push_url", "")
    if not url:
        print("URL push vide (moniteur pas appliqué) : rien n'est poussé.", file=sys.stderr)
        return
    try:
        result = subprocess.run(  # NOSONAR
            [config["uptime_push_bin"], "--strict", "--agent", "papra-ovh", "-", status, message],
            input=f'url = "{url}"\n',
            text=True,
            capture_output=True,
            check=False,
        )
    except OSError as error:
        print(f"push {status} en échec ({type(error).__name__})", file=sys.stderr)
        return
    if result.returncode != 0:
        print(f"push {status} en échec (uptime-push {result.returncode})", file=sys.stderr)


def push_from_raw(path, message):
    """Configuration invalide : DOWN quand même, si l'URL du moniteur se lit."""
    try:
        with open(path, encoding="utf-8") as f:  # NOSONAR
            raw = json.load(f)
        if isinstance(raw, dict) and raw.get("push_url") and raw.get("uptime_push_bin"):
            push(raw, "down", message)
    except (OSError, ValueError):
        pass  # rien de lisible : le journal et l'unité en échec restent


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--config", required=True)
    parser.add_argument("--dry-run", action="store_true", help="liste et télécharge, ne dépose rien, n'écrit pas l'état")
    args = parser.parse_args()
    try:
        config = load_config(args.config)
    except (OSError, ValueError, KeyError, TypeError) as error:
        log(f"Configuration illisible : {type(error).__name__}")
        if not args.dry_run:
            push_from_raw(args.config, "configuration illisible")
        return 1
    try:
        delivered, errors = run(config, Ovh(config), args.dry_run)
    except (BillError, OSError) as error:
        text = str(error) if isinstance(error, BillError) else type(error).__name__
        log(f"Passage en échec : {text}")
        if not args.dry_run:
            push(config, "down", f"passage en échec : {text}")
        return 1
    log(f"Passage terminé : {delivered} déposée(s), {errors} en échec")
    if args.dry_run:
        return 1 if errors else 0
    if errors:
        push(config, "down", f"{errors} facture(s) en échec, {delivered} déposée(s)")
        return 1
    push(config, "up", f"{delivered} déposée(s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
