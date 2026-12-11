#!/usr/bin/python3
"""Miroir des dépôts GitHub sur le NAS (rôle git_mirror).

Lancé chaque nuit par git-mirror.timer, en root, sur le NAS. Liste par l'API
GitHub les dépôts dont le jeton est propriétaire, puis exécute pour chacun la
commande reçue après `--` (le `docker compose run --rm` de l'image git) suivie
de « compte/dépôt ». Un dépôt en échec n'arrête pas les autres. Pousse enfin le
résultat au moniteur push « Miroir GitHub » (tofu/pangolin_config) par
uptime-push : up avec le nombre de dépôts, ou down avec ceux en échec.

Bibliothèque standard seule (UGOS n'installe rien). Le jeton GitHub et l'URL
push sont lus dans l'environnement (EnvironmentFile de l'unité, 0600 root),
jamais sur une ligne de commande, jamais affichés.
"""

import argparse
import http.client
import json
import os
import re
import signal
import subprocess
import sys
import urllib.error
import urllib.request

API = "https://api.github.com/user/repos?affiliation=owner&per_page=100&page={}"
NAME = re.compile(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+")
# Uptime Kuma garde le message du battement.
MAX_MESSAGE = 300


class MirrorError(Exception):
    """Échec dont le message peut être affiché et poussé (aucun secret)."""


def valid(name):
    """« compte/dépôt » sûr comme chemin sous le dossier des miroirs."""
    return bool(NAME.fullmatch(name)) and not any(part in (".", "..") for part in name.split("/"))


def list_repos(token, urlopen=None):
    # Lu à l'appel, pas à la définition : les tests le remplacent.
    urlopen = urlopen or urllib.request.urlopen
    names, page = [], 1
    while True:
        request = urllib.request.Request(
            API.format(page),
            headers={
                "Authorization": f"Bearer {token}",
                "Accept": "application/vnd.github+json",
                "User-Agent": "git-mirror",
            },
        )
        try:
            # URL fixe (API GitHub), pas une entrée extérieure.
            with urlopen(request, timeout=30) as response:  # NOSONAR
                batch = json.load(response)
        except urllib.error.HTTPError as error:
            raise MirrorError(f"API GitHub : HTTP {error.code}") from None
        except (OSError, ValueError, http.client.HTTPException) as error:
            raise MirrorError(f"API GitHub : {type(error).__name__}") from None
        if not isinstance(batch, list):
            raise MirrorError("API GitHub : réponse inattendue")
        if not batch:
            return names
        names += [str(repo["full_name"]) for repo in batch if isinstance(repo, dict) and repo.get("full_name")]
        page += 1


def mirror(command, names, env):
    """Renvoie (nombre de dépôts à jour, dépôts en échec)."""
    done, failed = 0, []
    for name in names:
        # Commande de l'ExecStart de l'unité (root, posée par Ansible), sans
        # shell ; le nom est validé avant.
        if valid(name) and subprocess.run(command + [name], env=env, check=False).returncode == 0:  # NOSONAR
            done += 1
        else:
            failed.append(name)
    return done, failed


def push(uptime_push, url, status, msg):
    """Par uptime-push : l'URL (jeton du moniteur) sur stdin."""
    result = subprocess.run(  # NOSONAR
        [uptime_push, "--strict", "--agent", "git-mirror", "-", status, msg],
        input=f'url = "{url}"\n',
        text=True,
        check=False,
    )
    return result.returncode == 0


def stop(_signum, _frame):
    raise MirrorError("interrompu (arrêt de l'unité ou TimeoutStartSec)")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--uptime-push", required=True)
    parser.add_argument("--exclude", action="append", default=[])
    parser.add_argument("command", nargs="+")
    args = parser.parse_args(argv)

    # Retirés de l'environnement : seul le conteneur git reçoit le jeton,
    # uptime-push et curl n'héritent de rien.
    token = os.environ.pop("GIT_MIRROR_TOKEN", "")
    url = os.environ.pop("GIT_MIRROR_PUSH_URL", "")
    # Un SIGTERM arrête le dépôt en cours (subprocess.run tue la commande),
    # puis le script pousse quand même le rouge.
    signal.signal(signal.SIGTERM, stop)

    done, failed, error = 0, [], ""
    try:
        names = [name for name in list_repos(token) if name not in args.exclude]
        if not names:
            # Un jeton sans accès aux dépôts rend une liste vide, pas une erreur.
            raise MirrorError("aucun dépôt listé (droits du jeton ?)")
        done, failed = mirror(args.command, names, {**os.environ, "GIT_MIRROR_TOKEN": token})
    except MirrorError as mirror_error:
        error = str(mirror_error)
    except OSError as os_error:
        # Commande introuvable ou non exécutable.
        error = type(os_error).__name__

    status = "down" if error or failed else "up"
    msg = f"{done} dépôt(s) à jour"
    if failed:
        msg += f", {len(failed)} en échec : {', '.join(failed)}"
    if error:
        msg += f" ; {error}"
    msg = msg[:MAX_MESSAGE]
    print(f"{status}: {msg}", flush=True)

    if not url:
        print("GIT_MIRROR_PUSH_URL vide : rien n'est poussé.", file=sys.stderr)
    elif not push(args.uptime_push, url, status, msg):
        print("push vers Uptime Kuma en échec", file=sys.stderr)
        return 2
    return 0 if status == "up" else 1


if __name__ == "__main__":
    sys.exit(main())
