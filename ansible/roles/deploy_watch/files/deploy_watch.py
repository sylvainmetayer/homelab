#!/usr/bin/env python3
"""Contrôleur de déploiement, étape 1 (ADR 0043) : dit ce qu'il déploierait et ne touche à aucun hôte.

À chaque passage : lit main, attend ses contrôles GitHub, calcule les tags avec le script
du dépôt (resolve_docker_tags.py), les écrit dans decisions.jsonl et sur ntfy.
"""
import datetime
import json
import os
import subprocess
import sys
import urllib.request
from pathlib import Path

PLAYBOOKS = ["ansible/docker.yml", "ansible/pi.yml", "ansible/pangolin.yaml", "ansible/flip.yml"]
# Les jobs du déploiement par GitHub lui-même : les attendre fausserait la comparaison.
DEPLOY_JOBS = {"window", "deploy-docker-app"}


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    """urllib renverrait le jeton ntfy à la cible d'une redirection."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def run(clone, *command, **kwargs):
    # Le code du dépôt ne reçoit pas le jeton ntfy : environnement réduit.
    env = {"PATH": os.environ["PATH"], "EVENT_NAME": "push"}
    return subprocess.run(command, cwd=clone, env=env, stdout=subprocess.PIPE, text=True, check=True, **kwargs).stdout


def window_is_open(clone):
    try:
        run(clone, sys.executable, "-I", ".github/scripts/deploy_window.py")
    except subprocess.CalledProcessError as error:
        if error.returncode == 1:  # fermée ; tout autre code est une panne
            return False
        raise
    return True


def tags_to_deploy(clone, base, head):
    # Comme deploy-docker-app.yaml : les fichiers de chaque commit, pas seulement la différence nette.
    files = run(clone, "git", "diff", "--name-only", base, head) \
        + run(clone, "git", "log", "--name-only", "--pretty=format:", f"{base}..{head}")
    resolved = json.loads(run(clone, sys.executable, "-I", ".github/scripts/resolve_docker_tags.py",
                              "--base", base, *PLAYBOOKS, input=files))
    return {Path(playbook).name: tags for playbook, tags in resolved.items() if tags}


def checks(api, head):
    """(finis, noms en échec) des contrôles GitHub Actions du commit."""
    # shortcut: une page de 100 contrôles, à paginer si un commit de main en a plus (9 aujourd'hui).
    with urllib.request.urlopen(f"{api}/commits/{head}/check-runs?per_page=100", timeout=30) as response:  # NOSONAR
        runs = [r for r in json.load(response)["check_runs"]
                if r["app"]["slug"] == "github-actions" and r["name"] not in DEPLOY_JOBS]
    done = bool(runs) and all(r["status"] == "completed" for r in runs)
    return done, sorted(r["name"] for r in runs if r["conclusion"] not in (None, "success", "skipped", "neutral"))


def publish(url, token, message):
    body = {"topic": "scripts", "title": "Contrôleur de déploiement (observation)", "message": message, "priority": 2}
    request = urllib.request.Request(url, data=json.dumps(body).encode(),  # NOSONAR
                                     headers={"Authorization": f"Bearer {token}"})
    with urllib.request.build_opener(_NoRedirect).open(request, timeout=30):
        pass


def tick(state, repo_url, api, notify):
    clone, done_file = state / "homelab", state / "done"
    if not clone.exists():
        run(state, "git", "clone", "--quiet", repo_url, "homelab")
    # Sans « + » : un main réécrit est refusé et l'unité échoue, au lieu d'être suivi.
    run(clone, "git", "fetch", "--quiet", "origin", "refs/heads/main:refs/heads/observed")
    head = run(clone, "git", "rev-parse", "observed").strip()
    if not done_file.exists():
        done_file.write_text(head)
        return f"départ à {head[:8]}"
    base = done_file.read_text().strip()
    if base == head:
        return "rien de nouveau"

    run(clone, "git", "checkout", "--quiet", "--detach", head)
    if not window_is_open(clone):
        return "fenêtre de calme"
    tags = tags_to_deploy(clone, base, head)
    if not tags:
        done_file.write_text(head)
        return f"{head[:8]} : rien à déployer"
    finished, failed = checks(api, head)
    if not finished and not failed:
        return f"{head[:8]} : contrôles en cours"

    blocked_file = state / "blocked"
    if failed and blocked_file.exists() and blocked_file.read_text() == head:
        return f"{head[:8]} : toujours bloqué"
    plan = "\n".join(f"{playbook} : {value}" for playbook, value in tags.items())
    verdict = f"Aurait attendu, en échec : {', '.join(failed)}" if failed else "Aurait déployé"
    # D'abord ntfy : s'il refuse, rien n'est noté et le passage suivant recommence.
    notify(f"{verdict}\n{plan}\n{base[:8]}..{head[:8]}")
    decision = {"time": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
                "base": base, "head": head, "tags": tags, "failed": failed}
    with open(state / "decisions.jsonl", "a", encoding="utf-8") as file:
        file.write(json.dumps(decision, ensure_ascii=False) + "\n")
    (blocked_file if failed else done_file).write_text(head)
    return json.dumps(decision, ensure_ascii=False)


if __name__ == "__main__":
    print(tick(Path(os.environ["STATE_DIRECTORY"]), os.environ["REPO_URL"], os.environ["GITHUB_API"],
               lambda message: publish(os.environ["NTFY_URL"], os.environ["NTFY_TOKEN"], message)))
