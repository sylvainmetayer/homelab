# Perte totale de la maison

Jamais joué de bout en bout : exercice prévu le 06/02/2027 (voir [runbooks/README](README.md#jamais-joues)).

Le NAS, l'hôte Proxmox, le Pi et le poste de Sylvain disparaissent ensemble
(incendie, inondation, vol, surtension) : le scénario « maison sinistrée » de
la [matrice des données](../matrice-des-donnees.md). Cette page est le fil qui
relie les runbooks d'un seul hôte ([hote-proxmox-mort.md](hote-proxmox-mort.md),
[disque-nas-mort.md](disque-nas-mort.md), [pi-mort.md](pi-mort.md),
[bbox-remplacee.md](bbox-remplacee.md), [perte-cle-ou-poste.md](perte-cle-ou-poste.md)) :
elle ne les répète pas, elle donne l'**ordre** et le **critère** pour passer à
l'étage suivant.

Rien n'a été rejoué de bout en bout. Les durées viennent de la matrice
(estimations, sauf Pangolin : 45 min mesurées). Ce que le dépôt ne dit pas est
marqué « à vérifier ». Le dépôt est public : aucun lieu de rangement, aucune
valeur de secret n'est écrit ici ; ils se notent hors du dépôt (« Prévention »).

```mermaid
flowchart TD
    S[Maison sinistrée] --> E1[Étage 1 : comptes, clé age, clé SSH, accès Borg]
    E1 -->|sops decrypt, borg list, SSH Pangolin| E2[Étage 2 : réseau, DNS, où reconstruire]
    E2 -->|LAN, Internet, hall.sylvain.cloud| E3[Étage 3 : hôte Proxmox ou machine de remplacement]
    E2 -.->|Immich peut démarrer ici, en parallèle| E5
    E3 -->|VM 100 et LXC 200 en cours| E4[Étage 4 : VM docker]
    E4 -->|dc@* sans échec, site docker en ligne| E5[Étage 5 : applis du foyer]
    E5 -->|donnée vue, sauvegarde de 01:00 verte| E6[Étage 6 : le reste, NAS, vzdump, sécurité]
    E6 --> V[Vérification, puis merges qui déploient]
```

## Symptôme

Plus de réseau local, plus d'hôte Proxmox, de Pi ni de NAS, et plus de poste
pour agir. De l'extérieur : `photos.sylvain.cloud` et les applis de la VM docker
en 503 ou en page de maintenance de Pangolin, le Newt des sites `docker`, `pi`,
`nas` et `proxmox-lxc` hors ligne. Les moniteurs Uptime Kuma (PikaPods) et
Telegram préviennent, ntfy aussi (il tourne sur la VM Pangolin,
[ADR 0037](../adr/0037-ntfy-sur-la-vm-pangolin.md)) ; Beszel, VictoriaLogs,
Homepage étaient sur la VM docker et se taisent. **Lire cette page** sur
https://docs.sylvain.cloud (site public sur Cloudflare Pages, indépendant de la
maison et de Pangolin), sur GitHub (`docs/runbooks/perte-totale-maison.md`) ou
dans un clone.

## Diagnostic : ce qui reste, ce qui est perdu

**Reste, hors de la maison** (colonne « Survit à la maison » de la matrice) :

- **Dépôts Borg de tous les hôtes** (applis, Immich, Pangolin, flip, Guestroll, Jellyfin)
  - Où : Storage Box Hetzner, 9 instantanés quotidiens.
  - Pour l'ouvrir : `backup_passphrase` + une clé SSH d'un sous-compte (étage 1).
- **Pangolin et flip**
  - Où : VM Hetzner, intactes.
  - Pour l'ouvrir : clé SSH, ou console Hetzner.
- **demo-planning** (démo publique, Guestroll)
  - Où : VPS netcup, intact ; ses fichiers dans un bucket S3 d'OVH.
  - Pour l'ouvrir : clé SSH par le rebond de Pangolin, ou console netcup ; reconstruction : [reconstruction-demo-planning.md](reconstruction-demo-planning.md).
