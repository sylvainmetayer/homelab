# Sauvegarde en échec, restauration d'une appli depuis Borg

Joués le 25/12/2026 : la restauration Borg du NAS (Jellyfin, [disque-nas-mort.md](disque-nas-mort.md), étape 5) et la mise en place d'un dépôt copié (point 7, sur un dépôt d'essai). Jamais joué de bout en bout : la copie depuis un vrai instantané de la Storage Box, enchaînée jusqu'à la mise en place sur un vrai dépôt (voir [runbooks/README](README.md#jamais-joues)).

Rappels : borgmatic tourne en **root** (`/root/.local/bin/borgmatic`), une
config par appli dans `/etc/borgmatic.d/<app>.yaml`, lancées toutes ensemble
par `borgmatic.timer` à 01:00. Chaque hôte parle à **son** sous-compte de la
Storage Box (`backup-<hôte>`, port 23, clé
`/root/.ssh/borgmatic_storage_box_ed25519`, alias SSH `backup_storage_box`
dans `/root/.ssh/config`).

Exception, le **NAS** (Jellyfin) : rien n'est installé sous UGOS, borgmatic
tourne dans son image (`docker compose run --rm`), lancé par le même
`borgmatic.timer`, à 02:30. Partout ci-dessous, y remplacer
`/root/.local/bin/borgmatic` par l'enrobage
`/volume1/docker/borgmatic/borgmatic` et `/etc/borgmatic.d` par
`/volume1/docker/borgmatic/borgmatic.d` (monté aussi en `/etc/borgmatic.d`
dans le conteneur) ; clé et `known_hosts` dans
`/volume1/docker/borgmatic/ssh/`. Pas d'alias `backup_storage_box` :
`sudo /volume1/docker/borgmatic/borgmatic --config
/volume1/docker/borgmatic/borgmatic.d/jellyfin.yaml list` teste aussi
l'accès au sous-compte. Le conteneur disparaît après chaque commande :
extraire vers un dossier monté (`--destination
/volume1/docker/borgmatic/restore`), jamais vers un chemin du seul conteneur.
`sqlite3` est celui de l'image. Le conteneur n'a ni `CHOWN` ni `FOWNER` :
un `extract` par l'enrobage sort tout en `root:root`, sans erreur. Pour
garder les propriétaires, `sudo docker compose --file
/volume1/docker/borgmatic/compose.yaml run --rm --cap-add CHOWN --cap-add
FOWNER borgmatic --config … extract …`
([disque-nas-mort.md](disque-nas-mort.md), étape B.5).

## Symptôme

- Le moniteur push de sauvegarde de l'appli (groupe Backups d'Uptime Kuma)
  passe DOWN : le run a signalé un échec, ou aucun push depuis 26 h
  (`uptimekuma_monitor_push.backup`, `tofu/pangolin_config/websites.tf`,
  fenêtre `local.backup_push_interval`).
- Ou : `borgmatic.service` en `failed` sur l'hôte.
- Ou : des données à récupérer (fausse manipulation, base corrompue).

## Diagnostic

```mermaid
flowchart TD
    A[Moniteur Backup rouge ou borgmatic.service failed] --> B[journalctl -u borgmatic.service -n 300]
    B --> C{Message}
    C -->|Permission denied publickey| D[Hôte neuf : setup, backup.yaml, playbook de l'hôte]
    C -->|Host key verification failed| E[known_hosts de root : tag backup]
    C -->|Failed to create/acquire the lock| F[pgrep -a borg vide : break-lock]
    C -->|mariadb-dump, pg_dump, sqlite3| G[Remettre la base en route : appli-en-panne.md]
    C -->|passphrase incorrect| H[backup_passphrase changée sans migrer les dépôts]
    D --> V[Run à la main, moniteur UP]
    E --> V
    F --> V
    G --> V
```

Sur l'hôte de l'appli (exemple : `rss` sur la VM docker).

```bash
systemctl status borgmatic.timer borgmatic.service
sudo journalctl -u borgmatic.service -n 300 --no-pager
```

Ne pas lancer `journalctl --since -30days` sur la VM docker : lire tout le
journal sur son disque (SSD SATA d'entrée de gamme de l'hôte) fait monter la charge à plus de 30.

Erreurs courantes :

