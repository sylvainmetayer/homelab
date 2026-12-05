# guestroll

[Guestroll](https://achedon12.github.io/guestroll/) (v0.6.2, MIT) sur
**https://guestroll.sylvain.cloud** : partage de photos d'événement par QR
code. Les invités scannent le code, leur appareil photo s'ouvre dans le
navigateur, et leurs photos, vidéos et mots du livre d'or arrivent dans
l'album privé de l'organisateur. Ni appli ni compte pour eux.

VM docker, `dc@guestroll`, un seul conteneur `guestroll` (Next.js, Node 22,
sharp), base SQLite et fichiers sous `./data`, réseau `newt`. Il tourne sous
l'utilisateur du déploiement, sans aucune capacité : lancé ainsi, l'entrypoint
de l'image ne fait ni `chown` ni `su-exec`.

Projet jeune (v0.1.0 à v0.6.2 en quelques mois) : Renovate propose les
versions, jamais d'automerge (image de `path_bypass_images.json`), et une
montée migre la base au démarrage, sans retour arrière autre que la
sauvegarde.

## Qui passe où

| Qui | Chemin | Ce qui garde |
|---|---|---|
| Invités | `/e/<slug>` (QR code), `/g/<token>` (lien de galerie) et leurs appels | **sans SSO, de tout pays** : ACCEPT de `website_guestroll.tf` (`guestroll_guest_paths`). Le slug (8 caractères au hasard, ~40 bits) est la clé de l'événement ; code d'accès en option ; chaque photo revérifie le cookie de l'invité |
| Le foyer | `/admin` et `/api/admin/*` | mur SSO de Pangolin (rôle `guestroll`, FR et DE), puis le login de Guestroll : bouton « Pocket ID » ou compte local |

Un QR code qui a fuité : Admin, événement, « Nouveau lien » (`rotate`) donne
un nouveau slug, l'ancien répond 404. Un événement sensible : lui mettre un
code d'accès.

Ajouter un chemin ouvert, ou monter l'image : relire les sources nommées dans
`tofu/pangolin_config/path_bypass_images.json` (`reread`) à la nouvelle
version, avant de merger la PR de Renovate.

## Premier démarrage

1. `tofu/pangolin_config` (skill `pangolin-config-plan`) : ressource, cible,
   règles de chemin, moniteurs, client OIDC `guestroll`. Puis
   `ansible-playbook docker.yml --tags guestroll` (la CI le fait au merge,
   mais avant l'apply : sans les sorties Tofu, ni OIDC ni URL de push ; le
   relancer après).
2. Dans Pocket ID, ajouter au groupe `guestroll` les personnes du foyer qui
   organisent (il ouvre à la fois le mur Pangolin et le client OIDC).
3. Ouvrir https://guestroll.sylvain.cloud/admin et se connecter avec le
   **compte local** `admin` (mot de passe : plus bas). C'est le propriétaire.
   Dans Réglages, Compte, « Lier » son identité Pocket ID : les connexions
   suivantes passent par le bouton « Pocket ID ».
4. Une autre personne du groupe qui clique « Pocket ID » pour la première
   fois reçoit un compte **organisateur sans événement**
   (`OIDC_AUTO_CREATE`) : le propriétaire lui confie des événements, ou la
   passe propriétaire, dans Réglages, Équipe.
5. `ansible-playbook docker.yml --tags homepage` pour le lien sur Homepage.

## Connexion par Pocket ID

Client `guestroll` de `tofu/pangolin_config/pocket_id.tf`, lu par les défauts
du rôle (`terraform_outputs`), rendu dans `.env` seulement quand les sorties
existent. Rappel `https://guestroll.sylvain.cloud/api/admin/oidc/callback`
(construit depuis `PUBLIC_URL`), PKCE S256, portées `openid email profile`.

- Guestroll ne lit **aucun groupe** : le groupe Pocket ID ferme l'accès, les
  rôles (propriétaire, organisateur) se règlent dans l'appli.
- **Jamais de liaison par e-mail** (`OIDC_LINK_BY_EMAIL=false`) : un compte
  existant se lie depuis sa page « Compte », connecté, mot de passe
  redemandé. Le lien est `(émetteur, sub)`.
- La double authentification de Guestroll, si un compte l'active, reste
  demandée après Pocket ID.

## Secours : le compte local

Le login local ne se ferme pas (pas de réglage pour ça). Le compte `admin` est
recalé à chaque démarrage sur `ADMIN_PASSWORD` et remis propriétaire : son mot
de passe ne se change pas dans l'interface. Il est dérivé de
`app_secrets_seed` (ADR 0034), sans clé SOPS ; le lire sur l'hôte :

```bash
ssh docker 'grep ^ADMIN_PASSWORD= /opt/apps/guestroll/.env'
```

Le mur Pangolin reste devant `/admin` : Pocket ID en panne, on y entre par le
compte interne de l'organisation (`docs/runbooks/pocket-id.md`, « Secours »).

`SESSION_SECRET` est dérivé de la même graine : la tourner déconnecte tout le
monde, invités compris (leurs envois restent, ils ne peuvent plus retirer les
leurs). Voir `docs/runbooks/rotation-des-secrets.md`.

## Ce qui sort, ce qui ne sort pas

- Rien par défaut : pas de SMTP (`SMTP_HOST` absent), vérification des mises
  à jour coupée (`UPDATE_CHECK=false`), pas de conteneur « updater » (il
  monterait le socket Docker), télémétrie Next.js coupée dans l'image.
- Réglables **dans l'interface** par un propriétaire, donc dans la base :
  SMTP, webhooks (ntfy, Discord, Slack, JSON), export WebDAV, sauvegardes
  internes. Les adresses privées sont refusées (`WEBHOOK_ALLOW_PRIVATE` et
  `CLOUD_ALLOW_PRIVATE` à false) : rien ne vise les autres conteneurs du
  réseau `newt`. Pour un courriel, reprendre le compte Infomaniak des autres
  applis (`pangolin_smtp_*`) en variables `SMTP_*` plutôt que dans la base.
- **Copie d'exercice** (`drill_mode`) : `SCHEDULER_INTERVAL_SECONDS=0` coupe
  les tâches de fond, donc la file des courriels et des webhooks d'une base
  restaurée ; le pare-feu de la copie bloque déjà le SMTP.

## Limites et place disque

- Photo : 25 Mo ; vidéo : 200 Mo et 60 s, gardée telle quelle
  (`guestroll_max_*`). Tout passe par Pangolin puis Newt.
- ~3 Mo par photo d'après l'amont : un mariage de 1 000 photos et quelques
  vidéos pèse plusieurs Gio **sur le disque de la VM**, puis dans Borg.
  Surveiller Beszel pendant un événement ; un album clos s'exporte (zip) puis
  se supprime. Passer à `nas_storage` si l'usage dure
  (`ansible/roles/nas_storage/README.md` : jamais la base SQLite sur NFS).
- `mem_limit: 1g`, pas encore mesuré : à recaler sur `memory.peak` après un
  premier événement (`docs/conventions/resource-limits.md`).

## Sauvegarde

Rôle `borgmatic` (`tasks_from: app.yml`), dépôt `guestroll` : `data/` (photos,
vidéos, logos, messages vocaux), `compose.yaml`, `.env`, et `guestroll.db`
copiée par `VACUUM INTO` (base en WAL), sa copie vivante exclue. Test de
restauration : entrée `guestroll` de `.github/restore-test/apps.json` (table
`accounts`, remplie dès le premier démarrage).

Restaurer : arrêter `dc@guestroll`, remettre `data/` et la copie de la base
sous `data/guestroll.db` (sans `-wal` ni `-shm`), relancer
(`docs/runbooks/sauvegarde-et-restauration.md`).

## Vérifier

```bash
systemctl --user status dc@guestroll
docker compose -f /opt/apps/guestroll/compose.yaml logs --tail 50
docker exec guestroll node -e "fetch('http://127.0.0.1:3000/api/health').then(r => r.text()).then(console.log)"
curl -sI https://guestroll.sylvain.cloud/e/inconnu-aaaaaaaa   # 404 de Guestroll, sans redirection vers le SSO
curl -sI https://guestroll.sylvain.cloud/admin                # redirection vers le mur Pangolin
```

Puis créer un événement de test, scanner son QR code en 4G (hors Wi-Fi de la
maison), envoyer une photo et une vidéo, et vérifier les moniteurs HTTP et
« Backup Guestroll » dans Uptime Kuma.