- **Secrets (SOPS)**
  - Où : dépôt privé `homelab-secrets` sur GitHub.
  - Pour l'ouvrir : compte GitHub + une clé age (`perso`, `pro` ou `secours`).
- **States Tofu**
  - Où : bucket OVH versionné.
  - Pour l'ouvrir : clés S3 et phrases de chiffrement (la commune, et celle de `pangolin_config`), **dans les SOPS**.
- **Bases KeePass**
  - Où : kDrive (Infomaniak) et restic horaire sur OVH (Object Lock 30 jours).
  - Pour l'ouvrir : compte kDrive, ou compte OVH + mot de passe du dépôt restic.
- **Code et runbooks**
  - Où : GitHub (public).
  - Pour l'ouvrir : rien.
- **kDrive (Infomaniak)**
  - Où : envois du téléphone, bases KeePass, et 1,27 To de films et séries hors du miroir du NAS (`Backups/Synology/tv`, `movies`, [kdrive-nas.md](kdrive-nas.md)).
  - Pour l'ouvrir : compte Infomaniak.
- **Médias du NAS** (`/volume1/media`)
  - Où : livres, livres audio, musique et clips de jeux dans Borg (`backup/nas/media`) ; tout cela et les films et séries chez OVH Cold Archive ([restaurer-films-froids.md](restaurer-films-froids.md)) ; kDrive, `Videos/`, garde une partie des films (502 Go sur 1,13 To, copie figée au 26/12/2026).
  - Pour l'ouvrir : la phrase de passe Borg ; pour OVH, le mot de passe et le sel du crypt (SOPS et KeePass) et le compte OVH ; pour kDrive, le compte Infomaniak.
- **DNS, sites Pages, Uptime Kuma**
  - Où : OVH/Cloudflare, PikaPods.
  - Pour l'ouvrir : leurs comptes.

**Perdu sans recours** (rien de plus ancien à restaurer) :

- **Une partie des médias du NAS** : le dossier de MediaManager
  (`media/mediamanager`) et les dossiers de passage (`doublons-*`, `abimes-*`,
  `avant-rangement-*`), ni Borg ni OVH, et ce qui a été ajouté depuis le
  dernier envoi vers OVH (05:00).
- **Les archives vzdump** (images de la VM docker et du LXC) : seule copie sur
  le NAS ([ADR 0026](../adr/0026-vzdump-sur-le-nas-seul.md)). La VM se
  reconstruit **depuis Borg appli par appli**, pas depuis une image.
- **L'installation de l'hôte Proxmox** (système, réseau, disques). Sa
  configuration (`/etc/pve` : storages, realm OpenID, jetons, ACME) n'est pas
  perdue : elle est dans Borg (dépôt `pve_config`), à
  remettre à l'étage 3 ([hote-proxmox-mort.md](hote-proxmox-mort.md), partie
  **A bis**, jouée sur un hôte jetable le 25/12/2026).
- **Le miroir kDrive du NAS et son historique `versions/`** (anciennes versions
  de fichiers remplacés, absentes de kDrive) : le miroir se recopie depuis
  kDrive, pas `versions/`. Les films et séries exclus de la copie n'ont jamais
  été sur le NAS par ce rôle : ils restent chez kDrive.
- Les journaux VictoriaLogs,
  les réglages faits dans l'interface d'UGOS (dossiers partagés, comptes,
  droits) et l'installation de base du NAS et du Pi.
- **Les données écrites depuis la dernière nuit** : Borg tourne à 01:00 (NAS
  02:30), donc au plus une journée, deux si une nuit manquait. Les photos
  prises depuis ne sont que sur les téléphones : **ne rien supprimer sur les
  téléphones** avant la première sauvegarde de l'Immich reconstruit.
- **Sur le poste** : les couches 0 et 1 des KeePass (historique local), la clé
  age `perso` et la clé SSH `perso` si elles n'étaient que là.

## Réparation : les étages

On ne passe à l'étage suivant que si son **critère** est vrai. Les durées sont
celles de la matrice, sans le temps de se procurer du matériel.

### Règles valables à chaque étage