| Message | Cause probable |
|---|---|
| `Permission denied (publickey)` | la clé de root n'est pas autorisée chez le sous-compte (hôte neuf ou reconstruit) |
| `Host key verification failed` | clé d'hôte de la Storage Box absente de `/root/.ssh/known_hosts` |
| `Failed to create/acquire the lock` | un run précédent interrompu a laissé un verrou |
| erreur de `mariadb-dump` / `pg_dump` | conteneur de la base arrêté ou renommé |
| erreur `sqlite3` | base SQLite déplacée ou supprimée depuis le déploiement |
| `passphrase supplied … is incorrect` | `backup_passphrase` changée dans SOPS sans migrer les dépôts |

Tester à la main :

```bash
sudo ssh backup_storage_box ls                      # le sous-compte répond-il ?
sudo /root/.local/bin/borgmatic --config /etc/borgmatic.d/rss.yaml list
sudo /root/.local/bin/borgmatic --config /etc/borgmatic.d/rss.yaml --verbosity 1   # un run complet de cette appli
```

## Réparation

- **Clé non autorisée** (hôte neuf ou reconstruit) : l'ordre de
  `ansible/backup.yaml`.

  ```bash
  cd ansible
  ansible-playbook <playbook de l'hôte> --tags setup   # le rôle borgmatic génère la clé
  ansible-playbook backup.yaml                          # l'autorise chez le sous-compte
  ansible-playbook <playbook de l'hôte>                 # repo-create et configs borgmatic
  ```

  `backup.yaml` lit la clé de `docker`, `pi`, `pangolin`, `flip`, `nas`, `pve` et
  `demo-planning` et **refuse tout si l'une manque** (hôte pas encore reconstruit) : le
  limiter aux hôtes présents (pas `--limit`) par
  `-e '{"backup_storage_box_hosts": ["docker"]}'` (liste à adapter : `-e` remplace la variable de `host_vars/backups`, sur laquelle bouclent la vérification des clés et les envois ; la première play vise toujours les sept hôtes, un absent y sort « UNREACHABLE » : pas essayé). Les reconstructions
  ([perte-totale-maison.md](perte-totale-maison.md),
  [reconstruction-flip.md](reconstruction-flip.md),
  [reconstruction-demo-planning.md](reconstruction-demo-planning.md)) renvoient ici.

- **Verrou orphelin** (aucun borgmatic en cours, `pgrep -a borg` vide) :

  ```bash
  sudo /root/.local/bin/borgmatic --config /etc/borgmatic.d/rss.yaml break-lock
  ```

- **Dump en échec** : remettre la base en route
  ([appli-en-panne.md](appli-en-panne.md)), puis relancer un run.
- **Config borgmatic fausse ou périmée** : redéployer la partie sauvegarde
  du rôle : `ansible-playbook docker.yml --tags backup`.

## Restaurer une appli

La procédure pas à pas (arrêt, `borgmatic extract`, copie, `borgmatic
restore` des dumps SQL, cas SQLite) est dans
[../backup-restore.md](../backup-restore.md). Les points à ne pas rater :

1. **Arrêter l'appli** avant : `systemctl --user stop dc@rss` (Pangolin :
   `sudo systemctl stop pangolin`).
2. **Choisir l'archive** : `borgmatic list` montre les archives
   `<app>-<date>` ; `--archive latest` prend la dernière.
3. **Extraire dans un dossier de travail**, jamais directement sur `/` :
   `--destination /root/restore/<app>`. Les chemins n'ont pas de `/`
   initial. borgmatic y met aussi, hors des sources de l'appli, ses
   dumps SQL (`borgmatic/postgresql_databases/<conteneur>:<port>/<base>`,
   format custom de `pg_restore`) et **toutes** les configs
   `etc/borgmatic.d/*.yaml` de l'hôte (amorçage de `borgmatic config bootstrap`).
