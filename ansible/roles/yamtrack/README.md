# yamtrack

[Yamtrack](https://github.com/FuzzyGrim/Yamtrack) (AGPL-3.0, 0.26.3, publiée
le 2026-08-23) sur **https://yamtrack.sylvain.cloud** : suivi de films, séries
(saison par saison), animés, mangas, jeux, livres, comics et jeux de société.
VM docker, `dc@yamtrack`, deux conteneurs : `yamtrack` (nginx, gunicorn et
celery sous supervisord, sur `newt` et sur le réseau interne `yamtrack`) et
`yamtrack-redis` (réseau interne seulement). Derrière le SSO de Pangolin (rôle
`yamtrack`, sans membre direct : l'accès vient du groupe Pocket ID `yamtrack`),
puis le compte propre à Yamtrack. Amont actif (dernier envoi le jour de l'ajout).

## Premier compte

L'inscription est fermée (`REGISTRATION=False`, `yamtrack_registration_enabled:
false`). Pour créer un compte (le premier, puis chaque suivant) :

1. `ansible-playbook docker.yml --tags yamtrack -e yamtrack_registration_enabled=true`
2. « Register » sur `https://yamtrack.sylvain.cloud` (derrière le SSO).
3. Le même passage sans le `-e`, qui referme l'inscription.

Tant qu'aucun compte n'existe, la table `users_user` est vide et le test de
restauration (`.github/restore-test/apps.json`) échoue à la première nuit : le
faire avant. De même la copie SQLite n'existe qu'après le premier démarrage
(migrations) : elle entre dans la configuration borgmatic au passage suivant du
rôle, et le test échoue « aucun dump ni copie sqlite » d'ici là.

Pas de clé SOPS : `SECRET` (clé Django) est dérivé de `app_secrets_seed`
(`backup_passphrase` par défaut ; `-yamtrack-secret`), l'image en a une par défaut, publique. Les clés des
sources de métadonnées (TMDB, MyAnimeList, IGDB, Hardcover, ComicVine) sont
celles que l'image fournit par défaut, partagées : elles ont des limites de
débit basses (IGDB surtout). Aucune n'est posée ici ; en cas de refus, créer sa
clé chez la source et l'ajouter comme clé SOPS lue par `env.j2`.

## Connexion à Jellyfin (privée, LAN seulement)

Yamtrack marque comme vu ce que Jellyfin lit : le greffon Webhook de Jellyfin
poste à chaque début et fin de lecture sur `/webhook/jellyfin/<jeton>`
(`jeton` : celui du compte, `users_user.token`). Le POST part du NAS, sans
session : il ne passe donc **pas** par Pangolin (ni SSO ni règle pays) et
**aucun chemin public n'est ouvert**.

Le chemin : un second conteneur du projet, `yamtrack-webhook` (nginx, activé
par `yamtrack_webhook_enabled`, vrai dans `host_vars/docker`), publie
`<IP LAN de la VM>:8787` et ne relaie que `POST /webhook/jellyfin/<jeton>`
vers l'appli (le reste : 404, 403 hors POST), pour la seule IP du NAS
(`yamtrack_webhook_allowed_ip`, 403 pour toute autre). Docker contourne ufw
pour un port publié : le filtre est celui de nginx, pas de ufw. Pas de journal
d'accès (l'URL porte le jeton) et seules les erreurs critiques de nginx sortent
(les autres recopient la ligne de requête). Mais le nginx interne de l'image de
Yamtrack, lui, écrit chaque requête sur la sortie du conteneur, jeton compris :
il reste dans `docker logs yamtrack`, et l'agent de journaux le masque avant
l'envoi à VictoriaLogs (`log_agent_redactions`, `/webhook/jellyfin/***`). En
clair sur le LAN, comme Jellystat vers
Jellyfin. Risque restant : une machine du LAN qui usurpe l'IP du NAS et
devine un jeton (24 octets aléatoires) pourrait marquer des titres comme vus ;
rien d'autre n'est joignable par là.

Ce que l'appli attend (code de la 0.26.3, `integrations/webhooks/`) :
`Event` (`Play` ou `Stop` toujours traités ; `MarkPlayed` et `MarkUnplayed`
seulement si cochés dans Réglages, Intégrations, et `MarkUnplayed` **supprime**
le titre de Yamtrack), `Item.Type` (`Movie` ou `Episode`),
`Item.ProviderIds` (`Tmdb`, `Imdb`, `Tvdb` : un film passe par Tmdb ou Imdb, un
épisode par l'identifiant d'épisode Tvdb, sinon Imdb), `Item.UserData.Played`
et, pour un épisode, `SeriesName`, `ParentIndexNumber`, `IndexNumber`. Le compte
est celui du jeton : **un jeton par personne**, donc une destination du greffon
par personne, filtrée sur son utilisateur Jellyfin.

Le greffon (« Webhook », catalogue officiel, 22.0.0.0 pour Jellyfin 12) et ses
destinations se règlent dans Jellyfin, pas par le rôle jellyfin : chaque
destination porte le jeton de quelqu'un et le filtre de l'identifiant interne
de son utilisateur Jellyfin, deux données qui n'existent ni dans le dépôt ni
avant la première connexion. Jeton compris, la configuration vit dans
`config/plugins/configurations/` de Jellyfin, sauvegardé par Borg. Étapes :

1. Jellyfin : Tableau de bord, Greffons, Catalogue, « Webhook » (Administration),
   installer, redémarrer Jellyfin. Vérifier que les bibliothèques utilisent
   TMDb et TheTVDB comme sources de métadonnées (sinon les identifiants
   manquent dans la charge).
2. Yamtrack, avec le compte de la personne : Réglages, Intégrations. Copier le
   jeton (laisser « MarkUnplayed » décoché : il supprime des titres).
3. Jellyfin : Greffons, Webhook, « Add Generic Destination » :
   - Webhook Name : `Yamtrack <prénom>` ;
   - Webhook Url : `http://<IP LAN de la VM>:8787/webhook/jellyfin/<jeton>`
     (pas l'adresse https affichée par Yamtrack : elle est publique) ;
   - Notification Type : Playback Start et Playback Stop seulement ;
   - User Filter : l'utilisateur Jellyfin de cette personne seulement ;
   - Item Type : Movies, Episodes ;
   - Template : le modèle JSON de la page Intégrations de Yamtrack (onglet
     Jellyfin, « Official Webhook Plugin »), tel quel.
4. Recommencer 2 et 3 pour chaque personne du foyer (jeton et filtre distincts).
5. Essai : lire un film jusqu'au bout avec ce compte, puis le voir « Completed »
   dans Yamtrack. Un POST refusé laisse une ligne dans le journal de Jellyfin.

Le modèle fourni par Yamtrack ne rend que `Play` et `Stop` : « marqué comme vu à
la main dans Jellyfin » n'arrive pas par ce modèle (la case MarkPlayed ne sert
que le greffon non officiel). Un titre est vu dès que la lecture va au bout
(`PlayedToCompletion`).

Rien d'autre n'est ouvert : l'import ponctuel depuis Trakt, Simkl, MyAnimeList,
AniList ou Kitsu et l'export CSV n'ont pas besoin de ce chemin. Sans
`yamtrack_webhook_enabled`, ni conteneur ni port.

## Sauvegarde

Borgmatic par le modèle partagé : `db/` (la base SQLite `db.sqlite3` est
copiée par `sqlite3 .backup` dans le dossier de staging archivé, sa copie
vivante exclue de l'archive ; jamais le `sqlite_databases` de borgmatic),
`compose.yaml` et `.env` (`SECRET`). Redis n'est qu'un cache et la file de
Celery : sans volume, hors sauvegarde. Moniteur « Backup Yamtrack », test de
restauration (table `users_user`).

## Durcissement

L'image démarre en root : son entrypoint lance les migrations, remappe son
compte `abc` sur `PUID`/`PGID` (ceux de l'utilisateur de déploiement, dans le
`.env`), fait un `chown` de `db/` et supervisord lance gunicorn et celery sous
`abc`. Pas de `user:` ni de lecture seule (l'entrypoint réécrit `/etc/passwd`
et `/etc/group`) ; en revanche `cap_drop: ALL` avec six capacités rendues,
essayées en local sous podman et suffisantes : `CHOWN` et `FOWNER` (chown de
`db/`), `DAC_OVERRIDE`, `SETUID` et `SETGID` (usermod, supervisord), `KILL`
(supervisord arrête gunicorn et celery). `no-new-privileges` partout. Essayé en
local (podman, mêmes options, Redis 8.2) : migrations passées, `GET /health/`
(base, cache, Redis, ping Celery) répond 200, la page de connexion 200,
processus gunicorn, celery et nginx sous `abc`.

Le premier démarrage applique de nombreuses migrations (plus d'une minute en local, sur
un disque rapide) : `start_period: 180s` au healthcheck, à surveiller au
premier déploiement sur le disque de la VM.

`mem_limit` : 1g pour l'appli (~370 Mio mesurés en local après les migrations,
un worker celery par cœur, la VM en a 3) et 128m pour Redis (~24 Mio). Valeurs
prudentes, **à remesurer** (`memory.peak`, rapport `mem_report`).

## Non vérifié

Le déploiement réel, une inscription et un parcours dans un navigateur, le
comportement derrière Pangolin (`URLS` règle CSRF et `ALLOWED_HOSTS`), la copie
SQLite par borgmatic sur le Storage Box, l'écriture de la base par `abc`
(uid de l'hôte) sur le bind mount `db/` de la VM (essayé seulement en espace
de noms utilisateur de podman).

Le webhook : la conf nginx est essayée en local (podman : POST relayé avec le
Host public, GET 403, autre chemin 404, autre IP source 403), pas le trajet réel
NAS vers VM : IP source vue par nginx derrière le NAT de Docker, installation
et réglage du greffon sous Jellyfin 12.4, identifiants TMDb/TVDB réellement
présents dans la charge.

## Connexion par Pocket ID

Client `yamtrack` de `tofu/pangolin_config/pocket_id.tf` (groupe `yamtrack`).
Les `yamtrack_oidc_*` de `defaults/main.yml` lisent les sorties Tofu ; tant
qu'elles manquent, rien n'est rendu. allauth `openid_connect`, fournisseur
`pocket-id`, PKCE. Pas de liaison automatique : se connecter par mot de passe,
puis Réglages, Comptes, « Manage Account Connections », Pocket ID.
`REGISTRATION=False` (adaptateur `NoNewUsersAccountAdapter`) ferme aussi
l'inscription par OIDC. Le mot de passe reste.