- **Pas de merge qui déploie pendant la reprise.** Un merge sur `main` qui
  touche `ansible/roles/**` ou un playbook lance `deploy-docker-app` : tant
  que le LXC et les sites ne sont pas revenus, il échoue, et une fois revenus il
  déploie sur des hôtes à moitié restaurés
  ([deploiement-ci-casse.md](deploiement-ci-casse.md)). Travailler sur des
  branches, déployer depuis le poste (`ansible-playbook`), merger après
  l'étage 6. Vaut aussi pour la reprise de flip et de Pangolin, et pour
  l'exercice de la VM docker.
- **`ansible/known_hosts` est strict** : la clé de chaque hôte neuf se lit
  sur l'hôte (console), jamais par `ssh-keyscan`, et se committe par PR
  ([cle-hote-ssh-changee.md](cle-hote-ssh-changee.md)). Commande et ligne à
  remplacer : [reconstruction-pangolin.md](reconstruction-pangolin.md), étape 3
  (pour flip, [reconstruction-flip.md](reconstruction-flip.md), étape 2 ; pour la copie
  jetable de la VM docker, la ligne vient du state).
- **Les applis démarrent à vide** : les arrêter avant de leur rendre leurs
  données, et ne pas laisser passer la sauvegarde de 01:00 d'une appli encore
  vide (arrêter son minuteur borgmatic).

### Étage 1. Secrets et accès

