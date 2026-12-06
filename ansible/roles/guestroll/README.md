# guestroll

[Guestroll](https://achedon12.github.io/guestroll/) (v0.6.2, MIT) sur
**https://guestroll.sylvain.cloud** : partage de photos d'événement par QR
code. Les invités scannent le code, leur appareil photo s'ouvre dans le
navigateur, et leurs photos, vidéos et mots du livre d'or arrivent dans
l'album privé de l'organisateur. Ni appli ni compte pour eux.

Sur le VPS **demo-planning** (netcup, 2 vCPU, 4 Go), à côté de la démo
publique de Flip Planning ([ADR 0039](../../docs/adr/0039-guestroll-sur-demo-planning.md)) :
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

Le login local ne se ferme pas (pas de réglage pour ça). Le compte `admin` est
recalé à chaque démarrage sur `ADMIN_PASSWORD` et remis propriétaire : son mot
de passe ne se change pas dans l'interface. Il est dérivé de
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
conteneurs ne joignent que Pangolin, Bugsink et l'endpoint S3 d'OVH
(`demo_planning_https_hosts`). Les adresses de l'endpoint sont résolues **au
passage de `--tags egress`** : si OVH les change, les envois échouent (erreur
de stockage dans les journaux) jusqu'au prochain passage.

- Rien d'autre par défaut : pas de SMTP (`SMTP_HOST` absent), vérification
  des mises à jour coupée (`UPDATE_CHECK=false`), pas de conteneur « updater »
  (il monterait le socket Docker), télémétrie Next.js coupée dans l'image.
- Réglables **dans l'interface** par un propriétaire, donc dans la base :
  SMTP, webhooks (ntfy, Discord, Slack, JSON), export WebDAV, sauvegardes
  internes. **Sur cet hôte ils n'aboutissent pas** : le filtre bloque tout
  SMTP et tout HTTPS hors de la liste. Un webhook vers ntfy passe (servi par
  la VM Pangolin) ; pour autre chose, ajouter le nom à
  `demo_planning_https_hosts` et rejouer `--tags egress`.
- Les adresses privées sont refusées par l'appli (`WEBHOOK_ALLOW_PRIVATE` et
  `CLOUD_ALLOW_PRIVATE` à false) : rien ne vise les autres conteneurs du
  réseau `newt`, où tourne une démo publique sans compte.

## Limites et place

- Photo : 25 Mo ; vidéo : 200 Mo et 60 s, gardée telle quelle
  (`guestroll_max_*`). Tout passe par Pangolin, Newt, puis de l'hôte au
  bucket. Une photo traverse le conteneur en mémoire ; une vidéo est d'abord
  écrite sur le disque de l'hôte, sous `data/incoming/<uuid>.part`
  (`src/lib/video/receive.ts`), puis envoyée au bucket et supprimée (un
  reste d'envoi coupé est balayé après une heure). Ce dossier est exclu de
  Borg (`tasks/main.yml`).
- ~3 Mo par photo d'après l'amont : un mariage de 1 000 photos et quelques
  vidéos pèse plusieurs Gio **dans le bucket** (facturés au Gio par OVH,
  versions supprimées comprises pendant 30 jours), rien de durable sur le
  disque de l'hôte. Un album clos s'exporte (zip) puis se supprime.
- `mem_limit: 2g`, pas encore mesuré : ~256 Mo au repos, plus les 768 Mio de
  corps d'envoi que l'appli s'autorise en mémoire, plus sharp. À recaler sur
  `memory.peak` après un premier événement
  (`docs/conventions/resource-limits.md`). Avec la démo allumée (2 Go elle
  aussi), les deux limites dépassent les 4 Go de l'hôte : une raison de plus
  de la couper le jour d'un événement.

## Sauvegarde

Deux moitiés, qui ne se restaurent pas l'une sans l'autre :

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
