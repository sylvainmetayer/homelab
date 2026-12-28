# Mises à jour des hôtes : Proxmox, VM docker, Pi, flip, Pangolin, LXC newt, demo-planning, NAS

Procédure, pas un incident. Rien ne met ces hôtes entièrement à jour seul, exprès :

- Proxmox VE n'a pas de mises à jour automatiques : un paquet `pve-*`, `qemu-server` ou un noyau se met à jour VM arrêtées.
- La VM docker, le Pi, flip, Pangolin, le LXC newt et demo-planning ont `unattended-upgrades` (rôle `security`). Il n'installe que Debian-Security (plus le noyau et le firmware Raspberry Pi sur le Pi) et redémarre l'hôte la nuit si un noyau le demande.
- Docker attend, exprès : mettre à jour `docker-ce` ou `containerd.io` redémarre `dockerd`, donc **tous** les conteneurs de l'hôte.
- Une mise à jour d'UGOS redémarre le NAS : Jellyfin, HolyArrs, le machine learning d'Immich et les sauvegardes vzdump s'arrêtent le temps du redémarrage. La VM docker n'en dépend pas ([disque-nas-mort.md](disque-nas-mort.md)).

Pour les sept hôtes Debian, le rôle `update_notify` prévient et Sylvain applique. Pour UGOS, rien ne prévient.

```mermaid
flowchart TD
    A[Message ntfy du lundi] --> B{Quel hôte ?}
    B -->|pve| P[Proxmox VE : sauvegarde, full-upgrade, arrêt des guests si noyau]
    B -->|docker, pi, flip, pangolin, newt-lxc, demo-planning| D{Quoi attend ?}
    D -->|Docker seul| E[Docker seul : un hôte à la fois, Pangolin en dernier]
    D -->|Noyau ou paquets| F[apt full-upgrade, reboot si noyau]
    B -->|NAS| N[Interface UGOS, puis nas.yml]
```

## Ce qui prévient

`update-notify.timer` (rôle `update_notify`) passe chaque lundi matin, un hôte après l'autre (le timer ajoute jusqu'à un quart d'heure au hasard).

| Hôte | Playbook | Heure | Moniteur Uptime Kuma |
|---|---|---|---|
| `pve` (Proxmox VE) | `pve.yml` (à la main) | 08:00 | « Mises à jour Proxmox » |
| `docker` (VM docker) | `docker.yml` | 08:30 | « Mises à jour VM docker » |
| `pi` | `pi.yml` | 08:45 | « Mises à jour Raspberry Pi » |
| `flip` | `flip.yml` | 09:00 | « Mises à jour flip » |
| `pangolin` | `pangolin.yaml` | 09:15 | « Mises à jour Pangolin » |
| `newt-lxc` (LXC newt) | `lxc.yml` (à la main) | 09:30 | « Mises à jour LXC newt » |
| `demo-planning` (VPS netcup) | `demo-planning.yml` (à la main) | 09:45 | aucun pour l'instant : un vérificateur mort ne se voit pas |

- Il écrit la liste au journal de l'hôte et pousse son résumé au moniteur (`tofu/pangolin_config/cron_updates.tf`, intervalle de 15 jours). Il ne publie rien sur ntfy.
- Un seul message par semaine pour tous les hôtes, « Mises à jour en attente » (topic `scripts`), le lundi à 10:15 : règle `updates-pending` du rôle `log_alerts`, qui lit ces résumés dans VictoriaLogs. Une ligne par hôte où quelque chose attend : `<hôte> : N mises à jour, S de sécurité`. Les hôtes à jour n'y sont pas ; aucun message si tous le sont. `<hôte> : aucun bilan reçu` : hôte éteint, ou ses journaux n'arrivent plus.
- La ligne ajoute `Docker en attente` quand `docker-ce` ou `containerd.io` attend (tous les conteneurs redémarreront ; pas pour `docker-ce-cli` ni les plugins), `noyau … en attente de redémarrage` quand un noyau plus récent que celui qui tourne est installé, et `K paquet(s) à retirer` pour ce que dist-upgrade retirerait.
- La liste détaillée (sécurité, puis Docker (`docker-ce`, `containerd.io`, plugins), Proxmox et noyaux, puis le reste) : `sudo journalctl -u update-notify.service` sur l'hôte (sans `sudo` sur pve).
- Rien n'est installé : `apt-get update` puis une simulation (`apt-get -s dist-upgrade`). Tout à jour : le moniteur reçoit « à jour ».
- Sur les hôtes à `unattended-upgrades`, une mise à jour de sécurité listée le lundi est en général installée la nuit suivante : relancer le vérificateur le lendemain avant de s'en occuper à la main.
- Rien ne prévient pour le NAS : UGOS n'a pas d'apt, et ni son interface (API à session, mot de passe chiffré, double authentification possible) ni Ugreen (aucun flux de versions public) ne disent sans compte si une mise à jour attend. Les mises à jour se regardent dans l'interface (section « NAS Ugreen »).

