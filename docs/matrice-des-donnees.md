# Matrice des données

Une ligne par appli ou jeu de données (l'hôte est le titre de chaque tableau) :
où il vit, combien de copies, ce qui survit si la maison disparaît, ce qu'on
peut perdre au maximum, le temps de reprise estimé, et ce qui n'est pas protégé. Base du runbook de perte
totale de la maison ([perte-totale-maison.md](runbooks/perte-totale-maison.md)).
Ce n'est pas une procédure : pour restaurer, voir
[sauvegarde-et-restauration.md](runbooks/sauvegarde-et-restauration.md) et
[backup-restore.md](backup-restore.md).

Rien ici n'a été lu sur les hôtes : tout vient du dépôt (état au 05/11/2026,
revu le 10/11/2026 ; des lignes ont été mises à jour depuis, leur date est dans
la cellule). Le 08/12/2026, seule la durée de reconstruction de la VM docker a
été relue et alignée sur [le runbook](runbooks/reconstruction-vm-docker.md) ;
le reste n'a pas été revérifié à cette date.
Ce que le dépôt ne dit pas est écrit « non trouvé dans le dépôt, à vérifier
sur l'hôte », ce qui ne veut pas dire que c'est absent.

Sinistres visés : **panne matérielle**, **maison sinistrée** (NAS, hôte
Proxmox, Pi et poste perdus ensemble), **compromission**. Dépendants : Sylvain,
le foyer, la famille. Le dépôt ne dit pas qui utilise quelle appli, sauf
Immich (« le service le plus utilisé de la famille »,
[ADR 0020](adr/0020-garder-le-raspberry-pi-pour-immich.md)), Wishlist (listes
partagées avec la famille) et Jellyfin (un compte par personne du foyer,
[media.md](media.md)). Le reste du classement est une proposition, à corriger
par Sylvain.

## Lire les tableaux

**Étages** (critère écrit, proposition de classement) :

| Étage | Critère |
|---|---|
| 1 | Pas d'autre source connue dans le dépôt, perte définitive et difficile à refaire (souvenirs, documents), touche une personne du foyer ; ou secret dont la perte bloque toute la reprise. |
| 2 | Donnée saisie à la main ou historique : se refait en jours, même si sa perte serait définitive (listes, comptes, réglages), ou existe en partie ailleurs ; ou accès à reconstruire. |
| 3 | Se reconstruit depuis le dépôt (Tofu, Ansible) ou jetable (mesures, journaux, caches). |

