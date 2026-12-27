# L'hôte Proxmox est mort

Joué par morceaux, jamais de bout en bout. L'installation (A), la configuration (A bis) et le LXC (B.3) l'ont été le 25/12/2026 sur un Proxmox 9.3 jetable sans réseau ([exercice](#exercice-hote-jetable)). La restauration de la VM docker (B.4) l'a été sur une copie sans réseau le 25/12/2026, 20 minutes ([exercice](test-restauration-vm.md#exercice-vm-entiere)).

L'hôte (`pve`, 192.168.1.26, nœud `proxmox`) porte la VM docker (id 100) et le LXC newt (id 200). Le site de documentation n'en dépend pas (Cloudflare Pages, [docs-site/README.md](../../docs-site/README.md)).

## Symptôme

- Toutes les applis de la VM docker tombent (503 ou page de maintenance de Pangolin), plus de ping sur 192.168.1.26, 216 et 200.
- Plus d'accès à la maison par le client Pangolin (le Newt du site `proxmox-lxc` est dans le LXC), la CI ne déploie plus ni docker ni pi.
- **Beszel, VictoriaLogs et Homepage sont sur la VM docker** : plus de mesures ni de journaux. Les alertes continuent sur Telegram et ntfy (Uptime Kuma est chez PikaPods, ntfy sur la VM Pangolin, [ADR 0037](../adr/0037-ntfy-sur-la-vm-pangolin.md)).
- Ne tombent pas : Immich (Newt du Pi), Flip Planning, Pangolin, les sites Cloudflare Pages.
- Le Blocky du LXC tombe avec l'hôte ; celui du Pi reste. Constaté par Sylvain (décembre 2026) : quand le **Blocky du Pi** est arrêté, son poste (le seul réglé sur Blocky, le reste de la maison utilise le DNS de la Bbox) n'a plus d'Internet du tout ([ADR 0012](../adr/0012-filtrage-dns-blocky.md)). Le cas inverse (LXC arrêté, Pi vivant) n'a pas été constaté : tester `ping example.com` depuis un poste ; sans réponse, **premier geste** : le contournement d'urgence de [dns-blocky.md](dns-blocky.md) (DNS de la Bbox remis à la main sur le poste).

## Diagnostic

```mermaid
flowchart TD
    A[Hôte muet] --> B{Il redémarre ?}
    B -->|oui| C[proxmox-injoignable-apres-durcissement.md]
    B -->|non| D{Disque sain ?}
    D -->|non| E[A : installation neuve, A bis : config depuis Borg]
    D -->|carte mère morte| F[Essayer le disque dans une autre machine]
    E --> G{NAS vivant, archives vzdump ?}
    G -->|oui| H[B : restaurer LXC puis VM]
    G -->|non| I[C : recréer la VM par Tofu, apps depuis Borg]
```

1. Vérifier le courant, le câble, l'écran de la machine (pas d'IPMI). Si elle redémarre : [proxmox-injoignable-apres-durcissement.md](proxmox-injoignable-apres-durcissement.md) d'abord, ce n'est peut-être qu'un pare-feu.
2. Le disque : le SSD M.2 SATA porte l'hôte et `local-lvm` (`host_vars/pve`). Un disque mort = installation neuve. Une carte mère morte avec un disque sain : essayer le disque dans une autre machine avant de tout refaire (à vérifier).
3. **Ne restaurer sur un nouvel hôte que si l'ancien ne peut plus se rallumer** : deux copies du LXC ou de la VM (même IP, mêmes identifiants Newt) se battraient.
4. Le NAS vit-il ? Les archives vzdump y sont (`/volume1/pve-backup`, une seule copie, [ADR 0026](../adr/0026-vzdump-sur-le-nas-seul.md)). Sinon : [disque-nas-mort.md](disque-nas-mort.md), et la VM se reconstruit depuis Borg (étape C).

## Réparation

### A. Réinstaller l'hôte

1. Installer Proxmox VE depuis l'ISO officielle sur un disque assez grand (VM de 190 Gio, `tofu/proxmox/terraform.tfvars`), système de fichiers par défaut : un LVM-thin nommé `local-lvm`, que le dépôt attend (`storage = "local-lvm"` dans `terraform.tfvars`, `vzdump_restore_test_restore_storage`, commentaire de `pve.yml`). Nom du nœud **`proxmox`** (FQDN `proxmox.lan` à l'installation), IP `192.168.1.26/24`, passerelle `192.168.1.254`.
2. Remettre la configuration de l'ancien hôte depuis Borg (A bis) : elle ramène `authorized_keys`, le certificat ACME de `pve.sylvain.cloud`, le jeton de Tofu, le storage `nas-backup` et le job vzdump. Sans archive utilisable : mettre les `keys/*.pub` utiles dans `/etc/pve/priv/authorized_keys` (console de l'hôte) et refaire le certificat (ACME DNS-01 OVH) dans l'interface.
3. **Clé d'hôte** : la lire sur l'hôte (console), jamais par `ssh-keyscan`, et remplacer la ligne `pve,…` d'`ansible/known_hosts` par PR ([cle-hote-ssh-changee.md](cle-hote-ssh-changee.md)). Les clés des invités restaurés ne changent pas.
4. Jeton d'API pour Tofu : revenu avec la configuration (A bis), le `PROXMOX_TOKEN` de `secrets/secrets.sops.yaml` marche encore. Sinon en créer un ([rotation-des-secrets.md](rotation-des-secrets.md), « Proxmox ») : ses droits sont dans le `user.cfg` de l'archive.

