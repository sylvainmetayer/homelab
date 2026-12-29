# guestroll

[Guestroll](https://achedon12.github.io/guestroll/) (v1.1.0, MIT) sur
**https://guestroll.sylvain.cloud** : partage de photos d'événement par QR
code. Les invités scannent le code, leur appareil photo s'ouvre dans le
navigateur, et leurs photos, vidéos et mots du livre d'or arrivent dans
l'album privé de l'organisateur. Ni appli ni compte pour eux.

Sur le VPS **demo-planning** (netcup, 2 vCPU, 4 Go), à côté de la démo
publique de Flip Planning ([ADR 0039](../../../docs/adr/0039-guestroll-sur-demo-planning.md)) :
un événement ne dépend ni du courant ni de la fibre de la maison. `dc@guestroll`,
un seul conteneur `guestroll` (Next.js, Node 22, sharp), réseau `newt` de
l'hôte (site Pangolin `demo-planning`). La base SQLite est sous `./data`, les
fichiers (photos, vidéos, logos, messages vocaux) dans un bucket S3 privé
d'OVH (`tofu/guestroll_storage`). Il tourne sous l'utilisateur du déploiement,
sans aucune capacité : lancé ainsi, l'entrypoint de l'image ne fait ni `chown`
ni `su-exec`.

**Jamais déployé par la CI** : `demo-planning.yml` se lance à la main. Un
merge qui touche ce rôle ne change rien sur l'hôte tant que le playbook n'est
pas rejoué (`ansible-playbook demo-planning.yml --tags guestroll`).

Projet jeune (v0.1.0 en octobre, stable depuis la 1.0.0 du 10/12/2026, qui
promet la compatibilité des variables d'environnement, des adresses des QR
codes et des sauvegardes sur toute la 1.x ; les 0.x ne reçoivent plus de
correctifs) : Renovate propose les versions, jamais d'automerge (image de
`path_bypass_images.json`), et une montée migre la base au démarrage, sans
retour arrière autre que la sauvegarde. Une sauvegarde faite par une version
plus récente est refusée à la restauration par une plus ancienne (1.0.0).
Depuis la 0.8.0 un réglage numérique invalide, et depuis la 1.0.0 un
interrupteur qui n'est pas `true`/`false`, `1`/`0`, `yes`/`no` ou `on`/`off`,
arrêtent le serveur au démarrage : relire le `.env` rendu avant de merger.

## Qui passe où

| Qui | Chemin | Ce qui garde |
|---|---|---|
| Invités | `/e/<slug>` (QR code), `/g/<token>` (lien de galerie), `/unsubscribe/<token>` (désinscription des courriels) et leurs appels | **sans SSO, de tout pays** : ACCEPT de `website_guestroll.tf` (`guestroll_guest_paths`). Le slug (8 caractères au hasard, ~40 bits) est la clé de l'événement ; code d'accès en option ; chaque photo revérifie le cookie de l'invité. La désinscription tient à un jeton signé, qui ne retire que cette adresse |
| Le foyer | `/admin` et `/api/admin/*` | mur SSO de Pangolin (rôle `guestroll`, FR et DE), puis le login de Guestroll : bouton « Pocket ID » ou compte local |

Un QR code qui a fuité : Admin, événement, « Nouveau lien » (`rotate`) donne
un nouveau slug, l'ancien répond 404. Un événement sensible : lui mettre un
code d'accès.

Ajouter un chemin ouvert, ou monter l'image : relire les sources nommées dans
`tofu/pangolin_config/path_bypass_images.json` (`reread`) à la nouvelle
version, avant de merger la PR de Renovate.

## Premier démarrage

Tant que SOPS n'a pas le sous-compte Storage Box de l'hôte **et** les deux
clés du bucket, `demo-planning.yml` déploie la démo seule et le dit
(`demo_planning_guestroll_ready`, `host_vars/demo-planning`).