4. **Bases PostgreSQL / MariaDB** : le **conteneur de base seul** démarré
   (`docker compose up -d <base>` dans `/opt/apps/<app>`), l'appli arrêtée
   (sinon elle écrit ou migre pendant le rejeu), puis `borgmatic restore
   --config /etc/borgmatic.d/<app>.yaml --archive latest`. borgmatic joint
   la base par l'IP du conteneur avec le client **de l'hôte** (`pg_restore`
   17.11 sur la VM docker, qui lit les dumps de PostgreSQL 18.6 ; s'il
   refusait un dump plus récent, le rejouer avec celui du conteneur :
   [healthlog.md](healthlog.md#restauration-depuis-borg)).
5. **Bases SQLite** : la copie est dans l'archive sous
   `var/lib/borgmatic-sqlite/<app>/`, nommée d'après son chemin d'origine
   (`/` remplacés par `_`) ; la base vivante est exclue de l'archive, donc
   recopier le dossier de l'appli ne la remplace pas. Vérifier la copie
   (`sqlite3 <copie> 'PRAGMA integrity_check'` : `ok`). Appli arrêtée, la
   remettre en place en supprimant les `-wal` et `-shm` de l'ancienne (un
   WAL resté là serait rejoué sur la copie), puis lui rendre son
   propriétaire : la copie sort `root:root` (`stat -c %u:%g` sur l'ancienne
   avant, `chown` après ; `borgmatic/defaults/main.yml`). Elle sort aussi en
   `journal_mode=delete` (`VACUUM INTO`) : si l'ancienne était en WAL
   (`sqlite3 <ancienne> 'PRAGMA journal_mode'` avant), remettre la copie en
   WAL avant de démarrer l'appli (`sqlite3 <copie> 'PRAGMA
   journal_mode=WAL'`), sinon le hook de sauvegarde, qui choisit à chaque run
   d'après ce mode, passe à `.backup`, qui ne finit jamais sur une base
   écrite sans cesse (README du rôle `borgmatic`).
6. **Second passage Ansible, une fois les données restaurées.** Sur un hôte
   neuf, les applis ont d'abord démarré à vide : Ansible ne repère une base
   SQLite (copie cohérente avant sauvegarde, exclusion du fichier vivant) que
   si le fichier existe, donc au premier passage elle n'était pas là. Rejouer
   la partie sauvegarde après la restauration (`ansible-playbook docker.yml
   --tags backup`, idem `pi.yml`, `nas.yml` à la main), sinon la base vivante
   part à chaud chaque nuit ; vérifier que l'archive suivante contient
   `var/lib/borgmatic-sqlite`. Et **ne pas passer ce `--tags backup` avant** la
   restauration : une archive de bases vides s'ajouterait aux dépôts de
   production et compterait dans la rétention (la sauvegarde de 01:00 d'une
   appli encore vide : arrêter son `borgmatic.timer`). Les copies jetables
   (`drill`) utilisent `--tags app` ([reconstruction-vm-docker.md](reconstruction-vm-docker.md), T3).
7. **Dépôt lui-même effacé ou abîmé** : les snapshots de la Storage Box
   (9 quotidiens, `tofu/pangolin/storage_box.tf`) se lisent depuis le compte
   principal. La lecture de `.zfs` et la copie depuis un vrai instantané ont
   été jouées à blanc ; la mise en place (les deux `mv`) a été jouée le
   25/12/2026 sur un dépôt d'essai créé pour cela depuis demo-planning (Borg
   1.4.5), pas sur un vrai dépôt.
   - *Le shell de la Storage Box n'exécute qu'une commande par connexion* :
     `ssh -p 23 <compte> cmd1; cmd2` ne lance que `cmd1`. Une connexion par
     commande.
   - *Vérifier d'abord que le dossier est visible* (depuis le poste, clé
     `perso` ou `pro` du compte principal, jamais un sous-compte : leur racine
     est un sous-dossier, ils ne voient pas `.zfs`) :
     `ssh -p 23 <uXXXXXX>@<uXXXXXX>.your-storagebox.de ls .zfs/snapshot` (un
     dossier par snapshot : `Automatic-<date>T<heure>` pour les quotidiens).
     `.zfs` absent : voir le dernier point.
   - *Ne pas faire « Rollback »* (console ou `rollback_snapshot`) : il efface
     les snapshots plus récents et tout ce qui a été écrit depuis, pour tous
     les hôtes.
   - *Copier le dépôt **à côté***, sans toucher à l'existant (côté serveur :
     2,1 Go en moins d'une minute) :
     `ssh -p 23 <compte> cp -a .zfs/snapshot/<snapshot>/backup/<hôte>/<app> backup/<hôte>/<app>.restaure`.
     La copie est dans le dossier du sous-compte de l'hôte, qui la voit donc
     comme `./<app>.restaure`.
   - *Prouver la copie depuis l'hôte, avec un dossier Borg à part.* La copie
     porte le **même identifiant de dépôt** que l'original : ouverte avec le
     dossier Borg habituel de root, elle y ferait enregistrer son adresse à la
     place de celle du vrai dépôt, et la sauvegarde suivante s'arrêterait sur
     « repository was previously located at… ». D'où `BORG_BASE_DIR` :
     ```bash
     R=ssh://<sous-compte>@<serveur du sous-compte>/./<app>.restaure
     B="sudo env -C /root/restore-drill/<app> PATH=/root/.local/bin:/usr/bin:/bin BORG_BASE_DIR=/root/restore-drill/borg-base /root/.local/bin/borgmatic -c /etc/borgmatic.d/<app>.yaml borg"
     sudo mkdir -p -m 700 /root/restore-drill/borg-base /root/restore-drill/<app>
     $B list --bypass-lock --last 3 $R          # dernière archive : la nuit du snapshot
     $B check --bypass-lock --repository-only $R
     $B extract --bypass-lock --dry-run --list $R::<archive>
     ```
     (`borgmatic … borg` reprend la passphrase et la clé SSH de la
     configuration de l'appli ; le message « supported natively » est sans
     effet ; `env -C` : borg extrait dans le dossier courant, où un compte
     non root ne peut pas `cd`). Pour une preuve complète, extraire le dump
     dans `/root/restore-drill/<app>` (`$B extract --bypass-lock
     $R::<archive> borgmatic/`) et lire son en-tête et sa dernière ligne.
     **NAS** (borgmatic en conteneur, README du rôle `borgmatic`) : ni
     `/root/.local/bin/borgmatic` ni `BORG_BASE_DIR` n'y passent tels quels,
     passer par le conteneur ; non joué.
   - *Mettre en place* (joué le 25/12/2026 sur un dépôt d'essai : `cp -a` après une première archive, deuxième archive, puis les deux `mv`, une connexion par commande, tous à 0 ; un sous-compte fait ces `cp` et `mv` dans son propre dossier ; Borg refuse d'ouvrir avec le message cité ci-dessous, et après suppression de `security/<id>` et `cache/<id>` la liste, une nouvelle archive et `check --repository-only` passent) : arrêter `borgmatic.timer` sur l'hôte,
     `mv` de l'ancien dépôt en `<app>.efface` puis de `<app>.restaure` à sa
     place (une connexion par `mv`). Le dossier Borg habituel de root connaît
     ce dépôt dans un état plus récent que la copie : borg refuserait de
     l'ouvrir (« Cache, or information obtained from the security directory
     is newer than repository »). Effacer ce qu'il en garde, d'après
     l'identifiant relevé **avant** les `mv` par `$B info --bypass-lock $R`
     (« Repository ID ») :
     `sudo rm -rf /root/.config/borg/security/<id> /root/.cache/borg/<id>`.
     Puis relancer une sauvegarde (`systemctl start borgmatic.service`),
     `borg check --repository-only` avec le dossier Borg habituel, et
     **rallumer `borgmatic.timer`** (`systemctl start borgmatic.timer`).
   - *Nettoyer un essai* : `sudo rm -rf /root/restore-drill/<app>
     /root/restore-drill/borg-base` sur l'hôte, puis
     `ssh -p 23 <compte> rm -r backup/<hôte>/<app>.restaure`.
   - *Dossier `.zfs` absent* : il dépend de `zfs_enabled = true` dans
     `access_settings` de `hcloud_storage_box.backups`
     (`tofu/pangolin/storage_box.tf`). Le réglage est épinglé : un plan de
     `tofu/pangolin` signale toute désactivation.

