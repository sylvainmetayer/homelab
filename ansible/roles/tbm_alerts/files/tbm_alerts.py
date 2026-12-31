#!/usr/bin/python3
"""Perturbations TBM des lignes suivies, sur ntfy (rôle tbm_alerts).

Lancé par tbm-alerts.timer : lit les messages du flux open data de TBM et publie
une fois ceux des lignes suivies, puis encore si leur texte change.

NTFY_TOKEN vient de l'environnement (EnvironmentFile de l'unité, 0600 root).
"""

import datetime
import hashlib
import http.client
import json
import os
import sys
import time
import urllib.parse
import urllib.request

CONFIG_FILE = "/etc/tbm-alerts/config.json"
# Un message absent d'une réponse puis revenu ne sonne pas deux fois.
FORGET_SECONDS = 7 * 86400
# Le flux tombe parfois quelques minutes : l'unité n'échoue (donc n'alerte) qu'après.
FEED_DOWN_SECONDS = 86400
MAX_REPLY_BYTES = 4 * 1024 * 1024
# ntfy transforme un message de plus de 4 096 octets en pièce jointe.
MAX_BODY_CHARS = 3000


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


# Aucune redirection suivie : urllib renverrait le jeton à la cible.
_OPENER = urllib.request.build_opener(_NoRedirect)


def call(url, headers=None, body=None):
    # URL faite de la configuration (Ansible), pas d'une entrée extérieure.
    data = None if body is None else json.dumps(body).encode()
    request = urllib.request.Request(url, data=data, headers=headers or {})  # NOSONAR
    with _OPENER.open(request, timeout=30) as response:  # NOSONAR
        return json.loads(response.read(MAX_REPLY_BYTES))


def text_of(content, kind):
    for message in content.get("Message") or []:
        if message.get("MessageType") == kind:
            lines = (" ".join(line.split()) for line in message["MessageText"]["value"].splitlines())
            return "\n".join(line for line in lines if line)
    return ""


def expired(until, now):
    return bool(until) and datetime.datetime.fromisoformat(until).timestamp() < now


def disruption(message, lines, now):
    """(clé, noms des lignes, titre, détail), ou None si le message ne concerne pas les lignes suivies."""
    content = message["Content"]
    touched = {ref["value"] for ref in content.get("LineRef") or []}
    names = [name for ref, name in lines.items() if ref in touched]
    if (not names or message["InfoChannelRef"]["value"] != "Perturbation"
            or expired(message.get("ValidUntilTime"), now)):
        return None
    title, detail = text_of(content, "shortMessage"), text_of(content, "longMessage")
    digest = hashlib.sha256("\n".join([*names, title, detail]).encode()).hexdigest()[:16]
    return f"{message['InfoMessageIdentifier']['value']}|{digest}", names, title or "Perturbation", detail


def disruptions(payload, lines, now):
    """Les perturbations en cours des lignes suivies."""
    found, broken, error = [], 0, None
    for delivery in payload["Siri"]["ServiceDelivery"]["GeneralMessageDelivery"]:
        for message in delivery.get("GeneralMessage") or []:
            try:
                found.append(disruption(message, lines, now))
            except (KeyError, TypeError, ValueError, AttributeError) as failure:
                broken, error = broken + 1, failure
    # Un message mal formé ne cache pas les autres ; aucun de suivi lisible à côté, le flux a changé.
    if broken and not any(found):
        raise error
    if broken:
        print(f"{broken} message(s) TBM illisible(s), sauté(s)", file=sys.stderr)
    return [item for item in found if item]


def notification(news):
    """Un seul message par passage : le détail quand il y en a peu, sinon les titres."""
    names = list(dict.fromkeys(name for _, touched, _, _ in news for name in touched))
    parts = [f"{', '.join(touched)} : {title}" + (f"\n{detail}" if detail and len(news) <= 3 else "")
             for _, touched, title, detail in news]
    body = "\n\n".join(parts)
    if len(body) > MAX_BODY_CHARS:
        # Chacune garde son titre : marquée vue, une perturbation coupée en entier ne sonnerait plus.
        share = MAX_BODY_CHARS // len(parts) - 2
        body = "\n\n".join(part if len(part) <= share else part[:share - 1].rstrip() + "…" for part in parts)
    return {"title": f"TBM : {', '.join(names)}", "message": body, "priority": 3, "tags": ["bus"]}


def load_state(path):
    try:
        with open(path, encoding="utf-8") as file:
            state = json.load(file)
        return {"seen": dict(state["seen"]), "feed_ok": float(state["feed_ok"])}
    except (OSError, ValueError, KeyError, TypeError):
        return None


def save_state(path, state):
    with open(path + ".tmp", "w", encoding="utf-8") as file:
        json.dump(state, file)
    os.replace(path + ".tmp", path)


def run(config, token, state_path, now):
    state = load_state(state_path) or {"seen": {}, "feed_ok": now}
    try:
        query = urllib.parse.urlencode({"AccountKey": config["account_key"]})
        found = disruptions(call(f"{config['url']}?{query}"), config["lines"], now)
    # HTTPException : une réponse « chunked » coupée (IncompleteRead) n'est pas une OSError.
    except (OSError, http.client.HTTPException, ValueError, KeyError, TypeError, AttributeError) as error:
        # Le type seul : le texte de l'erreur peut citer l'URL.
        print(f"flux TBM illisible : {type(error).__name__}", file=sys.stderr)
        save_state(state_path, state)
        return 1 if now - state["feed_ok"] > FEED_DOWN_SECONDS else 0
    news = [item for item in found if item[0] not in state["seen"]]
    if news:
        # Un échec ici arrête tout avant save_state : le message repart au passage suivant.
        call(config["ntfy_url"].rstrip("/") + "/", {"Authorization": f"Bearer {token}"},
             dict(notification(news), topic=config["ntfy_topic"]))
    state["seen"].update(dict.fromkeys((item[0] for item in found), now))
    state["seen"] = {key: moment for key, moment in state["seen"].items() if now - moment < FORGET_SECONDS}
    state["feed_ok"] = now
    save_state(state_path, state)
    print(f"{len(found)} perturbation(s) en cours, {len(news)} nouvelle(s)")
    return 0


def main():
    with open(CONFIG_FILE, encoding="utf-8") as file:
        config = json.load(file)
    return run(config, os.environ["NTFY_TOKEN"], os.path.join(os.environ["STATE_DIRECTORY"], "state.json"), time.time())


if __name__ == "__main__":
    sys.exit(main())