### Moniteur rouge

Le vérificateur ne passe plus ou échoue (message du push) :

- `apt-get update en échec` : miroir, ou verrou des listes tenu par `pve-daily-update` ou `apt-daily`.
- Aucun battement : hôte éteint deux lundis, timer arrêté.

1. Sur l'hôte, regarder l'unité :
   ```bash
   systemctl status update-notify.timer update-notify.service
   sudo journalctl -u update-notify.service -n 50 --no-pager   # sudo : sylvain n'est pas dans adm
   ```
2. Lancer un passage tout de suite (root sur pve, sans sudo) :
   ```bash
   sudo systemctl start update-notify.service   # un passage tout de suite (root sur pve, sans sudo)
   ```
3. Unités absentes : rejouer le playbook de l'hôte avec `--tags update_notify`.

## VM docker, Pi, flip, Pangolin, LXC newt et demo-planning

Toujours de jour et à la main, jamais pendant les sauvegardes (borgmatic à 01:00) ni pendant la fenêtre de redémarrage d'`unattended-upgrades` (04:00 à 05:30 selon l'hôte). Ce qui tombe pendant la mise à jour :

- **VM docker** (`mise run ssh`) : avec Docker, toutes les applis de `docker.yml`, Homepage, Beszel et VictoriaLogs compris (moniteurs Uptime Kuma rouges, attendu). Avec un noyau, pareil au redémarrage.
- **Pi** (`mise run ssh_pi`) : Immich et le premier résolveur DNS du LAN (Blocky ; le second, sur le LXC newt, prend le relais).
- **flip** (`mise run ssh_flip`, rebond par Pangolin) : le **planning de production** (et son Keycloak), Promptoramix et OpenPost. À faire hors des périodes où le planning sert (événement en cours, collecte des disponibilités ouverte).
- **Pangolin** (`ssh sylvain@pangolin.sylvain.cloud`) : **toutes les applis publiques** (Traefik, Pangolin et le Newt de chaque site passent par lui), la sortie Internet de flip (NAT) et l'accès distant à la maison, donc la CI. Ne rien merger qui déploie pendant ce temps. Le faire depuis le LAN ou avec une console Hetzner sous la main.
- **demo-planning** (`mise run ssh_demo`, rebond par Pangolin) : les démos publiques de Flip Planning (`demo-planning.sylvain.dev`) et d'Ardoise (`demo-ardoise.sylvain.dev`), et Guestroll. Jamais un jour d'événement Guestroll : un `dockerd` redémarré coupe les envois de photos en cours.
- **LXC newt** (`ssh sylvain@192.168.1.200`) : le Newt du site `proxmox-lxc` (la CI et les ressources privées du LAN passent par lui : ne rien merger qui déploie) et le second Blocky (le Pi prend le relais). Son redémarrage automatique est à 04:45 (`unattended-upgrades`, juste avant la VM docker). Ses connexions sonnent toutes sur Telegram (aucune clé connue), la tienne aussi.

### Avant

1. Lire la liste du message ntfy, puis sur l'hôte :
   ```bash
   sudo apt update && apt list --upgradable
   ```