**Copies** : « Borg » = dépôt `backup/<hôte>/<appli>` sur la Storage Box
Hetzner (`fsn1`), chiffré, 7 quotidiennes, 4 hebdomadaires,
6 mensuelles, 1 annuelle, plus 9 instantanés quotidiens de la box
([architecture.md](architecture.md#les-sauvegardes)). « vzdump » = image de
l'hôte Proxmox sur le NAS (voir la ligne de la VM).

**Perte maximale** : déduite de la fréquence. Borg tourne à 01:00 (NAS 02:30) :
**au plus une journée** de données, deux si une nuit manque (l'alerte part
après 26 h, le test de restauration refuse une archive de plus de 28 h). Le
chiffre n'est donné que quand il diffère.

**Reprise** : toujours une **estimation**, sauf mention « mesuré ». Elle compte
le temps de restauration des données une fois l'hôte réinstallé et accessible,
pas le temps de se procurer du matériel.

**Test** : « CI » = `restore-test.yaml`, le 1er et le 15 du mois, depuis un
runner GitHub : dernière archive de moins de 28 h, dumps rejoués dans un
conteneur jetable, copies SQLite vérifiées (`integrity_check`), tables
attendues non vides, échantillon de 20 fichiers de 5 Mio au plus
([restore-test/README.md](../.github/restore-test/README.md)). Il ne démarre que
HealthLog (sur réseau interne, sans worker) et ne compare rien au vivant. Pas de vérification de tous les blocs
([ADR 0017](adr/0017-pas-de-verification-complete-des-donnees.md)).

## Machine par machine

### Hôte Proxmox (`pve`) et VM docker

La VM docker (id 100, 3 cœurs, 12 Gio) tourne sur le SSD M.2 SATA de l'hôte,
dans la maison. Toutes les applis de ce tableau y sont, sauf mention.

| Donnée | Étage | Copies | Survit à la maison | Reprise (est.) | Test | Non protégé |
|---|---|---|---|---|---|---|
| **VM docker entière** (~190 Gio virtuels, ~82 Gio écrits au 25/12/2026) | 3 | vzdump 21:00 sur le NAS, 2 dernières archives, seule copie ([ADR 0026](adr/0026-vzdump-sur-le-nas-seul.md)) | non (même maison que le NAS) | **20 min** pour la restauration seule (25/12/2026, écriture bridée, sans la remise en service) ; reconstruite depuis Borg en **environ 40 min** (note) | archive lue en entier le 2 et le 16 ; restaurée à la main le 25/12/2026 (note) | archives non chiffrées (secrets des applis dedans) ; perte max 1 jour |
| **LXC newt** (id 200 : Newt du site `proxmox-lxc`, Blocky) | 3 | vzdump (NAS) ; recréable par `tofu/proxmox` + `lxc.yml` | non | < 1 h (est.) | restauré sur un id jetable, démarré sans réseau, le 2 et le 16 | `lxc.yml` ne tourne jamais en CI |
| **Configuration de l'hôte Proxmox** (`/etc/pve`, réseau : note) | 2 | Borg `pve_config` à 01:00 (sous-compte `pve`, rôle `pve_config_backup`, copie `VACUUM INTO`) ; reproductibles par le dépôt : invités (`tofu/proxmox`), pare-feu et SSH (`pve_hardening`), `vzdump.conf` (`pve.yml`) | oui (Borg) | < 1 h après l'installation (est.), [hote-proxmox-mort.md](runbooks/hote-proxmox-mort.md) « A bis » : jouée le 25/12/2026 sur un hôte jetable, 6 s | CI (copie SQLite, table `tree`) | installation de l'hôte « à la main » ; `fstab`, LVM, clés d'hôte SSH exprès hors archive |
| Nextcloud | 1 (note) | Borg : `compose`, `config`, `data`, `redis` + dump MariaDB | oui | quelques heures (est.), plus long si `data` est gros (taille non relevée) | CI | rien hors du dernier jour ; la copie `dav_copy` n'est pas une sauvegarde (note) |
| Dawarich (historique de position) | 1 | Borg : `storage`, `public`, `watched`, `redis` + dump PostgreSQL | oui | ~1 h (est.) | CI | clés dérivées de la graine `app_secrets_seed` (voir « Secrets ») |
| HealthLog (poids, tension, sommeil, analyses) | 1 | Borg : dump PostgreSQL + `compose.yaml` + `.env` | oui | ~1 h (est.) | CI, appli démarrée sur la copie : la clé de l'`.env` archivé est éprouvée (jamais lancé sur les vraies données) | dump interne de l'appli coupé ; `healthlog_backups` hors Borg ; `ENCRYPTION_KEY` dérivée de la graine `app_secrets_seed` |
| Papra (documents scannés) | 1 | Borg : `app-data` (SQLite + originaux), `.env` | oui | ~10 min pour 795 Mo (mesuré le 02/11 : extraction 21 s) | CI | a remplacé Paperless-ngx (retiré le 07/11/2026, dépôt Borg détruit) |
| Monica 3.7 (supprimée le 26/12/2026, reprise dans Monica 6) | 3 | Borg `monica_v4`, seule copie, figée : `data`, `.env`, `compose.yaml` + dump MariaDB | oui | ~30 min (est.) | restaurée et comparée le 26/12/2026, plus testée depuis | archives gardées sans date de fin |
| Monica 6 (`crm.sylvain.cloud`, rôle `monica_crm`) | 2 | Borg `monica_crm` : `storage` (fichiers joints, clés OAuth), `compose.yaml`, `.env` + dump MariaDB | oui | ~30 min (est.) | CI | `APP_KEY` dérivée de la graine `app_secrets_seed` (voir « Secrets ») |
| Karakeep (marque-pages) | 2 | Borg : `data` + copies SQLite | oui | ~30 min (est.) | CI | `queue.db` (file de jobs) copiée aussi, vide par nature ; jobs en cours perdus avec le dernier jour |
| Homebox (inventaire, factures, garanties) | 2 | Borg : `data` + copie SQLite | oui | ~30 min (est.) | CI, sautée pendant la pause | en pause depuis le 26/12/2026 : dépôt figé, plus de sauvegarde nocturne |
| Jellystat (historique de lecture de Jellyfin) | 2 | Borg : dump PostgreSQL + `compose.yaml` + `.env` | oui | ~30 min (est.) | CI, sautée pendant la pause | en pause depuis le 26/12/2026 : dépôt figé, plus de sauvegarde nocturne ; `backup-data/` (sauvegardes JSON à la demande) hors Borg |
| Yamtrack (suivi de médias) | 2 | Borg : copie SQLite (`.backup`) + `compose.yaml` + `.env` | oui | ~30 min (est.) | CI, sautée pendant la pause | en pause depuis le 26/12/2026 : dépôt figé, plus de sauvegarde nocturne ; Redis (cache et file) hors Borg |
| Open WebUI (chat, conversations) | 2 | Borg : `data` (uploads) + copie SQLite (`VACUUM INTO`) + `compose.yaml` + `.env` | oui | ~30 min (est.) | CI | `data/cache` exclu (se retélécharge) ; aucune donnée ailleurs, les modèles sont chez Anthropic par la passerelle |
| Ardoise (dépenses partagées du foyer) | 2 | Borg : `data` + copie SQLite | oui | ~30 min (est.) | CI | — |
| Grocy | 2 | Borg : `config` + copie SQLite | oui | ~30 min (est.) | CI, sautée pendant la pause | en pause depuis le 26/12/2026 : dépôt figé, plus de sauvegarde nocturne ; `log` et `viewcache` exclus (jetables) |
| TREK (voyages) | 2 | Borg : `data`, `uploads` + copie SQLite | oui | ~30 min (est.) | CI | — |
| BookStack (wiki) | 2 | Borg : `config` + dump MariaDB | oui | ~30 min (est.) | CI | — |
| Wishlist (listes de cadeaux de la famille) | 2 | Borg : `data`, `uploads` + copie SQLite | oui | ~30 min (est.) | CI | — |
| FreshRSS | 2 | Borg : `freshrss_data`, `extensions` + copies SQLite par utilisateur | oui | ~30 min (est.) | CI | cache exclu |
| Bétisier | 3 | Borg : `config`, `dump.sql` + dump MariaDB | oui | ~30 min (est.) | CI | — |
| Beszel (hub de supervision) | 3 | Borg : `beszel_data` + copies SQLite | oui | ~30 min (est.) | CI | — |
| Speedtest Tracker | 3 | Borg : `config` + copie SQLite | oui | ~30 min (est.) | CI | — |
| Homepage, Enclosed, PairDrop, BentoPDF, Neonova, Vitrine asso | 3 | aucune ; sans état ou jetable, redéployés par Ansible | sans objet | < 30 min chacune (est.) | non | notes d'Enclosed éphémères exprès |
| VictoriaLogs (journaux, 30 jours) | 3 | aucune, « reproductibles » | non | sans objet | non | tous les journaux |

Notes :

- **VM docker entière** : exercice joué deux fois en novembre 2026 sur un serveur jetable, 17 applis restaurées et contrôlées, FreshRSS et Open WebUI comprises ([exercice](runbooks/reconstruction-vm-docker.md)) ; environ 40 min de la création du serveur aux contrôles (durée de référence du runbook). L'archive vzdump est lue en entier (`vma verify`) deux fois par mois ; restaurée à la main une fois, le 25/12/2026, sur une copie sans réseau de 2 Go de mémoire, toutes les bases bonnes ([exercice](runbooks/test-restauration-vm.md#exercice-vm-entiere)). La présence de l'archive de la nuit est contrôlée chaque matin (moniteur « Sauvegarde vzdump »).
- **Configuration de l'hôte Proxmox** : `/etc/pve` est la base `config.db` de pmxcfs (storages, utilisateurs, realm OpenID, jetons, pare-feu, SDN, jobs, ACME), plus `/etc/network/interfaces`, `hosts`, `hostname`, `resolv.conf`.
- **Nextcloud** : étage 1 par prudence (calendriers Perso et Top nous nommés dans le dépôt, contenu des fichiers non précisé). La copie horaire des agendas, tâches et contacts vers Infomaniak (rôle temporaire `dav_copy`, ajouté le 12/11/2026, timer allumé une fois son état posé) n'est pas une sauvegarde.

### Raspberry Pi (`pi`)

| Donnée | Étage | Copies | Survit à la maison | Reprise (est.) | Test | Non protégé |
|---|---|---|---|---|---|---|
| **Immich : originaux** (`library`) | 1 | Borg `immich` à 01:00 : `library` entier (originaux, vignettes, vidéos transcodées), `timelapse_output`, `timelapse_config`. **Seule copie** en plus du disque USB du Pi (pas de vzdump) | oui (Borg) | **36 min** sur un serveur Hetzner loué (25/12/2026, 504 Go, base comprise) ; plus long sur un Pi à la maison, non mesuré ([pi-mort.md](runbooks/pi-mort.md#exercice-copie-jetable)) | CI partielle (note) | un fichier envoyé depuis la dernière nuit ; blocs corrompus hors échantillon (ADR 0017) |
| Immich : base PostgreSQL | 1 | même dépôt, dump fait dans le conteneur `immich_postgres` | oui | 51 s de rejeu une fois l'archive extraite (25/12/2026) | CI : dump rejoué, table non vide | — |
| Immich Power Tools, Selfie Timelapse | 3 | Power Tools sans état ; sorties du timelapse dans le dépôt Borg ci-dessus | oui | < 30 min (est.) | non | clés d'API dans SOPS |
| Blocky (DNS) | 3 | aucune, config par Ansible ; une 2e instance sur le LXC | oui (via le dépôt) | < 30 min (est.) | non | — |
| Système du Pi | 3 | aucune ; `pi.yml` reconfigure | sans objet | installation « à la main » ; relevé sur le Pi le 25/12/2026 : Raspberry Pi 4 Model B, Debian 13, image d'origine `reference 2024-07-04` ([pi-mort.md](runbooks/pi-mort.md)) | non | image de l'OS, installation de base |

Note : le dossier `library` pèse 488 Go, mesuré le 08/12/2026 sur le Pi (386 Go d'originaux, 75 Go de vidéos transcodées, 27 Go de vignettes). Le test de restauration liste l'archive, rejoue le dump de la base et lit un échantillon ; les originaux ne sont pas extraits en entier.

### NAS Ugreen (UGOS, RAID 1)

Disques surveillés : voir la note « Disques » sous le tableau.

| Donnée | Étage | Copies | Survit à la maison | Reprise (est.) | Test | Non protégé |
|---|---|---|---|---|---|---|
| **Médias** (`media` : films, séries, musique, livres) | 2 | RAID 1 et instantanés Btrfs d'UGOS. Borg `media` à 02:30 pour livres, livres audio, musique et clips de jeux (18 Go au relevé du 17/11, rôle `jellyfin`) ; **films et séries (1,13 To au 28/12/2026) hors Borg** ; trois copies : NAS, kDrive (`Videos/`, 502 Go, faite une fois, **partielle et pas tenue à jour**, relevé du 26/12/2026) et OVH Cold Archive, complète et tenue à jour chaque nuit (ligne suivante) | oui pour livres, musique, clips ; films et séries : OVH, et kDrive (partielle, figée) | films et séries : depuis OVH (jusqu'à 48 h) ou kDrive ; le reste : extraction de 18 Go, non mesurée | CI pour le dépôt `media` : liste de l'archive et échantillon ; films et séries : non | panne des deux disques, vol, incendie, suppression au-delà des instantanés (un par jour à 00:00, 15 gardés, relevé du 17/11) |
| **Médias, copie froide OVH** (tout `media` sauf MediaManager et les dossiers de passage : 6 675 fichiers, 1,15 To, envoyés et comparés le 28/12/2026) | 2 | OVH Object Storage, classe Cold Archive (`DEEP_ARCHIVE`), EU-WEST-PAR (3 zones), bucket `media-froid-sylvain` ; `rclone copy` chiffré (crypt : contenus et noms) à 05:00, jamais de suppression, anciennes versions gardées ([ADR 0043](adr/0043-copie-froide-des-films.md)) | oui (hors de la maison) | restauration par fichier demandée à OVH (jusqu'à 48 h), puis `rclone copy` ; ~2,20 € TTC par mois, ~19 € pour tout récupérer ([restaurer-films-froids.md](runbooks/restaurer-films-froids.md)) | non : jamais relue (lire un objet archivé se demande à OVH) ; `rclone check --size-only` compare les tailles sans rien lire | **le mot de passe et le sel du crypt** (SOPS, et à garder dans KeePass : perdus, la copie est illisible) ; un film ajouté après 05:00 attend la nuit suivante ; un fichier changé sans changer de taille n'est pas renvoyé ; 180 jours facturés au moins par objet, supprimé ou non |
| Jellyfin : config et base | 2 | Borg `jellyfin` à 02:30 (conteneur borgmatic), copies SQLite | oui | ~30 min (est.) | CI | médias (ligne précédente) |
| **Miroir de kDrive** (`kdrive` : `miroir/` + `versions/`) | 2 | `rclone copy` à 04:00, jamais de suppression ; **pas dans Borg** (note) ; instantanés Btrfs d'UGOS sur `kdrive`, réglés à la main : un par jour à 00:00, gardés 14 jours (relevé du 07/11, [kdrive-nas.md](runbooks/kdrive-nas.md)) | non (l'original est chez Infomaniak) | re-copie depuis kDrive : non mesuré, ~0,95 To (relevé du 16/10) | non | films et `Videos/` exclus de la copie ; miroir et NAS dans la même maison (perte simultanée avec kDrive = rien) ; un fichier changé sans que ni la taille ni la date ne bougent (ou revenu à une date plus ancienne) n'est pas recopié |
| **Archives vzdump** (`pve-backup`) | 3 | voir la VM docker | non | — | voir la VM docker | non chiffrées, sans partage SMB, export réservé à l'IP de l'hôte |
| Machine learning d'Immich sur le NAS (`immich_ml`) | 3 | aucune ; sans état, redéployé par Ansible | sans objet | < 30 min (est.) | non | — |
| Config de HolyArrs, qBittorrent, et de MediaManager et Prowlarr (en pause) | 3 | Borg (avec le dump de la base) | oui | ~30 min (est.) | exclu | voir plus haut |
| Système UGOS (dossiers partagés, comptes, droits) | 2 | Borg `ugos_config` : exports NFS, `smb.conf`, `smbshare.conf`, `crontab`, `sshd_config` (rôle `nas`) ; **pas** les comptes, droits ni règles d'instantanés (base interne d'UGOS), ni la config de la Bbox | oui | non mesuré ; refaits à la main dans l'interface | non | réglages faits dans l'interface UGOS ; mots de passe Samba (`smbpasswd`, `samba.json`) et clés SSH d'hôte exclus volontairement |

Notes :

- **Disques** : l'agent Beszel surveille `sda` et `sdb` (SATA, `host_vars/nas`) ; `sdc` (USB) reste hors de l'agent, un décrochage l'empêcherait de démarrer. `smart_check` (alerte hebdomadaire de `nas.yml`, déployée) suit aussi `sda` et `sdb` ; `sdc`, disparu de nouveau le 28/12/2026, n'est plus suivi.
- **Miroir de kDrive** : pas dans Borg par décision du 07/11 (ne tient pas sur la Storage Box ; `kdrive_sync_backup_enabled: false`).

### Pangolin (Hetzner, nbg1)

| Donnée | Étage | Copies | Survit à la maison | Reprise | Test | Non protégé |
|---|---|---|---|---|---|---|
| Pangolin : base SQLite, `config/` (certificats, clés), `compose.yaml` | 2 (note) | Borg `pangolin` à 01:00 (~10 Go, dont ~7,7 Go de copies de migration) ; en plus 7 images quotidiennes Hetzner de la VM (restent chez Hetzner) | oui | ~45 min de bout en bout (**mesuré** le 28/10 sur une VM jetable) | CI | journaux Traefik exclus ; perte max 1 jour |
| Pocket ID ([ADR 0030](adr/0030-pocket-id-fournisseur-identite-pilote.md)) : base SQLite (comptes, passkeys, clients OIDC), `data/`, `.env` (clé de chiffrement) | 3 (les passkeys se refont par un code créé sur l'hôte, [pocket-id.md](runbooks/pocket-id.md)) | Borg `pocket_id` de la VM Pangolin | oui | quelques minutes (9 s de restauration, 25/12/2026) | CI, [exercice](runbooks/reconstruction-pangolin.md) | rien |
| ntfy ([ADR 0037](adr/0037-ntfy-sur-la-vm-pangolin.md)) : `config`, `user.db` (réglages et abonnements de l'interface web) | 3 (comptes et jetons sont déclarés par le rôle et recréés au démarrage) | Borg `ntfy` de la VM Pangolin | oui | ~15 min (est.) | CI | `cache.db` (messages de 30 jours au plus, déjà reçus) |

Note : étage 2 parce que Pangolin porte l'accès public et les identifiants des sites ; les Newt se reconnectent seuls si la base revient ([reconstruction-pangolin.md](runbooks/reconstruction-pangolin.md)).

### flip (Hetzner, fsn1, sans IP publique) et demo-planning (netcup)

| Donnée | Étage | Copies | Survit à la maison | Reprise (est.) | Test | Non protégé |
|---|---|---|---|---|---|---|
| Flip Planning, production | 2 | Borg `flip_planning` : `compose.yaml` + dumps PostgreSQL (appli et Keycloak) ; pas d'image Hetzner (`backups = false`) | oui | données : 41 s ; machine et applis : 9 min sur une copie jetable (25/12/2026), bascule non mesurée | CI, [exercice](runbooks/reconstruction-flip.md#exercice-copie-jetable) | — |
| Flip Planning, démo publique (VPS netcup) | 3 | aucune : base remise au dump de référence toutes les 30 min (ADR 0038) | sans objet | le temps d'un `demo-planning.yml` | non | rien (données fictives) |
| Ardoise, démo publique (VPS netcup) | 3 | aucune : données inventées, remises à zéro chaque heure (ADR 0042) | sans objet | le temps d'un `demo-planning.yml` | non | rien (données fictives) |
| Guestroll (VPS netcup de la démo, ADR 0039) : base (albums, comptes, qui a envoyé quoi) | 2 | Borg `guestroll` (sous-compte `demo-planning`) : copie SQLite (`VACUUM INTO`) + `compose.yaml` + `.env` | oui | **12 min 30** sur une copie jetable, démos comprises (25/12/2026), plus un VPS à commander si l'hôte est perdu | CI | envois depuis la dernière nuit : les fichiers restent dans le bucket, sans leur album |
| Guestroll : photos, vidéos, messages vocaux des invités | 3 | bucket S3 OVH `guestroll-sylvain` (3 zones, Paris), versionné ; ZIP complet chaque nuit dans `guestroll-backup-sylvain` (même projet OVH, 3 gardés) ; **hors Borg** | oui | sans objet (rien à restaurer tant que le bucket existe) | non | la perte du bucket ou du projet OVH : exporter (zip) les albums qui comptent |
| Promptoramix | 3 | aucune ; son volume est un journal de coups, hors sauvegarde | non | sans objet | non | ce journal |
| OpenPost (publications planifiées) | 3 | Borg `openpost` : `data` (médias et `backup/openpost.dump`, le `pg_dump` du PostgreSQL embarqué), `compose.yaml`, `.env` | oui | ~30 min (est.) | CI | publications planifiées depuis la dernière nuit |

Note : le versioning du bucket de Guestroll rattrape pendant 30 jours une suppression faite dans l'appli, pas celle d'une clé volée.

## Hors de la maison, mentionné dans le dépôt

| Donnée | Étage | Où | Copies | Survit à la maison | Test | Non protégé |
|---|---|---|---|---|---|---|
| **Dépôts Borg** de tous les hôtes | 1 | Storage Box Hetzner `bx11`, `fsn1`, un sous-compte par hôte | 9 instantanés quotidiens de la même box ; `delete_protection` ; **aucune autre copie** | oui, c'est la copie hors site | CI (tous les dépôts de `apps.json`) | Hetzner est le seul hébergeur ; usage contrôlé le lundi, alerte à 80 % (note) |
| **kDrive** (envois du téléphone, bases KeePass synchronisées) | 1 | Infomaniak ; le NAS en garde un miroir | miroir NAS (voir plus haut) | oui, chez Infomaniak | — | — |
| **Bases KeePass** | 1 | poste : `kdrive/keepass/*.kdbx` | copie avant enregistrement, historique horodaté sur le poste ; restic **horaire** vers un bucket OVH (Object Lock 30 jours) | oui : OVH et kDrive | `restic check` + restauration comparée, mensuel ; test à froid trimestriel ([sauvegarde-keepass.md](runbooks/sauvegarde-keepass.md)) | les deux premières couches sont sur le poste ; perte max 1 h |
| **States Tofu** | 1 | bucket OVH `homelab-tf-state-sylvain`, versionné ([opentofu.md](conventions/opentofu.md)) | versions du bucket | oui | non | tous chiffrés (passphrases dans SOPS), `pangolin_config` avec une passphrase dédiée (migré le 12/11/2026) |
| **Secrets** (`secrets.sops.yaml`, `ansible.sops.yaml`, inventaire de rotation) | 1 | dépôt privé `homelab-secrets` sur GitHub, sous-module ([ADR 0018](adr/0018-secrets-depot-prive.md)) | clones sur les postes ; chiffré pour 3 clés age (`perso`, `pro`, `secours`) + CI | oui, côté GitHub | à chaque PR : destinataires vérifiés au Lint ; clé `secours` ouverte chaque trimestre ([test-cle-secours.md](runbooks/test-cle-secours.md)) | `pro` sur l'ordinateur du travail ; `secours` en deux copies, hors ligne et dans la base KeePass synchronisée par kDrive ; la seconde survit à la maison ([perte-cle-ou-poste.md](runbooks/perte-cle-ou-poste.md)) |
| `backup_passphrase` (une seule pour tous les dépôts Borg) | 1 | SOPS ; le runbook demande de la garder aussi dans un gestionnaire de mots de passe | — | à vérifier | — | sans elle, aucun dépôt ne s'ouvre ; les 33 secrets d'appli dérivés suivent la graine `app_secrets_seed` (note) |
| Mot de passe du dépôt restic des KeePass | 1 | papier + SOPS des dotfiles | — | lieu du papier non trouvé dans le dépôt | trimestriel (test à froid) | — |
| Code, runbooks, Tofu, Ansible, et les autres dépôts GitHub | 1 | GitHub ; docs aussi sur `docs.sylvain.cloud` | clones locaux ; miroir nocturne de tous les dépôts sur le NAS (rôle `git_mirror`, toutes les branches, sans les issues ni les PR), dans Borg | oui | CI | le site de docs est servi par Cloudflare Pages (sans Pangolin ni SSO) : il survit à une panne de la maison ou de Pangolin, GitHub reste la source |
| DNS (`tofu/dns`), sites Pages (Cloudflare) | 3 | enregistrements dans le dépôt ; sites dans leurs dépôts | — | oui | non | — |
| Uptime Kuma (PikaPods) | 3 | moniteurs déclarés dans `tofu/pangolin_config` ; les sondes professionnelles, créées à la main, restent hors Tofu exprès (adresses de clients, `external_monitors.tf`), comme leur page de statut `onepoint` ; les clés d'API aussi | partiellement recréables : le déclaré, canaux d'alerte compris (`notifications.tf`, `website_ntfy.tf`), revient par `tofu apply` ; les sondes professionnelles, la page `onepoint` et la clé d'API de Homepage (`homepage_uptimekuma_api_key`) sont à refaire à la main | oui | non | les sondes professionnelles et leur page ; historique des mesures : non trouvé dans le dépôt |
| Actual Budget (`budget.sylvain.cloud`, PikaPods, comptes du foyer) | 2 | chez PikaPods | option Backups du pod, active (confirmé par Sylvain le 11/11/2026 ; destination et rétention réglées dans PikaPods, hors dépôt) | oui si la destination n'est pas à la maison (non relevé) | en partie : un export fait dans l'application a été rechargé hors ligne le 28/12/2026 avec le moteur d'Actual 26.12.0 (16 comptes, 5 067 opérations, chaque solde égal à la somme des opérations du fichier) ; la sauvegarde de PikaPods, elle, jamais restaurée | ce qui a été saisi depuis la dernière sauvegarde du pod |

Notes :

- **Dépôts Borg** : usage de la Storage Box 51,6 % au 16/11/2026 (529 Gio sur 1024, dont 25 Gio d'instantanés) ; le dépôt `media`, créé le 18/11, y ajoute 17,9 Go après déduplication.
- **`backup_passphrase`** : les 33 secrets d'appli dérivés (HealthLog, TREK, Dawarich…) suivent la graine `app_secrets_seed`, lue dans la clé SOPS `app_secrets_master` ([ADR 0034](adr/0034-graine-des-secrets-d-appli.md)).
- **States Tofu** : Ansible lit les sorties de `pangolin_config` par `tofu output`.

## Par sinistre

| Sinistre | Perdu | Reste |
|---|---|---|
| Panne de la VM docker ou de l'hôte Proxmox | l'état entre 01:00 et la panne | Borg de chaque appli et de la config de l'hôte (`pve_config`) ; image vzdump si le NAS tient |
| Panne du Pi | Immich en ligne tant que le Pi est absent | Borg `immich` ; le disque USB peut survivre |
| Panne du NAS | images vzdump ; miroir kDrive | films et séries chez OVH, et en partie dans kDrive (copie figée) ; Borg (config de Jellyfin, de MediaManager avec le dump de sa base ; livres, musique, clips) ; kDrive chez Infomaniak ; aucune appli de la VM docker ne garde ses données sur le NAS aujourd'hui (`nas_storage`) |
| Panne de Pangolin ou flip | accès public ; flip n'a pas d'image Hetzner | Borg ; images Hetzner de Pangolin ; ~45 min pour Pangolin (mesuré) |
| **Maison sinistrée** | VM docker, Pi, NAS (miroir kDrive, images vzdump ; MediaManager), poste (couches KeePass 0 et 1, clé age `perso` si seule) | tous les dépôts Borg (dont Immich), Pangolin et flip, kDrive, KeePass (OVH), médias (OVH ; une partie des films dans kDrive, copie figée), states, secrets (GitHub), dépôt de code |
| **Compromission** d'un hôte | ce que root de cet hôte efface de ses dépôts | les 9 instantanés (aucun sous-compte ne peut les effacer) ; les dépôts des autres hôtes. Un jeton Hetzner en écriture volé peut lever la protection de la box ([storage_box.tf](../tofu/pangolin/storage_box.tf)) |
| Compromission du poste ou d'une clé age | rien d'immédiat | l'historique git garde les anciens secrets : il faut les changer ([perte-cle-ou-poste.md](runbooks/perte-cle-ou-poste.md)) |

## Les deux points tranchés

1. **Originaux d'Immich : oui, dans Borg.** Le rôle `immich` met en sources `<immich_base_path>/library` (`UPLOAD_LOCATION=./library` dans `templates/env.j2`), `timelapse_output`, `timelapse_config`, `compose.yaml`, `.env`, et ajoute le dump PostgreSQL (`ansible/roles/immich/tasks/main.yml`). Seules exclusions : `*.log` et `*.tmp` (défauts de `borgmatic`). Ce que le test de restauration en prouve : voir la note du tableau du Pi ([restore-test/README.md](../.github/restore-test/README.md)).
2. **`/etc/pve` : sauvegardé** : Borg `pve_config`, rôle `pve_config_backup` ; restauration jouée sur un hôte jetable le 25/12/2026.
3. **Scrub Btrfs du NAS : aucun planifié par le dépôt, par choix** (UGOS n'est pas géré par Ansible : [sante-des-disques.md](runbooks/sante-des-disques.md), « Scrub Btrfs du NAS »). Rien ne montre un scrub planifié dans UGOS. Le S.M.A.R.T. est lu par Beszel (verdict global) et par `smart_check` chaque lundi (secteurs et usure, alerte sur une hausse, #1207), déployé à la main par `pve.yml` et `nas.yml`, en place sur les deux.

## Limites décidées (faits, pas des manques)

- vzdump sur le NAS seul, sans copie hors site ([ADR 0026](adr/0026-vzdump-sur-le-nas-seul.md)) : le NAS perdu, plus d'image de la VM ni du LXC.
- Écartés le 05/11/2026 par Sylvain : copie froide hors Hetzner, Borg en ajout seul (append-only), archive du courrier. Le miroir GitHub, écarté le même jour, a été repris le 10/12/2026 (rôle `git_mirror`, NAS puis Borg) : trop de dépôts pour compter sur les clones des postes. Pour les films et séries seuls, une copie froide a été décidée le 26/12/2026 (OVH, [ADR 0043](adr/0043-copie-froide-des-films.md)).
- La perte d'un compte fournisseur (Hetzner, OVH, Infomaniak, GitHub) n'est pas un scénario visé.

## Les trous

Ce que la matrice montre et qui n'est ni décidé ni couvert. Aucun achat proposé ici.

| # | Trou |
|---|---|
| 1 | **Films et séries du NAS** (1,13 To) : pas dans Borg. Comblé le 28/12/2026 : copie complète chez OVH Cold Archive, chaque nuit (ADR 0043). Reste : cette copie n'a jamais été relue ni restaurée, seules les tailles sont comparées ; celle de kDrive (`Videos/`, 502 Go) est partielle et figée ; sur place, RAID 1 et instantanés Btrfs seulement (un par jour à 00:00, 15 gardés au relevé du 17/11). Le reste des médias est aussi dans Borg (`media`), testé par échantillon. |
| 2 | **Immich, seule copie hors site** : une archive Borg par nuit ; `library` pèse 488 Go, dont 386 Go d'originaux (mesuré le 08/12/2026) ; extraction complète jouée une fois le 25/12/2026 (99 560 originaux, toutes les empreintes justes) ; le test de la CI n'en lit qu'un échantillon. |
| 3 | **Hôte Proxmox** : installation non décrite ; restauration de `/etc/pve` depuis Borg jouée sur un hôte jetable (25/12/2026), jamais sur une autre vraie machine ; VM restaurée sur une copie (25/12/2026), jamais remise en service. |
| 4 | **Scrub Btrfs du NAS** : pas de planning visible ; le dernier scrub date du 07/11/2026 (sans erreur, relevé le 25/12/2026), à régler dans UGOS. **Usure et secteurs en attente** : Beszel n'alerte que sur le verdict global ; `smart_check` (ntfy hebdomadaire sur une hausse ; `pve` et NAS à la main, le Pi par la CI) comble le trou. |
| 5 | **Rangement des clés** : les clés age `pro` et `secours` sont rangées ([perte-cle-ou-poste.md](runbooks/perte-cle-ou-poste.md) ; `secours` a une copie dans KeePass, hors de la maison). Restent sans lieu écrit : la copie hors ligne de `secours` (voulu, le dépôt est public), le mot de passe papier des KeePass et `backup_passphrase` hors SOPS. S'ils sont dans la maison, ils partent avec elle. |
| 6 | **`backup_passphrase` unique** : sa perte ferme tous les dépôts Borg. Les colonnes chiffrées de HealthLog et Dawarich suivent `app_secrets_master`. |
| 7 | **Données sans sauvegarde** : démo publique de Flip Planning (remise au dump de référence, ADR 0038), journal de Promptoramix, miroir kDrive (hors Borg), fichiers de Guestroll (bucket OVH versionné, une seule copie, ADR 0039). |
| 8 | **Le test de restauration ne prouve pas l'appli** (sauf HealthLog, Papra et Pocket ID) : ces trois-là sont démarrées avec leur `.env` archivé, dont HealthLog et Pocket ID éprouvent la clé sur une valeur chiffrée ; les autres, Nextcloud comprise (démarrage écarté, [README](../.github/restore-test/README.md)), ne sont pas démarrées. Pas de comparaison au vivant, échantillon de 20 fichiers de 5 Mio au plus, aucun contrôle de tous les blocs. Le démarrage n'a été joué que sur un dump factice : seul un vrai lancement du workflow dit s'il passe sur les vraies données. |
| 9 | **Temps de reprise** : quatre mesurés, la VM docker depuis son archive vzdump (20 min, 25/12/2026, sans la remise en service), Pangolin (45 min), flip (9 min sur un serveur jetable, sans sa remise en service derrière Pangolin, [runbook](runbooks/reconstruction-flip.md#exercice-copie-jetable)) et la VM docker reconstruite depuis Borg sur un serveur jetable (novembre 2026, environ 40 min, [runbook](runbooks/reconstruction-vm-docker.md)). Non mesurée : la réinstallation du Pi. |
| 10 | **Autres que Sylvain** : aucun document du dépôt ne s'adresse au foyer ou à la famille pour reprendre quoi que ce soit. Non vérifié ligne à ligne. |
| 11 | **Jours sans nuit réussie** : un dépôt dont le dump échoue chaque nuit garde une vieille archive qui se restaure (cas de Nextcloud en octobre 2026) ; seuls le contrôle d'âge du test (28 h) et le moniteur le voient. |
| 12 | **Classement** : les étages 1 à 3 de cette page sont une proposition ; le dépôt ne dit pas qui utilise quoi, sauf Immich, Wishlist et Jellyfin. |
