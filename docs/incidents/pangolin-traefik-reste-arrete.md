# Pangolin : Traefik resté arrêté après une mise à jour de Docker

## Symptôme

Le **12/11/2026 à 15:29**, `sudo apt install --only-upgrade docker-ce` sur la
VM Pangolin (le démon Docker redémarre). Tous les conteneurs sont revenus sauf
Traefik, resté `Exited (0)` : **aucun site public pendant 4 minutes**, jusqu'à
un `docker start traefik` à la main. Le journal de Traefik s'arrête sur son
arrêt propre (« I have to go… », code 0).

## Cause

Établi : Traefik a `restart: unless-stopped` et `network_mode: service:gerbil`. À l'ouverture du démon, Docker relance les conteneurs à restart policy un par un (`daemon/daemon.go`) ; un démarrage qui échoue là est seulement journalisé, le conteneur reste `Exited` et la restart policy ne le reprend pas. Sur un banc local (Docker 29.9.3), un port de gerbil occupé fait échouer gerbil puis Traefik, et rien ne les relance.

Pas établi : pourquoi Traefik, ce jour-là, n'a pas démarré (vingt redémarrages du démon sur le banc, en 28.5.2 et 29.9.3, l'ont toujours vu repartir). Pistes : une course entre gerbil et Traefik dans `restore`, ou un échec propre à ce soir-là. Le journal de `docker.service` de la VM, relu le 25/12/2026 (`journalctl -u docker.service --since "2026-11-12 15:25"`), ne dit rien : pas de ligne « failed to start » ni d'erreur sur Traefik, seulement l'arrêt du démon (15:29:24, deux conteneurs tués après 10 s), la restauration des conteneurs à 15:29:34, le réseau de gerbil à 15:29:37 et « Daemon has completed initialization » à 15:29:38. Aucune ligne de Traefik n'y figure du tout. Ce n'est ni `restart: always` (même chemin de restauration) ni un arrêt jugé « voulu » (Docker ne marque un conteneur « arrêté à la main » que hors arrêt du démon).

## Ce qui a manqué

- Rien ne relançait Traefik après le démon : `pangolin.service` est un oneshot
  `Wants=docker.service` (pas `Requires=`, exprès : un `Requires=` arrêtait la
  pile avec le démon et rien ne la relançait), donc ne rejoue pas `compose up`
  au retour de Docker. Les hôtes `dc@` n'ont pas ce trou : leur `up` est en
  `Restart=always`.
- Le runbook de mise à jour ne demandait pas de vérifier Traefik sur Pangolin.

## Action

- Rôle `pangolin` : drop-in `docker.service.d/pangolin.conf`,
  `ExecStartPost=-docker start pangolin gerbil traefik crowdsec`. Après chaque démarrage du démon
  (mise à jour, redémarrage, boot), ce qui n'est pas lancé l'est. Aucun
  conteneur recréé au déploiement.
- [mises-a-jour-hotes.md](../runbooks/mises-a-jour-hotes.md) : vérifier Traefik
  après Docker sur Pangolin, commande de relance.
- Le journal de docker.service du 12/11 a été relu (25/12/2026) : il ne donne
  pas la cause exacte. Version de `docker-ce` (`/var/log/dpkg.log.1`) : 29.9.2
  vers 29.9.3, à 15:29:18 ; le démon a ensuite tourné en 29.9.3, la version du
  banc local.

Vérifié le 2026-12-07 : le `ExecStartPost` est en place (`docker-pangolin.conf.j2`). Journal et version retrouvés sur la VM le 25/12/2026.

Sources : `ansible/roles/pangolin/templates/pangolin.service.j2`, `compose.yaml`,
`docker-pangolin.conf.j2` ; moby `daemon/daemon.go`, `daemon/kill.go`,
`daemon/container.go` (tags 28.5.2 et 29.9.3).