1. **Bucket** : `tofu/guestroll_storage` (son README : jeton OVH à renouveler
   d'abord), puis ses deux sorties dans `secrets/ansible.sops.yaml` :
   `guestroll_bucket_access_key_id`, `guestroll_bucket_secret_access_key`.
2. **Sous-compte Storage Box** : `mise run apply-pangolin` crée celui de
   `demo-planning` ; recopier son entrée de l'output `storage_box_subaccounts`
   dans la clé SOPS `backup_storage_box_subaccounts` (`tofu/pangolin/README.md`).
   Entrées de `secrets/secrets-rotation.yaml`, commit dans `homelab-secrets`,
   montée du sous-module ici.
3. **Pangolin** : `tofu/pangolin_config` (skill `pangolin-config-plan`) :
   ressource, cible sur le site `demo-planning`, règles de chemin, moniteurs,
   client OIDC `guestroll`.
4. **Hôte**, depuis `ansible/` :

   ```bash
   ansible-playbook demo-planning.yml --tags egress,setup    # filtre de sortie (bucket, Storage Box), clé de root, borgmatic
   ansible-playbook backup.yaml                                # pose la clé de root sur le sous-compte
   ansible-playbook demo-planning.yml --tags guestroll         # premier démarrage : guestroll.db est créée
   ansible-playbook demo-planning.yml --tags guestroll         # second passage, conteneur « healthy » : la base est prise par borgmatic
   ```

   Pas `--tags backup` au premier passage : il lancerait aussi le
   `repo-create` de Guestroll, qui échoue tant que `backup.yaml` n'a pas posé
   la clé sur le sous-compte (en-tête de `ansible/backup.yaml`). Le second
   passage de `--tags guestroll` compte : le rôle `borgmatic` ne cherche
   `guestroll.db` qu'au déploiement, et la CI ne rejoue jamais ce playbook.
   Sans lui, la copie vivante de la base part telle quelle dans Borg et le
   test de restauration échoue (« aucun dump ni copie sqlite »).

5. Dans Pocket ID, ajouter au groupe `guestroll` les personnes du foyer qui
   organisent (il ouvre à la fois le mur Pangolin et le client OIDC).
6. Ouvrir https://guestroll.sylvain.cloud/admin et se connecter avec le
   **compte local** `admin` (mot de passe : plus bas). C'est le propriétaire.
   Depuis la 0.9.0 on se connecte avec une **adresse e-mail** : celle de
   `ADMIN_EMAIL` (`guestroll_admin_email`), que le `.env` ne porte que si le
   courriel est configuré ; sinon l'identifiant `admin` passe encore, jusqu'à
   ce que l'appli demande d'ajouter une adresse (après quoi il ne passe plus).
   Dans Réglages, Compte, « Lier » son identité Pocket ID : les connexions
   suivantes passent par le bouton « Pocket ID ».
7. Une autre personne du groupe qui clique « Pocket ID » pour la première
   fois reçoit un compte **organisateur sans événement**
   (`OIDC_AUTO_CREATE`) : le propriétaire lui confie des événements, ou la
   passe propriétaire, dans Réglages, Équipe.
8. `ansible-playbook docker.yml --tags homepage` pour le lien sur Homepage.
9. Après la première sauvegarde de la nuit : ajouter `demo-planning` à
   `log_alerts_borgmatic_hosts` (`ansible/roles/log_alerts/README.md` : un
   nouvel hôte sauvegardé s'y ajoute). Pas avant : la règle `borgmatic-absent`
   sonnerait tant que l'hôte n'a pas écrit une ligne.

## Avant un événement : les réglages à vérifier

Dans l'admin, sur la page de l'événement :

1. **« Fermer les envois automatiquement le »** : mettre une date, un ou deux
   jours après la fête. Rien d'autre ne borne la place : Guestroll limite le
   débit (600 envois par minute et par événement, dix fois
   `guestroll_rate_limit_uploads_per_minute`) mais pas le total, et le
   nombre de photos par invité ne compte qu'un cookie. Avec le bucket, qui a
   le QR code peut donc faire grossir la facture OVH tant que les envois sont
   ouverts, et la sauvegarde de nuit recopie tout l'album.
2. **« Accepter les vidéos »** : laisser éteint, sauf besoin. Une vidéo pèse
   autant que des dizaines de photos et garde la position GPS du téléphone
   (celle des photos est retirée). Allumé, prévenir les invités, et éviter de
   partager l'album.
3. **Adresses e-mail des invités** : ne les demander que pour s'en servir. Un
   invité peut saisir l'adresse de quelqu'un d'autre, qui recevrait alors un
   courriel parti du compte Infomaniak. Seul celui de l'album souvenir porte
   un lien qui retire l'adresse : celui de la galerie, envoyé à la fermeture,
   n'en a pas, et l'admin ne sait pas retirer une adresse seule (elle part
   avec l'événement).
4. **QR code qui a fuité** : « Nouveau lien » ferme l'ancien, mais qui est
   déjà entré le reste. Pour repartir de zéro, créer un autre événement.

Après la fête : exporter l'album (zip), puis, quand les liens de galerie ne
servent plus (la suppression les coupe), supprimer l'événement.

## Le jour d'un événement : couper la démo

La démo de Flip Planning partage les 2 vCPU et les 4 Go de l'hôte (son appli
seule a 2 Go). Pour laisser la machine à Guestroll, sur l'hôte, compte
`sylvain` :

```bash
systemctl --user stop demo-planning-reset.timer     # sinon la remise à zéro relance l'appli dans la demi-heure
systemctl --user stop dc@demo_planning dc@demo_planning_proxy
```

Mettre en pause le moniteur de la démo dans Uptime Kuma (ou accepter son
alerte) : `demo-planning.sylvain.dev` répond alors 503. Après l'événement :

```bash
systemctl --user start dc@demo_planning_proxy dc@demo_planning
systemctl --user start demo-planning-reset.timer demo-planning-reset
```

Ne pas rejouer `demo-planning.yml` entre les deux : il relancerait tout. Le
redémarrage automatique de l'hôte (mises à jour, 05:00) relance aussi la
démo : vérifier le matin d'un événement de plusieurs jours.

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

Le login local ne se ferme pas (pas de réglage pour ça). Le compte `admin`
(propriétaire) est recalé à chaque démarrage sur `ADMIN_PASSWORD` et remis
propriétaire : son mot de passe ne se change pas dans l'interface. Il se
connecte par l'adresse `ADMIN_EMAIL` (ou son adresse changée depuis dans
Réglages, Compte), et par l'identifiant `admin` seulement tant qu'il n'en a
aucune. Il est dérivé de
`app_secrets_seed` (ADR 0034), sans clé SOPS ; le lire sur l'hôte :

```bash
# sur demo-planning (SSH par Pangolin, docs/conventions/ansible.md)
grep ^ADMIN_PASSWORD= /opt/apps/guestroll/.env
```

Le mur Pangolin reste devant `/admin` : Pocket ID en panne, on y entre par le
compte interne de l'organisation (`docs/runbooks/pocket-id.md`, « Secours »).

`SESSION_SECRET` est dérivé de la même graine : la tourner déconnecte tout le
monde, invités compris (leurs envois restent, ils ne peuvent plus retirer les
leurs). Voir `docs/runbooks/rotation-des-secrets.md`.

## Ce qui sort, ce qui ne sort pas

L'hôte filtre sa sortie (nftables, rôle `flip_planning_demo`) : les
conteneurs ne joignent que Pangolin, et les noms de
`demo_planning_https_hosts` (Bugsink, l'endpoint S3 d'OVH, `api.github.com`)
en HTTPS, plus `demo_planning_smtp_hosts` (Infomaniak) sur le port 587. Les
adresses sont résolues **au passage de `--tags egress`** : si OVH change
celles de l'endpoint, les envois échouent (erreur de stockage dans les
journaux) jusqu'au prochain passage.