### A bis. Remettre la configuration de l'hôte (Borg)

Joué le 25/12/2026 sur un Proxmox 9.3 neuf, avec la configuration d'un hôte en 9.2 : 6 secondes pour l'étape 2, tout est revenu ([exercice](#exercice-hote-jetable)).

`/etc/pve` est la vue FUSE de la base `/var/lib/pve-cluster/config.db` : c'est elle qu'on remet, en entier, sur l'hôte neuf, avant de restaurer les invités. Dépôt `backup/pve/pve_config` (rôle `pve_config_backup`, [README](../../ansible/roles/pve_config_backup/README.md)), une archive par nuit à 01:00.

1. **Depuis le poste**, par le sous-compte en lecture seule `restore-test` (clé, utilisateur et serveur : « Diagnostic » de [reconstruction-pangolin.md](reconstruction-pangolin.md) ; la clé de root de l'ancien hôte est morte avec lui), avec `BORG_PASSPHRASE` = `backup_passphrase` :
   ```bash
   D=ssh://<user>@<server>:23/./pve/pve_config
   cd "$(mktemp -d)"
   borg list --bypass-lock --last 3 "$D"
   borg extract --bypass-lock "$D::<archive>" var/lib/borgmatic-sqlite/pve_config etc var/lib/vz/snippets   # « never matched » : archive d'avant les snippets, voir B.4
   sqlite3 var/lib/borgmatic-sqlite/pve_config/var_lib_pve-cluster_config.db 'PRAGMA integrity_check'   # ok
   scp var/lib/borgmatic-sqlite/pve_config/var_lib_pve-cluster_config.db root@192.168.1.26:/root/config.db.restaure
   scp -r var/lib/vz/snippets root@192.168.1.26:/root/   # rangés à l'étape B.4
   ```
   L'hôte neuf n'a encore que le mot de passe root de l'installation : `scp` par mot de passe, ou une clé USB et la console.
2. **Sur l'hôte neuf** (installé avec le nom de nœud `proxmox` : la base range tout sous `nodes/proxmox`), sans invité créé :
   ```bash
   systemctl stop pve-cluster
   cp -a /var/lib/pve-cluster/config.db /root/config.db.neuf
   # Un -wal resté là serait rejoué sur la base remise.
   rm -f /var/lib/pve-cluster/config.db-wal /var/lib/pve-cluster/config.db-shm
   install -m 0600 -o root -g root /root/config.db.restaure /var/lib/pve-cluster/config.db
   systemctl start pve-cluster
   ls /etc/pve/storage.cfg /etc/pve/nodes/proxmox
   # Les configs des invités reviennent aussi : sans leurs disques, elles
   # bloqueraient qmrestore/pct restore (et Tofu en route C). De côté.
   mkdir -p /root/invites-anciens
   mv /etc/pve/qemu-server/*.conf /etc/pve/lxc/*.conf /root/invites-anciens/
   pvecm updatecerts
   systemctl restart pvedaemon pveproxy pvestatd pve-firewall
   ```
   `authorized_keys` de root est dans la base : à partir d'ici, ce sont les clés de l'ancien hôte qui ouvrent, plus celle ajoutée à l'installation. Garder la session ouverte jusqu'à une nouvelle connexion réussie.

   Échec (pmxcfs ne démarre pas, interface vide) : remettre `/root/config.db.neuf` de la même façon et passer à l'étape A.2 « sans archive » (retour arrière joué lui aussi).
3. **Ne jamais écraser sur l'hôte neuf** `/etc/fstab`, `/etc/lvm` et `/boot` (propres au disque, absents de l'archive).
   - `/etc/network/interfaces` de l'archive ne se copie pas tel quel : le nom de la carte réseau change d'une machine à l'autre (`ip -br link`). N'en reprendre que ce qui manque (adresse et passerelle de `vmbr0`, en gardant le `bridge-ports` de l'installeur), puis `ifreload -a`.
   - `/etc/hosts`, `/etc/hostname`, `/etc/resolv.conf` : comparer avec ceux de l'installeur, mêmes nom et IP attendus.
4. Contrôler : interface web sur `https://192.168.1.26:8006` avec le certificat de `pve.sylvain.cloud`, les utilisateurs et le realm `pocketid` présents, `pvesm status` montre `nas-backup` (alors l'étape B.1 est déjà faite), `cat /etc/pve/jobs.cfg` montre le job vzdump. Après un redémarrage, `pvescheduler` (qui lance vzdump) n'est actif qu'une fois les invités démarrés : environ 1 min 30 à l'exercice.

### B. Restaurer depuis le NAS

1. Le storage (déjà là si A bis a marché) :
   ```bash
   pvesm add nfs nas-backup --server 192.168.1.137 --export /volume1/pve-backup --content backup --options vers=3 --prune-backups keep-last=2
   ```
   Valeurs de `tofu/proxmox/backup.tf`. Ce sont les valeurs de `/etc/pve/storage.cfg` de l'hôte actuel ; la commande n'a jamais été lancée. Le NAS n'exporte qu'à l'IP 192.168.1.26 : une autre IP demande `nas_nfs_exports` et `nas.yml`.
2. Lister les archives : `ls /mnt/pve/nas-backup/dump/` (`vzdump-lxc-200-*`, `vzdump-qemu-100-*`). Prendre les plus récentes dont le `.log` est sans `ERROR:`.
3. **Le LXC d'abord** (petit, il rend le DNS redondant et l'accès distant) :
   ```bash
   pct restore 200 /mnt/pve/nas-backup/dump/<archive LXC> --storage local-lvm
   pct start 200
   ```
   12 secondes de restauration et 7 de démarrage à l'exercice, `newt` et `blocky` actifs. L'avertissement « You may need to enable nesting » et l'état `degraded` (trois unités `.mount`) sont sans effet.
4. **Puis la VM** (190 Gio de disque : **20 minutes** relevées le 25/12/2026, écriture bridée à 70 Mo/s ; le retour sous l'id 100, sur le réseau, n'a pas été essayé). Elle démarre sur deux fichiers cloud-init `snippets` du storage `local` (`tofu/proxmox/proxmox_docker_vm.tf`), absents de vzdump : sans eux, **`qm start` échoue** (« volume 'local:snippets/docker-user-config.yaml' does not exist », constaté). Ils ne sont dans l'archive `pve_config` que depuis le premier `pve.yml --tags backup` lancé à la main après le 25/12/2026 ; les remettre avant de démarrer :
   ```bash
   install -d /var/lib/vz/snippets && mv /root/snippets/* /var/lib/vz/snippets/
   ```
   Archive sans eux : les recréer depuis le poste, par un apply ciblé sur ces deux fichiers seulement (un apply complet verrait leur id inconnu et remplacerait la VM, `tofu/proxmox/README.md`) :
   ```bash
   mise exec -- tofu -chdir=tofu/proxmox plan \
     -target=proxmox_virtual_environment_file.docker_user_config \
     -target=proxmox_virtual_environment_file.docker_vendor_config
   ```
   Relire : **2 créations, rien d'autre** (un apply ciblé applique aussi les dépendances des cibles). Alors seulement :
   ```bash
   mise exec -- tofu -chdir=tofu/proxmox apply \
     -target=proxmox_virtual_environment_file.docker_user_config \
     -target=proxmox_virtual_environment_file.docker_vendor_config
   ```
   Le storage `local` doit accepter le contenu `snippets` : A bis le remet avec `storage.cfg`. Sans A bis, si l'apply échoue sur le type de contenu, l'ajouter au storage `local` (Datacenter → Storage) puis relancer (comportement non décrit dans le dépôt). Ensuite :
   ```bash
   qmrestore /mnt/pve/nas-backup/dump/<archive VM> 100 --storage local-lvm
   qm config 100 | grep -E 'cicustom|ide|net0|onboot'
   qm start 100
   ```
5. L'archive date de 21:00 au plus tard la veille : les données écrites depuis n'y sont pas. Pour une appli importante, remettre ensuite son dump Borg de 01:00 ([sauvegarde-et-restauration.md](sauvegarde-et-restauration.md)).

### C. NAS aussi perdu, ou VM douteuse

Pas d'archive : tout est hors site, rien n'est perdu, mais rien n'est rapide. Même chose si la VM est suspecte ([intrusion-premiere-heure.md](intrusion-premiere-heure.md)) : une archive restaurée ramène aussi l'intrus.

1. Recréer la VM par Tofu : `mise run init-proxmox`, `plan-proxmox`, relire, `apply-proxmox`. Le LXC newt recréé n'a que root : sa clé d'hôte dans `ansible/known_hosts` d'abord, puis `ansible-playbook 00-setup.yaml --limit newt-lxc -e ansible_user=root`, puis `ansible-playbook lxc.yml`.
2. Tofu ne fixe pas l'id de la VM : `proxmox_docker_vm.tf` ne lit pas `vm_id` (le `300` de `terraform.tfvars` n'est lu par aucune ressource), la VM d'origine a reçu le 100 à sa création (`ansible/roles/vzdump_restore_test/defaults/main.yml`). Après l'apply, `qm list` doit donner 100 ; sinon `vzdump_restore_test_vm_source` et les commandes de cette page sont à adapter.
3. Relever la clé d'hôte de la VM neuve (console) et remplacer la ligne `docker,…` d'`ansible/known_hosts` ([cle-hote-ssh-changee.md](cle-hote-ssh-changee.md)). Puis, depuis `ansible/`, dans cet ordre (sans `backup.yaml` d'abord, la Storage Box refuse la clé Borg neuve et `docker.yml` s'arrête au premier `repo-create`) :
   ```bash
   ansible-playbook 00-setup.yaml --limit docker
   ansible-playbook docker.yml --tags setup
   ansible-playbook backup.yaml   # NAS, Pi absents ou hôte Proxmox neuf (pas encore de clé Borg) : -e '{"backup_storage_box_hosts": ["docker"]}'
   ansible-playbook docker.yml
   ```
   Les applis démarrent à vide : arrêter `borgmatic.timer`, restaurer chaque appli depuis Borg, une à une (`backup/docker/<app>`), puis le rallumer.
4. **Second passage** une fois les données de chaque appli restaurées : `ansible-playbook docker.yml --tags backup` (même chose pour `pi.yml` et `nas.yml`). Ansible ne repère une base SQLite que si le fichier existe : sans ce passage, les configs borgmatic copient les bases vivantes à chaud chaque nuit. Vérifier que l'archive suivante contient `var/lib/borgmatic-sqlite`.

### D. Remettre Tofu et Ansible d'accord

1. `mise exec -- tofu -chdir=tofu/proxmox plan` : stockage `nas-backup` (déjà créé) et job vzdump à recréer (rien à faire pour les deux si A bis les a remis : à vérifier), jamais un `must be replaced` sur la VM ou le LXC (les invités restaurés sont retrouvés par leur id).
2. Le storage créé à la main s'importe par la CLI (`tofu import`, identifiant : le nom du storage, `nas-backup` ; adresse de la ressource dans `tofu/proxmox/backup.tf`).
3. Le job a un id fixe : si l'apply le refuse comme déjà pris (remis par A bis), l'importer (commande de `tofu/proxmox/backup.tf`) :
   ```bash
   mise exec -- tofu -chdir=tofu/proxmox import proxmox_backup_job.nightly backup-cbfcde61-8413
   ```
4. Depuis `ansible/`, avec `--check --diff` d'abord : `ansible-playbook pve.yml`. Ordre des rôles : `borgmatic`, sauvegarde de la configuration, agent Beszel, agent de journaux, avis de connexion SSH, test de restauration, avis de mises à jour, `smart_check`, `thin_pool_check`, `pve_hardening` (une session root de secours ouverte), puis la tâche `/etc/vzdump.conf`. Ajouter `lxc.yml` (à la main) si le LXC doit être remis d'équerre.
5. La sauvegarde de la configuration repart avec une clé neuve : `ansible-playbook pve.yml --tags setup`, puis `backup.yaml`, puis `pve.yml` complet (sinon le `repo-create` de `pve_config_backup` est refusé par le sous-compte).

## Vérification

- `qm list` et `pct list` : 100 et 200 `running` ; `pvesm status` : `nas-backup` actif.
- Sur le LXC : `systemctl status newt blocky` ; le site `proxmox-lxc` est en ligne dans Pangolin ; `dig +short @192.168.1.200 example.com` répond.
- Sur la VM : `systemctl --user list-units 'dc@*' --state=failed` vide ; moniteurs Uptime Kuma verts ; ntfy reçoit un message.
- Une sauvegarde à la main réussit, et le prochain run de 21:00 aussi :
  ```bash
  vzdump 100 200 --storage nas-backup --mode snapshot --compress zstd
  ```
- Après 01:00, le moniteur « Backup Proxmox config » est vert (`tofu/pangolin_config/backup_pve_config.tf`) : la configuration de l'hôte neuf est de nouveau sauvegardée.
- Un merge de test qui déploie passe (la CI joint la maison par le LXC).

## Prévention

- **Le Pi est un point de défaillance unique pour le DNS du poste de Sylvain** (constaté par Sylvain, décembre 2026 ; toute la maison après la bascule du DHCP, reportée) : l'hôte Proxmox mort emporte le Blocky du LXC, il ne reste que celui du Pi.
- Ne garder qu'une copie des archives sur le NAS est un risque accepté (ADR 0026).
- Droits du jeton Proxmox et configuration de l'ACME : dans l'archive Borg `pve_config` (A bis), pas encore écrits dans le dépôt.
- Rejouer la restauration complète de la VM sur une copie de temps en temps : une archive seulement vérifiée prouve moins ([exercice](test-restauration-vm.md#exercice-vm-entiere)).

## Exercice : hôte jetable

Joué le 25/12/2026 sur le poste, dans une VM QEMU sans accès au réseau (carte
coupée du LAN et d'Internet, même IP 192.168.1.26 à l'intérieur), détruite
ensuite.

| Étape | Durée relevée |
|---|---|
| Installation automatique de Proxmox VE 9.3-1 depuis l'ISO officielle | 2 min 42 s |
| Configuration remise depuis l'archive Borg de la nuit (A bis, étape 2) | 6 s |
| LXC newt restauré, puis démarré (B.3) | 12 s + 7 s |

Revenus : les 3 comptes, le realm `pocketid`, le storage `nas-backup`, le job
vzdump, le certificat de `pve.sylvain.cloud`, les clés SSH, le pare-feu ; tout
tient après un redémarrage. Le retour à la base neuve marche.

Non essayé, faute de réseau : le montage du NAS, la connexion par Pocket ID, le
renouvellement ACME, le jeton de Tofu et l'apply ciblé, la réponse DNS de
Blocky, et la VM docker elle-même sur cet hôte (son démarrage est joué à part,
[test-restauration-vm.md](test-restauration-vm.md#exercice-vm-entiere)).
L'archive a été lue depuis l'ancien hôte, pas par `restore-test` (étape 1). La
vraie machine reste le cas à découvrir : le nom de sa carte réseau change.

## À vérifier sur place

Sur l'hôte actuel, tant qu'il marche : ce que la réparation suppose et que le dépôt ne dit pas.

- **Shell de l'hôte** : `pvesm status` liste `local` avec le contenu `snippets` (ce que l'apply ciblé de B.4 suppose sans A bis) ; c'est le cas sur l'hôte actuel (`local` : `snippets,vztmpl,backup,iso`), à relire sur une machine neuve.
- **BIOS du mini PC** : « Restore on AC Power Loss », à mettre sur « Power On ». Mal réglé : l'hôte est resté éteint après une vraie coupure ([coupure-de-courant.md](coupure-de-courant.md), « À faire sur place ») ; à reporter sur une machine neuve.
- **Interface de la Bbox** : les DNS annoncés par le DHCP, ceux de la Bbox tant que la bascule vers Blocky n'est pas faite ([bbox-remplacee.md](bbox-remplacee.md)) ; et les menus du contournement d'urgence ([dns-blocky.md](dns-blocky.md)).
- **Uptime Kuma** : « Backup Proxmox config » vert chaque matin ; depuis le poste, `borg list --bypass-lock --last 3` de A bis (étape 1) liste des archives récentes.
