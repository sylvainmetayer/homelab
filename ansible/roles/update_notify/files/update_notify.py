#!/usr/bin/python3
"""Mises à jour apt en attente sur l'hôte, écrites au journal.

Lancé chaque semaine par update-notify.timer (rôle update_notify), en root,
sur l'hôte Proxmox, la VM docker, le Pi, flip, Pangolin, le LXC newt et
demo-planning. N'installe jamais rien et ne publie rien lui-même : apt-get
update, puis une simulation de dist-upgrade (apt-get -s, rien n'est
installé). La liste va sur la sortie standard, donc au journal : les paquets
de Debian-Security d'abord, puis Docker (docker-ce, containerd…), Proxmox et
les noyaux, puis le reste ; un noyau installé plus récent que celui qui
tourne est signalé (redémarrage en attente). La dernière ligne (« up: … »,
« down: … ») résume le passage : la règle updates-pending du rôle log_alerts
la lit dans VictoriaLogs et envoie un seul message ntfy par semaine pour tous
les hôtes.

Chaque passage pousse aussi au moniteur push d'Uptime Kuma de l'hôte : up avec
ce résumé, down si apt-get échoue. Un vérificateur mort (timer arrêté, hôte
éteint) laisse le moniteur sans battement : il passe au rouge au bout de son
intervalle.

Bibliothèque standard seule (le Python de Debian). L'URL push vient de
l'environnement (EnvironmentFile de l'unité, 0600 root), jamais de la ligne de
commande, jamais affichée.
"""

import argparse
import http.client
import os
import re
import shutil
import subprocess
import sys
import time
import urllib.parse
import urllib.request

PUSH_URL_VARIABLE = "UPTIME_PUSH_URL"
RUNBOOK = "docs/runbooks/mises-a-jour-hotes.md"

# Inst <paquet> [<installée>] (<candidate> <origine>[, <origine>…] [<arch>])
INST_RE = re.compile(r"^Inst (\S+) (?:\[([^\]]+)\] )?\((\S+) ([^\[]+) \[[^\]]+\]\)")
REMV_RE = re.compile(r"^Remv (\S+)")
PROXMOX_NAME_RE = re.compile(r"^(pve-|proxmox-|libpve|qemu-server|lxc-pve|corosync|libknet)")
KERNEL_NAME_RE = re.compile(r"(^|-)kernel|^linux-image")
# Les paquets du dépôt download.docker.com, rangés avec Proxmox et les noyaux.
DOCKER_NAME_RE = re.compile(r"^(docker-|containerd)")
# Ceux dont la mise à jour redémarre dockerd, donc tous les conteneurs de
# l'hôte (pas docker-ce-cli ni les plugins compose/buildx), au début d'une
# entrée « <paquet> <installée> → <candidate> ».
DOCKERD_ENTRY_RE = re.compile(r"^(docker-ce|containerd\.io) ")
# Le début numérique d'un nom de noyau (6.8.12-9, 6.1.0-40, 6.12.57+deb13) ; ce
# qui suit est sa famille (-pve, -cloud-amd64, -amd64, -rpi-2712).
KERNEL_VERSION_RE = re.compile(r"^\d+(?:\.\d+)*(?:-\d+)?(?:\+[^-]*)?")


class CheckError(Exception):
    """Échec du passage : poussé « down » au moniteur."""


def run(argv):
    env = dict(os.environ, LC_ALL="C", DEBIAN_FRONTEND="noninteractive")
    return subprocess.run(argv, capture_output=True, text=True, env=env, check=False)


def version_key(version):
    return tuple(int(n) for n in re.findall(r"\d+", version))


def parse_simulation(output):
    """Paquets d'une simulation de dist-upgrade, rangés par catégorie :
    sécurité, Docker/Proxmox/noyaux (sensibles : un redémarrage du démon,
    des VM ou de l'hôte), le reste, les retirés."""
    security, sensitive, other, removed = [], [], [], []
    for line in output.splitlines():
        removal = REMV_RE.match(line)
        if removal:
            removed.append(removal.group(1))
            continue
        match = INST_RE.match(line)
        if not match:
            continue
        name, installed, candidate, origins = match.groups()
        entry = f"{name} {installed or '(nouveau)'} → {candidate}"
        if "-Security:" in origins or "-security" in origins:
            security.append(entry)
        elif (
            "Proxmox" in origins or "Docker" in origins or PROXMOX_NAME_RE.search(name)
            or KERNEL_NAME_RE.search(name) or DOCKER_NAME_RE.search(name)
        ):
            sensitive.append(entry)
        else:
            other.append(entry)
    return security, sensitive, other, removed


def kernel_family(release):
    return KERNEL_VERSION_RE.sub("", release, count=1)