- **Courriel** : réglé par l'environnement (`guestroll_smtp_*`, le compte
  Infomaniak `pangolin_smtp_*` des autres applis, STARTTLS), donc en lecture
  seule dans l'admin. Alertes et résumés partent à `guestroll_admin_email`.
  Réglages, Courriel, « Envoyer un test » le vérifie. La règle du filtre
  porte sur la destination : la démo, sur le même hôte, joint aussi ce
  serveur, mais n'a pas de compte.
- **ntfy** : Guestroll n'a pas de variable pour ça. Le producteur `guestroll`
  (topic `guestroll`, écriture seule, clé SOPS `ntfy_guestroll_token`) est
  déclaré par le rôle `ntfy`. Dans Réglages, Webhooks : type ntfy, URL
  `https://ntfy.sylvain.cloud/guestroll?auth=<jeton>`, où `<jeton>` est
  `Bearer tk_…` en base64 URL sans `=` (Guestroll n'envoie pas d'en-tête
  d'authentification) :

  ```bash
  # depuis la racine du dépôt, dans son propre terminal
  printf 'Bearer %s' "$(sops -d --extract '["ntfy_guestroll_token"]' secrets/ansible.sops.yaml)" | base64 -w0 | tr '+/' '-_' | tr -d '='
  ```

  Puis « Test ». ntfy est servi par la VM Pangolin, déjà ouverte.
- **Avis de mise à jour** (`UPDATE_CHECK`) : `api.github.com` toutes les
  12 h. GitHub fait tourner ses adresses, une vérification peut donc échouer
  entre deux passages de `--tags egress` : l'avis arrive en retard, Renovate
  propose de toute façon la montée. Pas de conteneur « updater » (il
  monterait le socket Docker).
- **Statistiques anonymes** (0.9.0, allumées par défaut, un appel par jour à
  `stats.leoderoin.fr`, que le filtre de sortie refuse) : coupées par
  `ANONYMOUS_STATS=false`, ce qui supprime aussi l'avis du tableau de bord.
- Toujours fermés : tout autre SMTP, les webhooks Discord, Slack ou JSON,
  l'export WebDAV et la synchronisation vers Immich ou Nextcloud (0.11.0)
  réglés dans l'interface (ajouter le nom à
  `demo_planning_https_hosts` et rejouer `--tags egress`).