Rien d'autre ne démarre sans cet étage, et c'est lui qui porte les dépendances
circulaires (voir la feuille d'exercice) : chaque accès attend un second
facteur sur le **téléphone**.

1. Un poste de remplacement, connecté (la maison n'a plus de réseau : partage
   de connexion du téléphone, ou un autre lieu). Installer mise, borg et KeePassXC
   (paquets `borgbackup` et `keepassxc`), puis dans un clone neuf
   (`git clone` du dépôt public) : `mise trust`, `mise install`,
   `mise --no-env x -- uv sync` (mise installé sans être activé ne met rien dans le `PATH`),
   **avant** de cloner les secrets. Une fois le sous-module `secrets/` présent
   sans clé age, toute commande `mise` lancée dans le dépôt échoue
   (« Failed to get the data key ») : `mise.toml` y lit un fichier SOPS. D'ici
   là, écrire `mise --no-env …` (essayé le 27/12/2026).
2. Les **comptes** d'abord, avec le téléphone : GitHub, Hetzner (console),
   OVH, Infomaniak (kDrive). Où sont leurs identifiants et leurs seconds
   facteurs : à vérifier. Si les bases KeePass sont nécessaires pour les
   atteindre, les restaurer avant ([sauvegarde-keepass.md](sauvegarde-keepass.md),
   couches 2 et 3 : kDrive ou restic, mot de passe du dépôt restic).
3. Une **clé age** qui ouvre SOPS : `perso` était sur le poste perdu ; `pro`
   est sur l'ordinateur du travail ; `secours` a une copie
   dans la base KeePass synchronisée par kDrive : si `pro` n'est pas à portée,
   restaurer cette base à l'étape 2 même si les comptes s'ouvrent sans elle
   ([perte-cle-ou-poste.md](perte-cle-ou-poste.md)). Cloner le sous-module
   (`git submodule update --init`, compte GitHub et clé SSH autorisée sur
   `homelab-secrets`), puis `mise --no-env x -- sops decrypt secrets/secrets.sops.yaml > /dev/null`.
4. Une **clé SSH** autorisée sur les hôtes : `keys/*.pub` (`perso`, `pro`,
   `android`). Sinon la console Hetzner (Pangolin, flip) et un nouveau
   `keys/perso.pub` ([perte-cle-ou-poste.md](perte-cle-ou-poste.md), « Clé SSH
   perso perdue ou volée »). Rejouer `00-setup.yaml` hôte par hôte est à la main.
5. L'accès à un dépôt Borg : `backup_passphrase` (SOPS) et la clé du
   sous-compte en lecture seule `restore-test`, qui exige le state, donc les
   clés S3 des SOPS : recette complète (et repli si le state est illisible) dans
   [sauvegarde-et-restauration.md](sauvegarde-et-restauration.md#lire-un-depot-depuis-un-autre-hote-sous-compte-restore-test).
6. Le **compte principal de la Storage Box** accepte la clé SSH du poste
   neuf (console Hetzner, [perte-cle-ou-poste.md](perte-cle-ou-poste.md),
   « Clé SSH perso perdue ou volée », étape 5) : `backup.yaml` (étages 4 et 5) en dépend.
7. Poste ou clés **volés** (et non seulement détruits) : ne pas attendre
   l'étage 6. Retirer la clé SSH `perso` des hôtes et du compte GitHub, et
   commencer la rotation (jetons Hetzner et OVH d'abord) dès que l'étage 1
   passe ([perte-cle-ou-poste.md](perte-cle-ou-poste.md), « Clé age volée, ou poste volé »).
8. Hors de la maison, le jeton OVH de Tofu (`OVH_CONSUMER_KEY`), restreint à
   `home_ip`, refuse tout `plan` : en refaire un depuis le nouveau réseau par
   `ovh_credentials.py renew --allowed-ip <bloc>`, qui ne demande que la clé
   d'application ([rotation-des-secrets.md](rotation-des-secrets.md),
   « Consumer key de Tofu »).

**Critère de passage** : `sops decrypt` ouvre les deux fichiers SOPS ;
`borg list --bypass-lock <dépôt>` répond sur un dépôt d'appli
([intrusion-premiere-heure.md](intrusion-premiere-heure.md), étape 5, pour la
syntaxe) ; une session SSH ou console atteint Pangolin.

### Étage 2. Réseau et DNS

Où reconstruire, si la maison n'existe plus : le dépôt suppose un LAN
`192.168.1.0/24` à IP fixes (VM docker `.216`, LXC `.200`, hôte `.26`, NAS
`.137`, Pi `.96`, Bbox `.254`) et ne décrit **aucun** autre site. Deux voies :

- **Un nouveau lieu avec ce même plan d'adresses** : c'est la voie préparée.
  Box, DHCP, DNS annoncés, `home_ip`, Wi-Fi : [bbox-remplacee.md](bbox-remplacee.md).
  Garder la plage ; en changer touche `tofu/proxmox`, l'inventaire, Blocky,
  Pangolin et `known_hosts`.
- **Un hébergeur provisoire** (serveur Hetzner Cloud) : la VM docker a sa copie
  jetable, `tofu/pangolin/drill.tf` (éteinte par défaut), reconstruite depuis
  Borg par [reconstruction-vm-docker.md](reconstruction-vm-docker.md). Jouée
  deux fois (~40 min) ; la bascule en production (Newt, sauvegardes) n'y est pas rédigée. Le reste de la maison (NAS, Pi, Blocky) n'a pas
  d'équivalent.

En attendant, Pangolin et flip tiennent : Flip Planning reste en ligne. Si
l'un d'eux est perdu aussi : [reconstruction-pangolin.md](reconstruction-pangolin.md)
(d'abord : flip lui doit son Internet) puis [reconstruction-flip.md](reconstruction-flip.md).

Pour `home_ip` : le nouveau site a une nouvelle IP publique. Mettre `home_ip`
à jour dans les deux SOPS puis `tofu apply` dans `tofu/pangolin_config` et
`pangolin.yaml` (CrowdSec) ; **l'ancienne IP, réattribuée, garde l'accès sans
SSO** jusque-là.

**Critère de passage** : le LAN répond (`ping 192.168.1.254`), Internet sort,
`curl -sSI https://hall.sylvain.cloud` répond. Le DHCP annonce encore le
DNS de la box : `192.168.1.200` (Blocky du LXC) et `192.168.1.96` (Pi) ne
sont annoncés qu'une fois ces deux résolveurs revenus (étage 3 et Immich).

### Étage 3. Hôte Proxmox, ou machine de remplacement

Une machine x86 capable de la VM docker (3 cœurs, 12 Gio, disque de 190 Gio
virtuels dont ~105 Gio écrits, `tofu/proxmox/terraform.tfvars`). Pas d'archive
vzdump : [hote-proxmox-mort.md](hote-proxmox-mort.md), parties **A** (installer
l'hôte, jeton d'API, clé d'hôte en PR), **A bis** (remettre `/etc/pve` depuis
Borg, avant de recréer quoi que ce soit) et **C** (« NAS aussi perdu » : recréer
par Tofu).

1. `mise run init-proxmox`, `mise run plan-proxmox`, relire, puis
   `mise run apply-proxmox` (Sylvain applique).
   Le NAS n'existe plus : `proxmox_storage_nfs.nas_backup` et
   `proxmox_backup_job.nightly` (`backup.tf`) ne peuvent pas être créés. Lire
   le plan et n'appliquer que la VM et le LXC (`apply -target` : lire d'abord
   `plan -target`, un apply ciblé applique aussi les dépendances) ; stockage et
   job reviennent avec le NAS (étage 6).
2. Le LXC newt : Tofu le crée avec root seul. Relever sa clé d'hôte (`pct enter 200`) et la mettre dans `ansible/known_hosts`, puis
   `ansible-playbook 00-setup.yaml --limit newt-lxc -e ansible_user=root`, puis `lxc.yml` (à la main, jamais en
   CI). Il rend le site `proxmox-lxc` (accès à la maison depuis Internet et
   chemin de la CI) et le deuxième Blocky ; une fois Blocky répondant, le poste de Sylvain
   le retrouve (le DHCP ne l'annonce pas tant que la bascule, reportée, n'est pas faite).
3. Clé d'hôte de chaque hôte neuf : règle de « Règles valables à chaque étage »
   ([cle-hote-ssh-changee.md](cle-hote-ssh-changee.md)).

**Critère de passage** : `qm list` et `pct list` montrent la VM 100 et le LXC
200 en cours ; le site `proxmox-lxc` est en ligne dans Pangolin ; `dig +short
@192.168.1.200 example.com` répond.

### Étage 4. VM docker

Sans machine Proxmox, la VM se reconstruit sur un serveur Hetzner Cloud jetable :
[reconstruction-vm-docker.md](reconstruction-vm-docker.md) (procédure, durées de
référence, vérification par appli). Ce qui suit vaut pour une VM sur Proxmox.

1. Depuis `ansible/`, avec `--check --diff` d'abord : `ansible-playbook
   00-setup.yaml --limit docker`, puis `docker.yml --tags setup` (Docker,
   security, borgmatic, newt).
2. `ansible-playbook backup.yaml` : autorise la clé de root de la VM neuve chez
   son sous-compte ([sauvegarde-et-restauration.md](sauvegarde-et-restauration.md),
   « Clé non autorisée », qui explique aussi pourquoi il refuse tout si la clé
   d'un hôte manque). Pi et NAS absents : `-e '{"backup_storage_box_hosts":
   ["docker"]}'` (détail et limite : [sauvegarde-et-restauration.md](sauvegarde-et-restauration.md)), et refaire de même pour le Pi à
   l'étage 5.
3. `ansible-playbook docker.yml` pour le reste de la pile. Les applis démarrent
   **à vide** (règle de « Règles valables à chaque étage »).

Pas de merge qui déploie pendant la reprise : voir « Règles valables à chaque étage ».

**Critère de passage** : sur la VM, `systemctl --user list-units 'dc@*'
--state=failed` est vide ; le site `docker` est en ligne dans Pangolin ;
`borgmatic --config /etc/borgmatic.d/<app>.yaml list` répond pour une appli.

### Étage 5. Les applis du foyer (étage 1 de la matrice)

La matrice classe en étage 1 : Immich, Nextcloud, Dawarich, HealthLog, Papra. Pour chacune, la restauration
appli par appli de [sauvegarde-et-restauration.md](sauvegarde-et-restauration.md),
en **arrêtant l'appli avant** de rejouer son dump. Proposition d'ordre :

1. **Immich d'abord, en tâche de fond** : l'extraction de `library` est la
   plus longue (`library` : environ 480 Go ; 35 min sur un serveur Hetzner loué).
   Immich ne dépend ni de Proxmox ni de la VM docker, seulement des étages 1 et 2 :
   il peut démarrer dès l'étage 2 passé, en parallèle des étages 3 et 4. Le Pi
   n'existe plus : pour revoir les photos sans attendre un Pi neuf, la
   [copie jetable de pi-mort.md](pi-mort.md#exercice-copie-jetable) marche sur un
   serveur x86 (jouée le 25/12/2026), et se
   [remet en ligne](pi-mort.md#remettre-les-photos-en-ligne-depuis-la-copie) à la même adresse.
   Un Pi neuf a une **nouvelle adresse MAC** : réservation de la box à refaire.
2. **Nextcloud** (calendriers, fichiers : `compose`, `config`, `data`, `redis`
   et dump MariaDB), puis **HealthLog** (sa clé de chiffrement dérive de
   la graine `app_secrets_seed` (clé SOPS `app_secrets_master`) : la même valeur, sinon les colonnes
   chiffrées ne s'ouvrent pas), **Dawarich**, **Papra**.
3. Ni le **site de documentation** (Cloudflare Pages) ni ntfy (VM Pangolin)
   ne sont concernés : ils n'ont pas cessé de répondre.
4. **Second passage Ansible, une fois les données restaurées** :
   `ansible-playbook docker.yml --tags backup` (idem `pi.yml --tags backup`
   pour le Pi et `nas.yml --tags backup` pour le NAS, à la main) ; pourquoi, et
   ce qu'il faut vérifier ensuite : [sauvegarde-et-restauration.md](sauvegarde-et-restauration.md), point 6.

**Critère de passage**, par appli : l'adresse répond derrière le SSO, les
données attendues sont là (une photo récente, un calendrier, une mesure), le
moniteur Uptime Kuma est vert, et la sauvegarde de 01:00 suivante réussit
(moniteur « Backup <appli> »). Le foyer retrouve ses photos et ses
calendriers : le dire.

### Étage 6. Le reste

Par ordre de valeur, sans urgence :

- Les applis d'étage 2 et 3 de la matrice (Monica, Karakeep, Homebox, Grocy,
  TREK, BookStack, Wishlist, FreshRSS, Beszel…), depuis Borg.
  Une appli en pause (Grocy, Homebox, Jellystat, Yamtrack au 26/12/2026) n'est
  pas démarrée par `docker.yml`, qui ne pose pas non plus sa configuration
  borgmatic : son dépôt reste intact, la restaurer à la reprise
  ([app-en-pause.md](app-en-pause.md)).
- **Le NAS**, si un nouveau est acheté : [disque-nas-mort.md](disque-nas-mort.md),
  partie **B** (UGOS, dossiers partagés, `nas.yml`, Jellyfin depuis Borg,
  job vzdump, première copie de kDrive à la main). Livres, musique et clips
  repartent de Borg (`media.yaml`), films et séries d'OVH ou de kDrive.
- Le job vzdump (`tofu/proxmox/backup.tf`) à recréer avec le NAS, puis une
  archive à la main sans attendre 21:00.
- **Le reste de la sécurité** : rotation des secrets du poste perdu (faite
  dès l'étage 1 si le poste a pu être volé), si rien ne prouve qu'il n'est pas dans de mauvaises mains (voir
  [perte-cle-ou-poste.md](perte-cle-ou-poste.md), « Poste perdu »), puis
  seulement les merges qui déploient.
- Mettre à jour [matrice-des-donnees.md](../matrice-des-donnees.md) et les
  runbooks de ce qui a surpris.

## Vérification

- Tous les moniteurs Uptime Kuma verts, ntfy reçoit un message, Beszel voit
  les hôtes.
- Une nuit de sauvegarde complète passe : chaque moniteur « Backup … » vert le
  lendemain, 26 h au plus.
- Le test de restauration de la CI (1er et 15 du mois) passe, ou se lance à la
  main (`restore-test.yaml`).
- `tofu plan` dans chaque module concerné ne montre aucune dérive inattendue ;
  un merge de test qui déploie passe.
- Le foyer confirme que ses photos, calendriers et documents sont là.

## Prévention

Ce que le scénario montre et que le dépôt ne règle pas (les trous 1, 3, 5, 6, 9
de la matrice) :

- **Écrire hors du dépôt public** où sont rangés : la copie hors ligne de la clé
  age `secours`, le mot de passe du dépôt restic des KeePass, `backup_passphrase`,
  les seconds facteurs des comptes. S'ils sont dans la maison, ils partent avec
  elle (`pro` est au travail, `secours` a une copie dans KeePass).
- Garder un **autre moyen de second facteur** (codes de secours imprimés ou un
  deuxième appareil enrôlé) pour GitHub, Hetzner, OVH et Infomaniak.
- Rejouer la feuille ci-dessous une fois, puis chaque année.
- Mesurer, une fois, la durée d'extraction d'Immich et de restauration de la
  VM : la matrice n'a que des estimations.
- Récupérer un film depuis OVH Cold Archive sans le NAS, avec les secrets de
  KeePass : seule une chanson l'a été, depuis le NAS (30/12/2026,
  [restaurer-films-froids.md](restaurer-films-froids.md)).

---

## Feuille d'exercice : reprise depuis un PC vierge

À jouer par Sylvain, en **lecture seule** : on prouve qu'on atteint chaque
élément, on ne change rien sur les hôtes et on ne restaure rien. Le but est de
faire apparaître les **boucles** : une chose dont on a besoin pour obtenir la
chose dont on a besoin pour l'obtenir.

**Mise en place.** Un PC sans rien de Sylvain : de préférence une clé USB
live, qui oublie tout à l'arrêt ; sinon une session neuve ou un autre ordinateur. Le **téléphone** est le seul objet de la maison
autorisé, parce qu'il sera peut-être le seul survivant (il peut aussi être perdu :
refaire l'exercice une fois sans lui, avec les seuls codes de secours). Pas de gestionnaire de mots de passe déjà ouvert, pas de
navigateur connecté, pas de `~/.config/sops`, pas de `~/.ssh`. Chronomètre. Un
papier (ou un fichier **hors du dépôt**) pour noter, à chaque ligne : le temps,
ce qui a bloqué, ce qu'il a fallu improviser.

**Règles.** Aucune session déjà ouverte n'est permise. Le lieu de
rangement d'un secret se note sur le papier, jamais dans le dépôt. Si une
ligne est impossible sans une chose qu'on n'a pas, on l'écrit : c'est une
boucle trouvée, et on passe à la suivante en admettant ce qu'on a.

Chaque ligne : ce que je dois faire, ce qu'il me faut, ce que l'exercice révèle.

1. **Déverrouiller le téléphone** et ouvrir l'application de second facteur
   - Il me faut : le téléphone, son code.
   - Ce que l'exercice révèle : tout le reste en dépend. Où sont les codes de secours si le téléphone est perdu ?
2. Me connecter au courrier ou au compte qui reçoit les réinitialisations
   - Il me faut : téléphone (étape 1).
   - Ce que l'exercice révèle : un mot de passe oublié passe par le courrier, qui veut son second facteur.
3. Me connecter à GitHub
   - Il me faut : mot de passe, second facteur du téléphone.
   - Ce que l'exercice révèle : sans lui : ni clone du sous-module secrets, ni CI. Où est le mot de passe sans KeePass ?
4. Installer mise, borg et KeePassXC, cloner le dépôt public, puis `mise trust`, `mise install`, `mise --no-env x -- uv sync`
   - Il me faut : réseau, GitHub (public : aucun compte), droit d'installer un paquet.
   - Ce que l'exercice révèle : tout passe par Internet : combien de temps en partage de connexion ? À faire **avant** l'étape 5 (étage 1, point 1).
5. `git submodule update --init` (dépôt privé `homelab-secrets`)
   - Il me faut : une clé SSH. Avec un jeton GitHub, le sous-module étant en SSH : d'abord `git config --global url."https://github.com/".insteadOf git@github.com:`.
   - Ce que l'exercice révèle : la clé SSH est dans KeePass ; KeePass est sur kDrive ou OVH : **boucle A**.
6. Ouvrir KeePass : se connecter à kDrive (Infomaniak), télécharger la base
   - Il me faut : compte Infomaniak, second facteur (étape 1), puis le mot de passe de la base.
   - Ce que l'exercice révèle : le mot de passe de la base est-il dans la base ?
7. Sinon, restaurer la base depuis restic (OVH) : `mise x restic -- restic …`, lancé **hors du clone** ([sauvegarde-keepass.md](sauvegarde-keepass.md), couche 2)
   - Il me faut : compte OVH, **mot de passe du dépôt restic** (hors du poste et hors de la maison ?) : **boucle B** si on ne l'a que derrière une clé age.
   - Ce que l'exercice révèle : ce mot de passe est-il atteignable sans ce qu'on cherche à restaurer ?
8. Obtenir une clé age (`secours`)
   - Il me faut : la copie dans la base KeePass ouverte à l'étape 6 ou 7, sinon son support hors ligne ([test-cle-secours.md](test-cle-secours.md)).
   - Ce que l'exercice révèle : la copie KeePass est-elle la même que la copie hors ligne (jamais comparées) ? Où est la copie hors ligne ? Si dans la maison et sans copie KeePass lisible : fin de partie, sauf `pro` au travail.
9. `mise --no-env x -- sops decrypt secrets/secrets.sops.yaml > /dev/null`, idem `ansible.sops.yaml`
   - Il me faut : 5 et 8 ; la clé dans `~/.config/sops/age/keys.txt`, ou son chemin dans `SOPS_AGE_KEY_FILE`.
   - Ce que l'exercice révèle : la preuve que les secrets sont atteignables.
10. Lire le state Tofu : `mise run init-pangolin` (dans un clone neuf, rien n'est initialisé), puis `mise exec -- tofu -chdir=tofu/pangolin output`, en lecture seule
   - Il me faut : clés S3 et phrase de chiffrement **dans les SOPS** (9).
   - Ce que l'exercice révèle : le state est la porte de l'inventaire et de la clé `restore-test`.
11. Ouvrir la console Hetzner et se connecter en SSH à Pangolin (sans rien modifier)
   - Il me faut : compte (3 ou 6), clé SSH (5).
   - Ce que l'exercice révèle : clé SSH sur le poste perdu : boucle A.
12. Lister un dépôt Borg : `borg list --bypass-lock <dépôt>` (adresse, clé et phrase de passe : [sauvegarde-et-restauration.md](sauvegarde-et-restauration.md#lire-un-depot-depuis-un-autre-hote-sous-compte-restore-test))
   - Il me faut : `backup_passphrase` (9, ou une copie hors SOPS), clé `restore-test` (10).
   - Ce que l'exercice révèle : la phrase de passe est-elle ailleurs que dans SOPS ?
13. Lire cette page et les runbooks sans rien de la maison
   - Il me faut : docs.sylvain.cloud (Cloudflare Pages, public, hors Pangolin) ou GitHub.
   - Ce que l'exercice révèle : la doc reste lisible si la maison et Pangolin tombent.
14. Joindre le foyer (téléphone, messagerie) et lui dire ce qui se passe
   - Il me faut : le téléphone.
   - Ce que l'exercice révèle : personne d'autre que Sylvain n'a la procédure.

**À la fin.** Sauf sur une clé USB live : fermer chaque session ouverte
(courrier, GitHub, Infomaniak, OVH, Hetzner), effacer la clé age, la clé SSH, la
clé `restore-test`, le clone et la base KeePass. Dans tous les cas, révoquer le
jeton ou la clé créés pour l'exercice.
Pour chaque boucle trouvée, une action : un papier imprimé hors
de la maison, un code de secours, une copie d'un secret chez une personne de
confiance ou dans un coffre, un deuxième appareil enrôlé. Noter la date de
l'exercice ici (PR) pour savoir quand le refaire, et corriger la matrice si un
« à vérifier » est tranché.