def pending_kernel(boot_dir, running):
    """Le noyau installé le plus récent de la même famille que celui qui
    tourne (-pve, -cloud-amd64…), s'il est plus récent que lui. Un noyau
    d'une autre famille resté installé (-amd64 sur un hôte -pve ou
    -cloud-amd64) n'est pas comparé : il ne démarrerait pas par défaut."""
    family = kernel_family(running)
    try:
        kernels = [
            f[len("vmlinuz-"):] for f in os.listdir(boot_dir)
            if f.startswith("vmlinuz-") and kernel_family(f[len("vmlinuz-"):]) == family
        ]
    except OSError:
        return None
    if not kernels:
        return None
    newest = max(kernels, key=version_key)
    return newest if version_key(newest) > version_key(running) else None


def section(title, entries):
    if not entries:
        return []
    return [f"{title} ({len(entries)}) :"] + [f"  {e}" for e in entries]


def last_error(result):
    return (result.stderr.strip().splitlines() or ["?"])[-1]


def apt_update(retry_delay):
    """apt-get update, deux nouvelles tentatives : les listes verrouillées
    par pve-daily-update ou apt-daily, un miroir indisponible. --error-on=any :
    sans lui, apt sort en 0 quand un miroir ne répond pas, sur ses vieilles listes."""
    for attempt in range(3):
        update = run(["apt-get", "update", "-q", "--error-on=any"])
        if update.returncode == 0:
            return
        if attempt < 2:
            time.sleep(retry_delay)
    raise CheckError(f"apt-get update en échec : {last_error(update)}")


def apt_tail(newest, running, docker):
    """Les dernières lignes de la liste."""
    tail = []
    if docker:
        tail.append("Docker en attente : sa mise à jour redémarre tous les conteneurs de l'hôte.")
    if newest:
        tail.append(f"Noyau {newest} installé, {running} en service : redémarrage à prévoir.")
    pveversion = run(["pveversion"]) if shutil.which("pveversion") else None
    if pveversion is not None and pveversion.returncode == 0 and pveversion.stdout.strip():
        tail.append(pveversion.stdout.strip().splitlines()[0])
    tail.append(f"À appliquer à la main : {RUNBOOK}")
    return tail


def check_apt(args):
    """Retourne (lignes du détail, résumé). Le résumé va à Uptime Kuma et, par
    le journal, dans le message hebdomadaire : il dit tout ce qui compte."""
    apt_update(args.retry_delay)

    simulation = run(["apt-get", "-s", "-o", "Debug::NoLocking=1", "dist-upgrade"])
    if simulation.returncode != 0:
        raise CheckError(f"simulation de dist-upgrade en échec : {last_error(simulation)}")
    security, sensitive, other, removed = parse_simulation(simulation.stdout)
    total = len(security) + len(sensitive) + len(other)
    docker = any(DOCKERD_ENTRY_RE.match(e) for e in security + sensitive)

    running = os.uname().release
    newest = pending_kernel(args.boot_dir, running)
    if not total and not removed and not newest:
        return [], "à jour"
    summary = f"{total} mises à jour, {len(security)} de sécurité"
    if docker:
        summary += ", Docker en attente (tous les conteneurs redémarreront)"
    if newest:
        summary += f", noyau {newest} en attente de redémarrage"
    if removed:
        summary += f", {len(removed)} paquet(s) à retirer"

    lines = section("Sécurité", security)
    lines += section("Docker, Proxmox et noyaux", sensitive)
    lines += section("Autres", other)
    lines += section("Retirés par dist-upgrade", removed)
    return lines + apt_tail(newest, running, docker), summary


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


# Aucune redirection suivie : le 200 de la page d'arrivée compterait comme un
# push livré à Uptime Kuma.
_OPENER = urllib.request.build_opener(_NoRedirect)


def push(url, status, msg):
    if not url:
        print(f"{PUSH_URL_VARIABLE} vide : rien n'est poussé.", file=sys.stderr)
        return True
    query = urllib.parse.urlencode({"status": status, "msg": msg[:250], "ping": ""})
    separator = "&" if "?" in url else "?"
    try:
        with _OPENER.open(url + separator + query, timeout=30) as response:
            response.read()
    except (OSError, ValueError, http.client.HTTPException) as error:
        # Une erreur d'urllib peut citer l'URL, donc le jeton : sa classe seule.
        print(f"push vers Uptime Kuma en échec : {type(error).__name__}", file=sys.stderr)
        return False
    return True


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--boot-dir", default="/boot")
    parser.add_argument("--retry-delay", type=int, default=60)
    args = parser.parse_args(argv)

    push_url = os.environ.get(PUSH_URL_VARIABLE, "")
    try:
        lines, summary = check_apt(args)
    except CheckError as error:
        print(f"down: {error}", flush=True)
        push(push_url, "down", str(error))
        return 1
    for line in lines:
        print(line)
    print(f"up: {summary}", flush=True)
    return 0 if push(push_url, "up", summary) else 2


if __name__ == "__main__":
    sys.exit(main())