- Les adresses privées sont refusées par l'appli (`WEBHOOK_ALLOW_PRIVATE` et
  `CLOUD_ALLOW_PRIVATE` à false par défaut, `LIBRARY_ALLOW_LAN=false` posé par
  le rôle ; le filtre de l'hôte ne l'arrêterait pas) : rien ne vise les autres conteneurs du
  réseau `newt`, où tourne une démo publique sans compte.

## Limites et place

- Photo : 50 Mo ; vidéo : 500 Mo et 3 min, gardée telle quelle
  (`guestroll_max_*`) ; 60 envois par minute et par invité ; les nouveaux
  événements proposent l'appareil photo et la galerie
  (`guestroll_default_capture_mode`). Une vidéo de 470 Mo passe par
  Pangolin et Newt (essayée le 07/12/2026). Tout passe par Pangolin, Newt,
  puis de l'hôte au bucket. Une photo traverse le conteneur en mémoire ; une vidéo est d'abord
  écrite sur le disque de l'hôte, sous `data/incoming/<uuid>.part`
  (`src/lib/video/receive.ts`), puis envoyée au bucket et supprimée (un
  reste d'envoi coupé est balayé après une heure). Ce dossier est exclu de
  Borg (`tasks/main.yml`).
- ~3 Mo par photo d'après l'amont : un mariage de 1 000 photos et quelques
  vidéos pèse plusieurs Gio **dans le bucket** (facturés au Gio par OVH,
  versions supprimées comprises pendant 30 jours), rien de durable sur le
  disque de l'hôte. Un album clos s'exporte (zip) puis se supprime. Avec un
  cadre (1.1.0), l'original sans cadre est gardé en plus
  (`<photo>.unframed.jpg`, repris par la sauvegarde de l'appli) : compter près
  du double.
- `mem_limit: 2g` : `memory.peak` à 649 Mio avec des photos de téléphone
  (tirs du 07/12, salle d'attente à 12 ; avec 50 places et 60 invités au même
  instant, le pic touche les 2 Gio, tirs du 08/12), au plafond sans arrêt avec des images de 76 mégapixels (« Capacité
  mesurée »). Ce second cas, un navigateur de bureau qui envoie des photos
  non réduites, est borné par `guestroll_max_image_megapixels: 55` : huit
  images de 54 mégapixels à la fois montent à 1 846 Mio (90 % de la limite ;
  seize à la fois touchent le plafond sans arrêt du conteneur, avec quelques
  502 réessayés), une image plus grande est refusée (415, erreur affichée
  à l'invité, sans nouvel essai).
  Avec la démo allumée (2 Go elle aussi) et Newt (512 Mio), les limites
  dépassent les 4 Go de l'hôte : une raison de plus de la couper le jour
  d'un événement, sinon le noyau peut tuer Newt, donc tout l'hôte.

## Capacité mesurée

Tirs faits sur les versions 0.6.2 à 0.8.0. La 0.11.0 contrôle chaque photo et
n'a pas été remesurée, et la 1.1.0 dessine en plus le cadre sur le serveur
(plus sur le téléphone) : à refaire avant un grand événement, et d'ici là y
laisser le cadre éteint (mémoire en plus par photo). La détection de
nudité, à allumer par événement, prend ~150 Mo de plus : la laisser éteinte
tant que `mem_limit` n'a pas été recalé, les pics mesurés touchent déjà 2 Go.

Tirs du 07/12/2026 contre l'URL publique, démo éteinte, par un script qui se
comporte comme le client web (un envoi à la fois par invité, sur 429 attente
de 4 à 8 s sans limite d'essais, trois essais sur une autre erreur). Photos
de 2 à 3,4 Mo en 3 200 px, la taille à laquelle le téléphone réduit avant
l'envoi (`src/components/upload/useUploadQueue.ts`).

| Scénario | Acceptés | Envois ayant reçu un 429 | Attente médiane / max |
|---|---|---|---|
| 25 invités arrivant sur 3 min, 100 photos et 4 vidéos de 60 Mo | 104/104 | 0 | 12 s / 24 s |
| 25 invités au même instant, 100 photos et 4 vidéos de 60 Mo | 104/104 | 55 | 48 s / 3 min 24 |
| 15 invités au même instant, 45 photos | 45/45 | 0 | 32 s / 36 s |
| 18 invités au même instant, 54 photos | 54/54 | 14 | 36 s / 1 min 24 |
| 40 invités au même instant, 120 photos | 120/120 | 89 | 79 s / 4 min 54 |
| 60 invités au même instant, 180 photos et 3 vidéos de 470 Mo | 183/183 | 152 | 2 min 34 / 11 min 53 |

Ce qu'il faut en retenir :

- **Le débit est borné par le CPU** : environ 4,4 s de CPU par photo (l'appli
  ré-encode l'original en JPEG mozjpeg puis fait deux WebP), soit ~26 photos
  par minute sur les 2 vCPU. La qualité est écrite en dur ; la file se règle
  depuis la 0.7.0 (ci-dessous), mais elle ne change pas ce débit.
- **Le 429 vient de l'appli, pas de Pangolin** : elle traite 3 images à la
  fois et en gardait 12 en attente ; la seizième recevait « occupé ». Le
  client web ne le montre pas : il attend et renvoie, l'invité voit « envoi
  en cours » plus longtemps. Chaque renvoi repasse la photo entière sur le
  réseau du lieu. Depuis la 0.7.0 la file se règle
  (`IMAGE_QUEUE_CONCURRENCY`, `IMAGE_QUEUE_WAITING`, demandé en amont après
  ces tirs) : voir les tirs du 08/12 ci-dessous.
- **Les erreurs qu'un invité peut voir étaient les 502 et les 500**, que le
  client n'essaie que trois fois : 6 sur ~920 requêtes à 40 invités, 26 à 60
  invités. Un keep-alive plus long et un délai de connexion de 5 s les
  suppriment ; ce sont les défauts de l'image depuis la 0.7.0.
- **Rien n'a fait tomber le conteneur**, ni 60 invités, ni trois vidéos de
  470 Mo à la fois, ni huit images de 76 mégapixels (mémoire au plafond
  toutefois, d'où le plafond à 55 mégapixels). Newt est monté à
  221 Mio : sa limite sur cet hôte est à 512 Mio (`host_vars/demo-planning`).
- Les limites par adresse (240 envois par minute, tout un lieu partage
  l'adresse de son Wi-Fi) et par événement (600) sont au-dessus de ce débit.
  Depuis la 0.11.0 s'ajoute une limite de **nouvelles sessions d'invité** :
  60 par minute et par adresse (derrière `TRUST_PROXY`), 1 000 par événement.
  Elle n'était pas là aux tirs : 60 invités qui scannent le QR code dans la
  même minute depuis le Wi-Fi du lieu sont à la limite (non mesuré).

Tirs du 08/12/2026, Guestroll 0.8.0, mêmes conditions et même script, tous
les invités au même instant, 3 images traitées à la fois :

| Scénario | Salle d'attente | Envois ayant reçu un 429 | Attente médiane / max |
|---|---|---|---|
| 25 invités, 100 photos et 4 vidéos de 60 Mo | 30 | 0/104 | 54 s / 70 s |
| 25 invités, 100 photos et 4 vidéos de 60 Mo | 50 | 0/104 | 47 s / 61 s |
| 40 invités, 120 photos | 12 (défaut) | 97/120 | 93 s / 5 min 54 |
| 40 invités, 120 photos | 30 | 56/120 | 89 s / 2 min 47 |
| 40 invités, 120 photos | 50 | 0/120 | 79 s / 87 s |
| 60 invités, 180 photos et 3 vidéos de 465 Mo | 12 (défaut) | 149/183 | 2 min 29 / 10 min 54 |
| 60 invités, 180 photos et 3 vidéos de 465 Mo | 30 | 121/183 | 2 min 28 / 9 min 03 |
| 60 invités, 180 photos et 3 vidéos de 465 Mo | 50 | 76/183 | 2 min 22 / 4 min 23 |

Tout accepté, aucune erreur 5xx, aucun redémarrage. La salle d'attente est
réglée à 50. Elle ne fait que remplacer les renvois par de l'attente : le
débit reste celui du CPU. Au tir à 60 invités avec 50 places, `memory.peak`
touche les 2 Gio du conteneur sans arrêt (`oom_kill` à 0), cache de fichiers
compris ; au-delà de 60 invités au même instant, rien n'est mesuré.

## Sauvegarde

Deux moitiés, qui ne se restaurent pas l'une sans l'autre, et une
sauvegarde complète faite par l'appli :

- **La base** : rôle `borgmatic` (`tasks_from: app.yml`), dépôt `guestroll` du
  sous-compte Storage Box de `demo-planning` : `guestroll.db` copiée par
  `VACUUM INTO` (base en WAL), sa copie vivante exclue, plus `compose.yaml` et
  `.env`. C'est la seule sauvegarde de cet hôte (la démo se restaure de son
  dump). Test de restauration : entrée `guestroll` de
  `.github/restore-test/apps.json` (table `accounts`).
- **Les fichiers** : pas dans Borg. Le bucket est versionné, une suppression
  faite dans l'appli se rattrape 30 jours (`tofu/guestroll_storage/README.md`) ;
  une clé du bucket volée peut supprimer pour de bon. Rien ne protège
  de la perte du bucket lui-même : exporter les albums qui comptent.

- **Le tout, par l'appli** (`guestroll_app_backup_*`, `BACKUP_CRON`) :
  chaque nuit à 03:00 un ZIP de la base et de tous les fichiers part dans le
  bucket `guestroll-backup-sylvain`, les 3 derniers gardés. C'est la seule
  seconde copie des photos ; elle coûte jusqu'à trois fois le bucket des
  photos, et relit chaque nuit tout l'album depuis OVH, même inchangé
  (`guestroll_app_backup_cron` vide la coupe hors saison). Même projet OVH et même clé : elle rattrape un album effacé depuis
  plus de 30 jours ou le bucket des photos perdu, pas une clé volée ni la
  perte du projet. Le ZIP est d'abord écrit sur le disque de l'hôte
  (`data/.scheduled-backup-<id>.tmp`, exclu de Borg) : il lui faut la place
  de tout l'album. Un échec envoie un courriel et le webhook « sauvegarde
  échouée ». Restaurer : Réglages, Données, dans l'admin.

Restaurer la base : arrêter `dc@guestroll`, remettre la copie sous
`data/guestroll.db` (sans `-wal` ni `-shm`), relancer
(`docs/runbooks/sauvegarde-et-restauration.md`). Une base plus ancienne que
le bucket ignore les fichiers envoyés depuis (ils restent dans le bucket,
orphelins) ; une base plus récente qu'une suppression rattrapée ne change rien.

Hôte perdu : commander un VPS, rejouer `demo-planning.yml`, restaurer la
base ; les fichiers n'ont pas bougé.

## Vérifier

```bash
systemctl --user status dc@guestroll
docker compose -f /opt/apps/guestroll/compose.yaml logs --tail 50
docker exec guestroll node -e "fetch('http://127.0.0.1:3000/api/health').then(r => r.text()).then(console.log)"
sudo nft list table inet demo_egress | grep -c 'tcp dport 443'   # les adresses du bucket y sont
curl -sI https://guestroll.sylvain.cloud/e/inconnu-aaaaaaaa   # 404 de Guestroll, sans redirection vers le SSO
curl -sI https://guestroll.sylvain.cloud/admin                # redirection vers le mur Pangolin
```

Puis créer un événement de test, scanner son QR code en 4G (hors Wi-Fi de la
maison), envoyer une photo et une vidéo (elles doivent apparaître dans le bucket, console OVH), en supprimer une, et vérifier les moniteurs HTTP et
« Backup Guestroll » dans Uptime Kuma.
