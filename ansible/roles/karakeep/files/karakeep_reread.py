#!/usr/bin/python3
"""Trois articles oubliés de Karakeep, sur ntfy (rôle karakeep, tasks/reread.yml).

Lancé le dimanche soir par karakeep-reread.timer : lit les plus anciens liens
non archivés et en publie trois, tirés au hasard parmi eux. Lecture seule :
c'est l'archivage dans Karakeep qui sort un lien du tirage.

KARAKEEP_API_KEY et NTFY_TOKEN viennent de l'environnement (EnvironmentFile de
l'unité, 0600 root), jamais de la ligne de commande.
"""

import argparse
import datetime
import json
import os
import random
import subprocess
import urllib.parse
import urllib.request


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


# Aucune redirection suivie : urllib renverrait le jeton à la cible.
_OPENER = urllib.request.build_opener(_NoRedirect)


def call(url, token, body=None):
    # URL faite des options de l'unité (Ansible), pas d'une entrée extérieure.
    request = urllib.request.Request(  # NOSONAR
        url,
        data=None if body is None else json.dumps(body).encode(),
        headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"},
    )
    with _OPENER.open(request, timeout=30) as response:  # NOSONAR
        return json.load(response)


def karakeep_url(container, network):
    """L'IP du conteneur sur son réseau avec Newt : aucun port n'est publié sur l'hôte."""
    out = subprocess.run(  # NOSONAR
        ["docker", "inspect", "-f", '{{(index .NetworkSettings.Networks "%s").IPAddress}}' % network, container],
        capture_output=True, text=True, check=True,
    )
    if not out.stdout.strip():
        raise RuntimeError(f"conteneur {container} sans adresse sur le réseau {network}")
    return f"http://{out.stdout.strip()}:3000"  # NOSONAR


def oldest_links(base, key, pool):
    links, cursor = [], None
    while len(links) < pool:
        query = {"archived": "false", "sortOrder": "asc", "limit": 100, "includeContent": "false"}
        if cursor:
            query["cursor"] = cursor
        page = call(f"{base}/api/v1/bookmarks?{urllib.parse.urlencode(query)}", key)
        links += [b for b in page["bookmarks"] if b["content"].get("type") == "link"]
        cursor = page.get("nextCursor")
        if not cursor:
            break
    return links[:pool]


def describe(bookmark):
    content = bookmark["content"]
    site = (urllib.parse.urlsplit(content.get("url") or "").hostname or "").removeprefix("www.")
    title = " ".join((bookmark.get("title") or content.get("title") or site or "Sans titre").split())
    if len(title) > 90:
        title = title[:89].rstrip() + "…"
    added = datetime.datetime.fromisoformat(bookmark["createdAt"]).astimezone().strftime("%d/%m/%Y")
    return title, f"{site}, gardé le {added}" if site else f"gardé le {added}"


def message(bookmarks, public_url):
    lines, actions = [], []
    for number, bookmark in enumerate(bookmarks, 1):
        title, detail = describe(bookmark)
        lines.append(f"{number}. {title}\n   {detail}")
        page = f"{public_url.rstrip('/')}/dashboard/preview/{urllib.parse.quote(bookmark['id'], safe='')}"
        # ntfy affiche trois boutons au plus.
        actions.append({"action": "view", "label": f"Ouvrir le {number}", "url": page, "clear": False})
    return {
        "title": "À lire ou à archiver",
        "message": "\n".join(lines),
        "priority": 2,
        "tags": ["books"],
        "actions": actions,
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--container", default="karakeep")
    parser.add_argument("--network", default="newt-karakeep", help="réseau de Karakeep avec Newt")
    parser.add_argument("--api-url", help="adresse de Karakeep, sinon celle de son conteneur")
    parser.add_argument("--public-url", required=True)
    parser.add_argument("--ntfy-url", required=True)
    parser.add_argument("--topic", required=True)
    parser.add_argument("--pool", type=int, default=50)
    parser.add_argument("--dry-run", action="store_true", help="compte les liens, ne publie rien")
    args = parser.parse_args(argv)

    links = oldest_links(args.api_url or karakeep_url(args.container, args.network), os.environ["KARAKEEP_API_KEY"], args.pool)
    if args.dry_run:
        print(f"{len(links)} lien(s) dans le tirage, rien n'est publié")
        return
    if not links:
        print("Aucun lien à relire")
        return
    chosen = random.sample(links, min(3, len(links)))  # NOSONAR (rien de secret)
    chosen.sort(key=lambda b: b["createdAt"])
    call(args.ntfy_url.rstrip("/") + "/", os.environ["NTFY_TOKEN"], dict(message(chosen, args.public_url), topic=args.topic))
    print(f"{len(chosen)} lien(s) publié(s) sur {len(links)}")


if __name__ == "__main__":
    main()