## Lire un dépôt depuis un autre hôte (sous-compte `restore-test`)

Sans configuration borgmatic sur la machine (hôte neuf, poste de Sylvain, copie
jetable), un dépôt se lit avec le sous-compte en lecture seule `restore-test`,
vérifié à la répétition de [reconstruction-pangolin.md](reconstruction-pangolin.md) :

- clé : `tofu output -raw storage_box_restore_test_ssh_private_key` dans
  `tofu/pangolin` (le state, donc les clés S3 des SOPS : étage 1 de
  [perte-totale-maison.md](perte-totale-maison.md)) ; si le state est
  illisible, le compte principal de la Storage Box se gère dans la console
  Hetzner (créer un accès : à vérifier) ;
- dépôt : `ssh://<user>@<server>:23/./pangolin/pangolin` pour celui de Pangolin
  (les autres suivent la forme `<hôte>/<app>`) ; `<user>` et `<server>` :
  outputs `storage_box_restore_test_username` et `_server` ;
- clé d'hôte : `backup_storage_box_host_key` pour `[<server>]:23` ;
- phrase de passe : `backup_passphrase` (SOPS) ;
- `borg --bypass-lock` (lecture seule : ni verrou ni écriture), par exemple
  `borg list --bypass-lock <dépôt>` ([intrusion-premiere-heure.md](intrusion-premiere-heure.md),
  étape 5).