2. Pour `docker-ce` : lire les notes de version de Docker Engine (une majeure 29.x vers 30.x en particulier). Une version majeure de Debian n'est **pas** cette procédure.
3. Vérifier que les sauvegardes de la nuit sont vertes (moniteurs de sauvegarde Uptime Kuma). Pour Pangolin, vérifier que l'image Hetzner du jour existe (`backups = true`, `tofu/pangolin/pangolin.tf`).

### Appliquer

1. Lancer la mise à jour :
   ```bash
   sudo apt full-upgrade
   ```
2. Relire ce qu'apt propose de **retirer**.
3. Avec `docker-ce` ou `containerd.io`, `dockerd` redémarre pendant l'installation. Ce qui relance les applis :
   - sur les hôtes à `dc@`, les unités `dc@` (attente bornée du démon, puis `docker compose up`) ;
   - sur Pangolin, la restart policy de la stack, puis un drop-in de `docker.service` qui démarre gerbil et Traefik (Docker ne relance pas un conteneur dont le démarrage a échoué à l'ouverture du démon, [incident](../incidents/pangolin-traefik-reste-arrete.md)).
4. Avec un noyau, redémarrer (sinon `unattended-upgrades` le fera la nuit suivante, à l'heure de l'hôte) :
   ```bash
   sudo reboot
   ```

### Docker seul

Le cas courant : `unattended-upgrades` a pris le reste, seul Docker attend (les versions installées diffèrent d'un hôte à l'autre : `docker --version` et le message ntfy du lundi). Pas automatique, exprès : `live-restore` est coupé ([container-hardening.md](../conventions/container-hardening.md)), donc chaque mise à jour de `docker-ce` ou `containerd.io` coupe toutes les applis de l'hôte.

1. Monter Docker seul, un hôte à la fois, de jour :
   ```bash
   sudo apt install --only-upgrade 'docker-*' 'containerd*'
   ```
2. Ordre, du moins gênant au plus gênant : Pi (le second Blocky prend le relais), demo-planning (hors jour d'événement Guestroll), flip (hors période d'usage du planning), VM docker, Pangolin en dernier et depuis le LAN.
3. Vérifier « Après » sur un hôte avant de passer au suivant.

Sur Pangolin, **regarder Traefik tout de suite** : gerbil et Traefik doivent être « Up ».

```bash
docker ps --format '{{.Names}}\t{{.Status}}' | grep -E 'traefik|gerbil'
```

Le drop-in `docker.service.d/pangolin.conf` est censé les relancer. S'il ne l'a pas fait :

```bash
docker start pangolin gerbil traefik crowdsec   # dans cet ordre : Traefik vit dans l'espace réseau de gerbil
sudo journalctl -u docker --since '-10min' | grep 'failed to start'   # la cause, à garder
```

`systemctl restart pangolin` ne vaut que si `docker start` échoue : il recrée toute la pile (coupure le temps que Pangolin redevienne sain).

### Après

1. Contrôler les conteneurs et les unités :
   ```bash
   docker ps --format '{{.Names}}\t{{.Status}}' | sort   # tout « Up » (Pangolin : pangolin, gerbil, traefik, crowdsec)
   systemctl --user list-units 'dc@*' --state=failed     # vide (pas sur Pangolin)
   sudo systemctl start update-notify.service && sudo journalctl -u update-notify.service -n 5 --no-pager
   ```
2. Les moniteurs Uptime Kuma de l'hôte (demo-planning n'en a pas pour son vérificateur) reviennent au vert, l'agent Beszel remonte, et le dernier `update-notify` pousse « à jour ».
3. Après Pangolin : Traefik tourne (`docker ps` ci-dessus, `curl -sI https://hall.sylvain.cloud` répond), une appli publique au hasard répond, et `flip` (Beszel, planning) est revenu, sa sortie Internet passant par Pangolin.

## Proxmox VE

Une demi-heure, en soirée hors du job vzdump de 21:00 (`tofu/proxmox/backup.tf`) et hors de la nuit (borgmatic de la VM docker, `pve-daily-update`). Pendant le redémarrage, toutes les applis de la VM docker tombent (moniteurs Uptime Kuma rouges, attendu) et la CI ne joint plus la maison (elle passe par le LXC newt) : ne rien merger qui déploie pendant ce temps.

