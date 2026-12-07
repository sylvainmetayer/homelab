# Un disque du NAS meurt, ou le NAS entier

Le NAS Ugreen (UGOS Pro, 192.168.1.137) range ses données sur un volume en RAID 1 (`/volume1`, 3,7 To d'après `tofu/proxmox/backup.tf`). Un RAID 1 n'est pas une sauvegarde : un disque mort se remplace, deux disques (ou le boîtier) morts font perdre ce qui n'a pas de copie ailleurs.

Les noms de menus d'UGOS et le matériel ne sont pas décrits dans le dépôt : ce qui se relève sur le NAS ou dans UGOS est regroupé à la fin, « À vérifier sur place ».

## Symptôme

- Alerte du RAID dans UGOS (volume « dégradé », « défaillant » : intitulé à relever), page S.M.A.R.T. de `nas` dans Beszel rouge (disques `sda` et `sdb` suivis, `host_vars/nas` ; `sdc` retiré depuis son décrochage du 05/11).
- Ou, plus tôt, le lundi : moniteur « S.M.A.R.T. NAS » et message ntfy (topic `scripts`) de `smart_check` sur une hausse des secteurs de `sda` ou `sdb` ([sante-des-disques.md](sante-des-disques.md)). `smart_check` est déployé sur le NAS (`nas.yml`, à la main ; timer présent au relevé du 11/11).
- Ou le NAS ne répond plus : moniteurs « Healthcheck NAS », « Certificats NAS », « kDrive vers NAS », « Backup Jellyfin » et « Backup Médias » rouges ensemble, agent Beszel `nas` hors ligne.

## Ce qui dépend du NAS

- **Archives vzdump** (VM docker, LXC newt), `/volume1/pve-backup`. Si le NAS manque : le job de 21:00 échoue, **plus aucune image** des deux invités. Copie ailleurs : aucune ([ADR 0026](../adr/0026-vzdump-sur-le-nas-seul.md)) ; Borg garde les applis.
- **Jellyfin**, configuration et base. Jellyfin et `media.sylvain.cloud` tombent. Copie : Borg, `backup/nas/jellyfin`.
- **Médias** (`/volume1/media`) : perdus avec les deux disques.
  - Livres, livres audio, musique et clips de jeux : Borg, `backup/nas/media`.
  - **Films et séries : aucune copie dans le dépôt**, Borg ne les prend pas, le miroir kDrive les exclut ; il reste les instantanés d'UGOS, sur les mêmes disques. Copie éventuelle ailleurs : « À vérifier sur place ».
- **Copie de kDrive** (`/volume1/kdrive`) : le miroir et `versions/` disparaissent. Copie : kDrive lui-même (hors films et séries exclus, `host_vars/nas`).
- **MediaManager** (essai) : tombe. Configuration et dump de la base dans Borg ([README du rôle](../../ansible/roles/mediamanager/README.md)).
- **Machine learning d'Immich** (`immich_ml`, [README](../../ansible/roles/immich_ml/README.md)) : Immich retombe sur le ML du Pi, plus lent. Rien à sauver : modèles retéléchargés ; l'URL du NAS vit dans les réglages d'Immich.
- **Traefik du NAS** (`nas_proxy`) et Newt du site `nas` : `media.`, `nas.` et `mediamanager.sylvain.cloud` tombent. Rien à sauver : certificats redemandés, identifiants Newt dans le state de `pangolin_config`.
- **Configuration d'UGOS** (exports, `smb.conf`, `smbshare.conf`, `crontab`, `sshd_config`) : à relire dans l'archive avant de refaire les partages. Copie : Borg, `backup/nas/ugos_config`. **Pas** les comptes, droits et règles d'instantanés d'UGOS (base interne), ni la config de la Bbox : à refaire à la main.
- **Borgmatic du NAS** (02:30) : plus de sauvegarde de Jellyfin ni des médias (`media`). Clé et configs sous `/volume1/docker/borgmatic`, refaites par `nas.yml`.

Ne dépendent pas du NAS : la VM docker, le LXC newt, le Pi (hors le ML d'Immich), Pangolin, flip (aucune appli n'utilise le rôle `nas_storage` aujourd'hui).

## Diagnostic

```mermaid
flowchart TD
    A[Alerte RAID, S.M.A.R.T. ou NAS muet] --> B{Le NAS répond ?}
    B -->|oui| C{Un ou deux disques fautifs ?}
    C -->|un| D[A : copier les archives vzdump, remplacer, reconstruire]
    C -->|deux| E[B : NAS neuf, tout depuis Borg]
    B -->|non| F{Disques sains ?}
    F -->|oui| G[Les monter dans un boîtier Ugreen identique avant de formater]
    F -->|non| E
```

1. Un disque ou deux ? Regarder dans UGOS (gestionnaire de stockage : nom du menu à relever) et dans Beszel. Noter le **numéro de série** du disque fautif : c'est lui qu'on retire, pas le voisin.
   - D'après `host_vars/nas`, `sda` et `sdb` (4 To) sont la paire du RAID : `md1` en raid1 sur `sda2` et `sdb2` (relevé du 05/11).
   - `cat /proc/mdstat` donne `[UU]`, et `[U_]` ou `[_U]` si un disque manque.
   - `sdc` est un disque USB, hors RAID.
2. Le disque restant est-il sain ? Regarder son S.M.A.R.T. avant tout (Beszel). S'il est douteux, copier d'abord ce qui compte (Réparation A, étape 1).
3. Les sauvegardes sont à jour : moniteurs « Backup Jellyfin », « Backup Médias » et « kDrive vers NAS » verts avant la panne.

## Réparation

### A. Un disque mort, le volume est dégradé

1. **Pendant la reconstruction, le disque restant est seul.** Copier les deux dernières archives vzdump vers le poste si la place le permet (`/mnt/pve/nas-backup/dump/` sur l'hôte Proxmox, ~50 Gio pour la VM). Ne pas lancer de nouveau vzdump pour cela : `keep-last=2` ferait élaguer la plus ancienne.
2. Remplacer le disque (même capacité ou plus, modèle pour NAS ; le modèle actuel est dans `host_vars/nas`). Échange à chaud ou NAS éteint : notice du boîtier.
3. Lancer la réparation du volume dans UGOS (nom de l'assistant à relever). Compter des heures. Les tâches de 21:00 (vzdump), 02:30 (borgmatic) et 04:00 (kDrive) ralentissent la reconstruction et en sont ralenties ; un échec isolé de l'une d'elles pendant ce temps n'est pas grave.
4. Rien à rejouer sur Ansible si les données sont revenues. Si UGOS a été touché : `ansible-playbook nas.yml --check --diff` ([mises-a-jour-hotes.md](mises-a-jour-hotes.md), « Après »).

### B. Les deux disques, ou le NAS entier

1. **Constater ce qui est perdu** avec la liste ci-dessus. Si les disques sont sains et seul le boîtier est mort : essayer de les monter dans un boîtier Ugreen identique (reprise du RAID par UGOS : à vérifier) avant de les formater.
2. **NAS neuf, dans UGOS** :
   - IP `192.168.1.137` (en DHCP : réservation de la Bbox, relevé du 11/11, à refaire avec la MAC du NAS neuf, [bbox-remplacee.md](bbox-remplacee.md)) ;
   - compte `sylvain` avec la clé SSH ;
   - volume RAID 1 ;
   - application Docker d'UGOS (elle crée le dossier partagé `docker`) ;
   - dossiers partagés `media`, `kdrive` (instantanés réglés à la main), `pve-backup` (corbeille décochée, ni SMB ni autre utilisateur).
   Détails : [README de nas_storage](../../ansible/roles/nas_storage/README.md), [kdrive-nas.md](kdrive-nas.md), [sauvegarde-et-restauration.md](sauvegarde-et-restauration.md). Autre IP : `grep -rn 192.168.1.137` dans le dépôt (DNS `tofu/dns`, ressources privées de `pangolin_config`, `nas_backup` de `tofu/proxmox`, `known_hosts`, Blocky), à changer partout.
3. **Clé d'hôte** : la relever sur le NAS par un canal sûr (écran branché ou terminal d'UGOS), jamais par `ssh-keyscan`, puis remplacer la ligne `nas` d'`ansible/known_hosts` par PR ([cle-hote-ssh-changee.md](cle-hote-ssh-changee.md)).
4. **Dans l'ordre**, depuis `ansible/`, toujours `--check --diff` d'abord :
   ```bash
   ansible-playbook nas.yml --tags setup   # dc@, borgmatic, clé SSH du NAS
   ansible-playbook backup.yaml            # l'autorise chez backup-nas
   ansible-playbook nas.yml                # le reste, export pve-backup compris
   ```
   Jellyfin démarre à vide : c'est sans conséquence tant qu'on l'arrête avant l'étape 5.
5. **Jellyfin depuis Borg** :
   1. Arrêter l'unité (système, sur le NAS) : `sudo systemctl stop dc@jellyfin`.
   2. Extraire avec l'enrobage :
      ```bash
      sudo /volume1/docker/borgmatic/borgmatic --config /volume1/docker/borgmatic/borgmatic.d/jellyfin.yaml extract --archive latest --destination /volume1/docker/borgmatic/restore
      ```
      Le conteneur n'a ni `CHOWN` ni `FOWNER` : borg ne rend alors pas les propriétaires et tout sort en `root:root`, sans erreur (vérifié le 2026-11-10 sur `config/config` de Jellyfin : `0:0` sans, `1000:10` avec).
   3. Pour garder les propriétaires, lancer à la main `sudo docker compose --file /volume1/docker/borgmatic/compose.yaml run --rm --cap-add CHOWN --cap-add FOWNER borgmatic --config … extract …`, ou `chown -R 1000:10` sous `config/` avant le redémarrage.
   4. Recopier `config/` sous `/volume1/docker/jellyfin/`.
   5. Remettre les copies SQLite (`find /volume1/docker/borgmatic/restore -name '*.db'` : sous `var/lib/borgmatic-sqlite/jellyfin/`, monté au même chemin dans le conteneur, [README de borgmatic](../../ansible/roles/borgmatic/README.md) ; procédure SQLite dans [sauvegarde-et-restauration.md](sauvegarde-et-restauration.md)), puis redémarrer.
   6. Médias : livres, livres audio, musique et clips de la même façon avec `media.yaml` (ils sortent sous `restore/volume1/media/`, à recopier dans le dossier partagé). Films et séries : depuis la copie que Sylvain aura (à vérifier).
6. **vzdump** : sur l'hôte Proxmox, `pvesm status` doit montrer `nas-backup` actif (un montage resté bloqué se reprend quand le NAS répond : à vérifier). Tant qu'aucune archive n'existe, **les invités n'ont aucune image** : lancer tout de suite :
   ```bash
   vzdump 100 200 --storage nas-backup --mode snapshot --compress zstd
   ```
7. **kDrive** : la première copie se refait à la main ([kdrive-nas.md](kdrive-nas.md), `kdrive_sync_timer_enabled`). L'historique `versions/` est perdu.
8. **MediaManager** : extraire configuration et dump comme Jellyfin à l'étape 5 (`mediamanager.yaml`, avec `--cap-add CHOWN --cap-add FOWNER` pour garder les propriétaires), rejouer la base depuis le dump (README du rôle, « Sauvegarde »). La clé WireGuard vient de SOPS (`mediamanager_wireguard_private_key`). Voir [mediamanager-nas.md](mediamanager-nas.md).

## Vérification

- `https://media.sylvain.cloud` et `https://nas.sylvain.cloud` répondent.
- Moniteurs verts : « Healthcheck NAS », « Certificats NAS » (le certificat est redemandé par DNS-01 : limites de Let's Encrypt à vérifier si on enchaîne les essais), « Backup Jellyfin » et « Backup Médias » (après 02:30), « kDrive vers NAS ».
- Depuis l'hôte Proxmox : `showmount -e 192.168.1.137` liste `/volume1/pve-backup 192.168.1.26`, et une archive neuve est dans `/mnt/pve/nas-backup/dump/`.
- Agent Beszel `nas` en ligne, S.M.A.R.T. lisible.

## Prévention

- Surveiller le S.M.A.R.T. de `nas` dans Beszel ; remplacer un disque qui se dégrade avant qu'il meure. Beszel ne voit que le verdict global, pas les secteurs en attente : contrôle trimestriel et scrub Btrfs dans [sante-des-disques.md](sante-des-disques.md).
- Le point faible reste ADR 0026 : les archives vzdump n'existent que sur ce NAS. Une copie hors du NAS (même du seul LXC, qui est petit) réduit le trou.
- Les médias n'ont qu'une copie : décider d'une sauvegarde ou l'assumer.

## À vérifier sur place

**Interface d'UGOS** (une séance, NAS sain) :

- Le nom du menu de stockage (gestionnaire de stockage, Diagnostic 1).
- Stockage, volume `volume1` : l'intitulé exact de l'alerte d'un RAID dégradé, le nom de l'assistant de réparation (A.3), et s'il existe un scrub planifié ([sante-des-disques.md](sante-des-disques.md), « Scrub Btrfs du NAS » : aucun au relevé du 05/11, un terminé le 07/11, aucune planification trouvée au relevé du 18/11).
- Instantanés : rétention du dossier `media` (un par jour à 00:00 au relevé du 11/11 ; `kdrive` : un par jour, 14 jours, [kdrive-nas.md](kdrive-nas.md)).
- Réseau : la MAC du NAS, que vise le bail réservé `192.168.1.137` de la Bbox (le NAS est en DHCP, relevé du 11/11).
- Terminal ou SSH d'UGOS : un moyen de lire la clé d'hôte sans réseau (B.3).

**Boîtier et disques** :

- Notice du DXP2800 : échange à chaud des disques, ou NAS éteint (A.2) ; reprise d'un RAID d'UGOS dans un boîtier identique (B.1).
- BIOS : « Restore on AC Power Loss », attendu « Power On » ou « Last State » ([coupure-de-courant.md](coupure-de-courant.md)).

**Hors du NAS** :

- Uptime Kuma : le moniteur « S.M.A.R.T. NAS » reçoit des pushes, preuve que `smart_check` est déployé sur le NAS (`nas.yml --tags smart_check`, à la main, [sante-des-disques.md](sante-des-disques.md)).
- Existe-t-il une copie des médias ailleurs (disque, autre lieu) ? Sinon, B.5 n'a rien à remettre pour eux.
- Hôte Proxmox, une fois le NAS revenu après une coupure : `pvesm status` montre `nas-backup` actif sans intervention (montage resté bloqué, B.6).

## Historique

- 2026-11-05 : `sdc` retiré du suivi après son décrochage ; relevé du RAID (`md1`, `[UU]`), aucun scrub Btrfs.
- 2026-11-07 : un scrub de `/volume1` terminé (3 h 18 pour 1,93 Tio).
- 2026-11-10 : propriétaires de `config/config` de Jellyfin vérifiés (`0:0` sans `CHOWN`/`FOWNER`, `1000:10` avec).
- 2026-11-11 : relevé en lecture seule, en SSH sur le NAS (UGOS 1.21.1.0016).
  - RAID : `md1`, RAID 1 sur `sda2` et `sdb2`, `[2/2] [UU]`, sain.
  - Scrub Btrfs : seul celui du 07/11 ; rien ne dit dans le système qu'il est planifié (`e2scrub_all.timer` ne concerne pas Btrfs).
  - Instantanés : 35 au total, un par jour à 00:00 pour `media`, `pve-backup` et `kdrive` (`@snapshot/share_folder/<dossier>/GMT+01_<date>`) : le dossier `media` en a donc bien, sur les mêmes disques.
  - Réseau : `192.168.1.137` obtenue **par DHCP** (sur `eth0`), pas fixée dans UGOS : elle dépend d'un bail réservé dans la Bbox. MAC à relever sur place, hors du dépôt.
  - `smart-check.timer` déployé (dernier passage le 09/11), ainsi que `borgmatic.timer` (02:30) et `kdrive-sync.timer` (04:00).
  - Hôte Proxmox : `nas-backup` actif (`pvesm status`).
- 2026-11-18 : toujours ce seul scrub, `pool_cron_plan` vide ([sante-des-disques.md](sante-des-disques.md), « Historique : relevés »).
- Restent à voir sur place : les menus d'UGOS, la notice du boîtier, le BIOS, le bail réservé dans la Bbox, une copie éventuelle des médias ailleurs.