Depuis la racine d'un clone neuf, clé age en place et `mise run init-pangolin`
fait (assemblé de ce qui précède, pas encore rejoué tel quel) :

```bash
umask 077; d=$(mktemp -d)
t() { mise exec -- tofu -chdir=tofu/pangolin output -raw "storage_box_restore_test_$1"; }
t ssh_private_key > "$d/cle"
u=$(t username); s=$(t server)
echo "[$s]:23 $(sed -n 's/^backup_storage_box_host_key: *"\(.*\)"/\1/p' ansible/group_vars/all/variables.yml)" > "$d/hotes"
export BORG_RSH="ssh -i $d/cle -o IdentitiesOnly=yes -o UserKnownHostsFile=$d/hotes"
export BORG_PASSCOMMAND="mise --no-env x -- sops decrypt --extract '[\"backup_passphrase\"]' $PWD/secrets/ansible.sops.yaml"
borg list --bypass-lock --last 3 "ssh://$u@$s:23/./pangolin/pangolin"
rm -r "$d"   # la clé privée
```

Cette route lit seulement : elle ne remplace pas `backup.yaml` pour qu'un hôte
neuf écrive à nouveau dans son dépôt.

## Restauration d'essai (sans toucher à l'appli)

Dans `/root/restore-drill/<app>` (`0700`, root), jamais sur `/` ni dans
`/opt/apps`, l'appli vivante laissée en marche. Déjà faite pour HealthLog et Papra.

- **PostgreSQL** : base jetable de la même image, en tmpfs, sans port
  publié ni `newt`, et `borgmatic restore --container <conteneur jetable>`
  y détourne le rejeu ; l'appli jetable sur un réseau `--internal` prouve
  que la clé de l'archive ouvre les colonnes chiffrées. Commandes :
  [healthlog.md](healthlog.md#restauration-dessai-sans-toucher-a-lappli).
- **SQLite et fichiers** (exemple Papra, 795 Mo, extract en 21 s), en root :

  ```bash
  d=/root/restore-drill/papra
  install -d -m 0700 $d
  /root/.local/bin/borgmatic --config /etc/borgmatic.d/papra.yaml extract --archive latest --destination $d
  for f in $d/var/lib/borgmatic-sqlite/papra/*.sqlite; do sqlite3 -readonly "$f" 'PRAGMA integrity_check'; done   # ok
  db=$d/var/lib/borgmatic-sqlite/papra/opt_apps_papra_app-data_db_db.sqlite
  q='select count(*), sum(original_size) from documents'
  sqlite3 -readonly "$db" "$q"; sqlite3 -readonly 'file:/opt/apps/papra/app-data/db/db.sqlite?mode=ro' "$q"
  # un échantillon de fichiers : empreinte de la base = copie restaurée = fichier vivant
  sqlite3 -separator ' ' -readonly "$db" 'select original_sha256_hash, original_storage_key from documents order by random() limit 5' |
    while read -r h k; do
      echo "$h  $d/opt/apps/papra/app-data/documents/$k"
      echo "$h  /opt/apps/papra/app-data/documents/$k"
    done | sha256sum -c --quiet && echo 'échantillon OK'
  ```

  Un échantillon, pas tout : le disque de la VM docker est lent.

Ranger ensuite : `sudo rm -rf /root/restore-drill/<app>`.

## Vérification

```bash
sudo /root/.local/bin/borgmatic --config /etc/borgmatic.d/rss.yaml --verbosity 1
sudo /root/.local/bin/borgmatic --config /etc/borgmatic.d/rss.yaml list --last 1
```

Le moniteur push repasse UP. Après une restauration : l'appli répond, et ses
données sont celles attendues.

## Prévention

- Une restauration d'essai de temps en temps (plus haut) : c'est le seul vrai test d'une
  sauvegarde. Le test de restauration de la CI
  (`.github/restore-test/README.md`) rejoue les bases et extrait 20
  fichiers chaque quinzaine, sans les comparer au vivant ni démarrer
  l'appli (la clé de chiffrement de HealthLog n'y est pas éprouvée).