### Avant

1. Lire la liste du message ntfy, puis sur l'hôte :
   ```bash
   ssh root@192.168.1.26
   apt update && apt list --upgradable
   pveversion -v | head -5
   ```
2. Un saut de version mineure de `pve-manager` ou de `proxmox-kernel-*` : lire les notes de version de Proxmox VE (« Known issues ») avant. Une version majeure (Proxmox 9 vers 10) n'est **pas** cette procédure : elle a son guide de migration (`pveNtoN+1` et son vérificateur).
3. Faire une sauvegarde fraîche des deux guests sur le NAS, en plus de celle de 21:00 :
   ```bash
   qm list && pct list               # ids de la VM docker et du LXC newt
   vzdump <id VM docker> <id LXC newt> --storage nas-backup --mode snapshot --compress zstd
   ```
   Le storage garde 2 archives par guest (`vzdump_keep_last`) : celle-ci pousse dehors la plus ancienne. Le NAS doit être allumé et `nas-backup` actif (`pvesm status`).

### Appliquer

1. Toujours `full-upgrade`, jamais `apt upgrade` (Proxmox ajoute et retire des paquets d'une version à l'autre ; `upgrade` laisse l'hôte entre deux) :
   ```bash
   apt full-upgrade
   ```
2. Relire ce qu'apt propose de **retirer** : `proxmox-ve` ou `pve-manager` dans la liste, c'est un dépôt mal réglé, répondre non.
3. Sans noyau ni `pve-qemu-kvm` dans la liste : pas de redémarrage (les démons `pve*` sont redémarrés par leurs paquets). Passer à « Après ».
4. Avec `pve-qemu-kvm` seul : la VM docker tourne sur l'ancien QEMU tant qu'elle n'est pas arrêtée puis relancée (un `reboot` dans la VM ne suffit pas) :
   ```bash
   qm shutdown <id> --timeout 300 && qm start <id>
   ```
5. Avec un noyau : arrêter les guests dans l'ordre, la VM docker d'abord (ses applis), le LXC newt en dernier (il donne l'accès distant), puis redémarrer l'hôte :
   ```bash
   qm shutdown <id VM docker> --timeout 300   # arrêt propre par l'agent QEMU
   pct shutdown <id LXC newt> --timeout 60
   reboot
   ```
   Au démarrage, `onboot: 1` relance les deux (le LXC en `order=3`, une minute d'attente, `tofu/proxmox/proxmox_newt_lxc.tf`).

### Après

1. Contrôler l'hôte :
   ```bash
   pveversion                     # running kernel = le noyau installé
   qm list && pct list            # VM docker et LXC newt « running »
   pvesm status                   # nas-backup actif
   apt autoremove --purge         # vieux noyaux (garder le courant et le précédent)
   systemctl start update-notify.service && journalctl -u update-notify.service -n 5 --no-pager
   ```
2. Les moniteurs Uptime Kuma reviennent au vert (quelques minutes, le temps des `dc@`) et l'agent Beszel `pve` remonte.
3. Le dernier `update-notify` pousse « à jour » à son moniteur (ou seulement ce qui reste).

En cas de problème au démarrage :

- le noyau précédent reste dans le menu GRUB (console de l'hôte) ;
- une VM docker qui ne repart pas se restaure depuis la sauvegarde vzdump faite avant (`qmrestore`, interface de Proxmox, storage `nas-backup`).

## NAS Ugreen (UGOS Pro)

Le NAS redémarre pendant la mise à jour (une dizaine de minutes). Jellyfin et l'interface d'UGOS tombent, le site Pangolin `nas` est hors ligne. Éviter 21:00-22:00 (vzdump vers le NAS) et 02:30 (borgmatic du NAS).

### Avant

1. Ouvrir Panneau de configuration > Mise à jour et restauration : lire la version proposée et ses notes. Une version 1.x vers 2.x, ou des notes qui touchent Docker, NFS ou le nginx de l'interface : attendre quelques jours les retours (forums, mariushosting.com).
2. Prendre un instantané des dossiers partagés `docker` (composes, configuration et base de Jellyfin, borgmatic, certificats de `nas_proxy`) et `media`, dans Gestionnaire de stockage > Instantanés. La sauvegarde borg de Jellyfin (02:30) couvre sa configuration, pas les médias.
3. Vérifier que rien ne tourne : pas de vzdump en cours (interface Proxmox, Tâches), et :
   ```bash
   ssh sylvain@192.168.1.137 systemctl is-active borgmatic.service   # inactive
   ```

### Appliquer

1. Mettre à jour dans l'interface, attendre le redémarrage, se reconnecter.

### Après

1. Rejouer le playbook, depuis `ansible/`. Une mise à jour d'UGOS peut recocher sa redirection HTTPS (le nginx d'UGOS reprend alors le 443 de l'hôte), réécrire `/etc/nfs.json` ou effacer ce qui est posé dans `/etc` (unités `dc@`, timers). Le playbook repose tout et vérifie le 443 :
   ```bash
   ansible-playbook nas.yml --check --diff   # relire
   ansible-playbook nas.yml
   ```
2. Si le playbook échoue en disant que le 443 est tenu par nginx : décocher « rediriger HTTP/HTTPS vers le port HTTPS de l'interface » dans l'interface d'UGOS. Le relais `nas-proxy-443` reprend le port dans la minute ([Le NAS : privé partout](../architecture.md#le-nas-prive-partout)).
3. Si c'est l'inverse (le relais a pris le 443 avant nginx et l'interface d'UGOS ne répond plus) : en SSH, `docker stop nas-proxy-443`, redémarrer nginx, décocher la case, `docker start nas-proxy-443`.
4. Vérifier :
   - `https://media.sylvain.cloud` et `https://nas.sylvain.cloud` répondent sans port en LAN ;
   - depuis l'hôte Proxmox, `showmount -e 192.168.1.137` montre l'export `/volume1/pve-backup` vers cet hôte ;
   - le moniteur « Certificats NAS » et l'agent Beszel `nas` sont au vert.
5. Relire les réglages d'UGOS ci-dessous : une mise à jour ou un redémarrage peut les remettre à leur valeur d'usine.

### Réglages d'UGOS posés à la main

Hors Ansible : faits dans l'interface.

| Réglage | Valeur | Contrôle en SSH |
|---|---|---|
| Pare-feu | tout depuis `192.168.1.0/24` (LAN) et `172.16.0.0/12` (réseaux Docker) ; 22, 80, 443, 8443 et 5443 ouverts à toute source, IPv6 comprise (accepté) ; refus du reste | `sudo iptables -S UG_INPUT` |
| Signature SMB | obligatoire | `sudo testparm -s` affiche `server signing = required` |
| Exports NFS | `/volume1/pve-backup` vers l'hôte Proxmox seul | `sudo exportfs -v` |

Les réseaux Docker (`172.16.0.0/12`) sont dans la règle : sans eux, les conteneurs ne sortent plus que vers 22/80/443/8443.

Acceptés faute de réglage dans l'interface :

- SMB2 et SMB3 vont ensemble, pas de minimum SMB3 ;
- NFS v3, v4, v4.1 et v4.2 tous actifs (limités au LAN par le pare-feu) ;
- l'interface ne propose aucune mise à jour alors que la base Debian a des paquets en attente : seul Ugreen les livre, pas d'`apt upgrade` à la main, qui casserait UGOS.

## Prévention

- Ne pas ajouter d'`unattended-upgrades` sur l'hôte Proxmox : il installerait `pve-*` ou un noyau VM allumées, sans redémarrage, et masquerait l'alerte.
- Ne pas ouvrir `unattended-upgrades` au dépôt de Docker (`security_unattended_extra_origins`) : `dockerd` redémarrerait la nuit, avec toutes les applis, sans personne pour vérifier qu'elles reviennent.
- Le moniteur du vérificateur tolère un lundi manqué, pas deux : un hôte éteint plus de deux semaines le met au rouge, attendu.