- Garder `backup_passphrase` hors du seul SOPS (gestionnaire de mots de
  passe) : sans elle, aucun dépôt ne s'ouvre.
- borgmatic vérifie le dépôt toutes les 2 semaines et les archives tous les
  mois (`checks:` du modèle `app.yaml.j2`).

## Sauvegarde vzdump de Proxmox (VM docker, LXC newt)

Borg sauvegarde les applis ; le job vzdump de Proxmox (`tofu/proxmox/backup.tf`,
21:00, `keep-last=2`) sauvegarde la VM docker (id 100) et le LXC newt (200)
entiers, sur le storage `nas-backup` : l'export NFS `/volume1/pve-backup` du
NAS (`host_vars/nas`, publié par `nas.yml` pour l'IP de l'hôte, 192.168.1.26).
Plus sur `local` : la racine de l'hôte (94 Go) ne tient pas trois archives de la
VM docker (vzdump écrit la nouvelle avant d'élaguer les anciennes).

À refaire pour un NAS ou un hôte neuf, dans l'ordre :

1. UGOS : dossier partagé `pve-backup`, corbeille décochée, sans instantanés
   (ou avec une rétention courte : une archive élaguée reste sinon dans les
   instantanés), sans partage SMB ni accès d'autres utilisateurs : les
   archives ne sont pas chiffrées (disque entier de la VM docker, donc les
   secrets de toutes les applis) et UGOS les crée en 0777.
2. `ansible-playbook nas.yml` (depuis `ansible/`), puis depuis l'hôte :
   `showmount -e 192.168.1.137` liste `/volume1/pve-backup 192.168.1.26`.
3. `tofu/proxmox` : `tofu init` (le lock versionné fixe le provider ≥ 0.116),
   `tofu plan` (le storage `nas-backup` et le job), `tofu apply`, puis
   `ansible-playbook pve.yml --tags vzdump` (`tmpdir: /var/tmp` dans
   `/etc/vzdump.conf`).
4. Lancer le job une fois (Datacenter → Sauvegarde → Exécuter maintenant).

Diagnostic d'un échec : le journal de la tâche (interface, ou
`/mnt/pve/nas-backup/dump/*.log`), `pvesm status` (`nas-backup` actif ?), un
`No space left on device` (le job écrit sur `local` au lieu de `nas-backup` : relire
son `storage` ; faire de la place sur `local` en retirant ses anciennes archives
`/var/lib/vz/dump/vzdump-*`, ~51 Gio pour deux archives de la VM docker), un
`tar: …/vzdump-lxc-200-….tmp: Cannot open: Permission denied` (dossier
temporaire sur le NFS, que le tar du LXC non privilégié ne peut pas ouvrir : le
`tmpdir: /var/tmp` de `/etc/vzdump.conf` manque : `ansible-playbook pve.yml
--tags vzdump`), un échec d'allocation de l'image de fleecing (`lvs` : `data%`
du pool de `local-lvm` ; une image `vm-100-fleece-*` restée après un job
interrompu se retire par `pvesm free local-lvm:vm-100-fleece-0`, après avoir
relu son nom, hors job), et
la taille de la VM : `df -h /` et `docker system df` dans la VM. Les images
Docker remplacées par Renovate grossissent chaque archive tant qu'elles restent
sur le disque : `docker-image-prune.timer` (rôle `docker_service`) les retire
chaque dimanche, ou `docker image prune -a` à la main.

Ces archives sont restaurées à l'essai le 2 et le 16 du mois sur l'hôte
(LXC démarré sans réseau, archive de la VM vérifiée en entier) :
[test-restauration-vm.md](test-restauration-vm.md).
