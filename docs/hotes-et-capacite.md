# Hôtes, coûts et capacité

Une vue de chaque hôte : ce qui y tourne, sa taille, son coût, sa sauvegarde, où il est défini, puis où il coince et quoi couper quand il sature. Les valeurs qui ne sont pas dans le dépôt (un type fixé seulement dans un `terraform.tfvars`, un prix) sont marquées **à compléter**. Les coûts Hetzner viennent du rapport des coûts de novembre 2026, le matériel a été mesuré sur les hôtes le 08/12/2026 ; seule l'électricité est une **estimation** (consommation typique × 0,20 €/kWh), jamais une mesure.

Les passages marqués **proposition, à valider** sont des idées de conduite que le dépôt n'écrit pas encore. Tant qu'ils ne sont pas validés, ce ne sont pas des règles.

Pour la carte du réseau : [architecture.md](architecture.md#ou-tourne-quoi). Pour les applis de chaque hôte : [apps.md](apps.md). Pour le détail des données : [matrice-des-donnees.md](matrice-des-donnees.md#machine-par-machine).

## Les hôtes

| Hôte | Ce qui y tourne | Taille et type | Coût mensuel | Sauvegarde | Défini dans |
|---|---|---|---|---|---|
| VM docker (Proxmox, id 100) | toutes les applis de [apps.md](apps.md#docker-vm-ansibledockeryml), Beszel, VictoriaLogs, Homepage | 3 cœurs, 12 Gio sans ballooning, disque de 190 Gio sur le SSD M.2 SATA de l'hôte ([disque-plein-vm-lente.md](runbooks/disque-plein-vm-lente.md)) | comprise dans l'hôte Proxmox ; pas de loyer | Borg par appli (01:00) vers la Storage Box ; vzdump à 21:00 sur le NAS, 2 archives, seule copie de l'image ([ADR 0026](adr/0026-vzdump-sur-le-nas-seul.md)) | `tofu/proxmox/proxmox_docker_vm.tf`, variable `docker_vm` (les valeurs réelles sont dans le `terraform.tfvars`, ses défauts sont 2 cœurs, 2 Gio, 20 Go) ; `ansible/docker.yml` |
| VM Pangolin (Hetzner, `nbg1`, IP publique) | Pangolin, Traefik, Gerbil, CrowdSec, Pocket ID, ntfy, NAT du réseau privé | `cx23` (variable `server_type` du `tfvars`) : 2 vCPU, 4 Go, disque de 40 Go (38 Go vus par le système) | 7,91 € TTC : 6,59 € la VM, 1,32 € ses sauvegardes Hetzner (rapport des coûts de novembre 2026), plus 0,60 € pour son IPv4 | sauvegardes Hetzner actives (`backups = true`) et Borg vers la Storage Box ; reconstruction mesurée à 45 min ([reconstruction-pangolin.md](runbooks/reconstruction-pangolin.md)) | `tofu/pangolin/pangolin.tf`, `ansible/pangolin.yaml` |
| flip (Hetzner, `fsn1`, sans IP publique) | Flip Planning (production), Promptoramix, OpenPost | `cx23` (défaut de `flip_server`), 2 vCPU et 4 Gio d'après l'[ADR 0038](adr/0038-demo-planning-publique.md) ; disque de 40 Go (38 Go vus par le système), 33 % utilisés au 08/12/2026 | 6,59 € TTC (rapport des coûts de novembre 2026) ; pas de sauvegardes Hetzner, qui coûteraient 20 % de plus | Borg seul : `backups = false`, pas d'image Hetzner ([reconstruction-flip.md](runbooks/reconstruction-flip.md)) | `tofu/pangolin/flip.tf`, `ansible/flip.yml` |
| demo-planning (netcup) | démo publique de Flip Planning, Guestroll | VPS Lite 1 : 2 vCPU, 4 Go, 80 Go SSD ([ADR 0038](adr/0038-demo-planning-publique.md)) | 5,90 € TTC, payés par 6 mois (ADR 0038) | la démo : aucune ; Guestroll : base SQLite dans Borg, fichiers dans un bucket S3 OVH versionné ([ADR 0039](adr/0039-guestroll-sur-demo-planning.md)) | commandé dans la console netcup, `ansible/demo-planning.yml` à la main |
| Raspberry Pi | Immich (avec Power Tools et Selfie Timelapse), Blocky | Raspberry Pi 4, 3,8 Go de RAM, SSD USB de 931,5 Go ([ADR 0020](adr/0020-garder-le-raspberry-pi-pour-immich.md), [pi-mort.md](runbooks/pi-mort.md)) | électricité : environ 0,75 € (5 W avec le SSD ; estimation : conso. typique × 0,20 €/kWh, non mesurée) | Borg (Immich : originaux compris, la seule copie avec le disque USB) | à la main, `ansible/pi.yml` |
| NAS Ugreen (UGOS Pro) | Jellyfin, MediaManager (à l'essai), `immich_ml`, `nas_proxy`, Newt, copie de kDrive, borgmatic en conteneur, archives vzdump | processeur N100, 4 cœurs ; 8 Go de RAM (7,5 Gio vus par le système, 08/12/2026) ; volume `/volume1` de 3,7 To en RAID 1 ([disque-nas-mort.md](runbooks/disque-nas-mort.md)) | électricité : environ 3,20 € (22 W avec deux disques ; estimation : conso. typique × 0,20 €/kWh, non mesurée) | Borg (configs, livres, musique) à 02:30 ; films et séries : aucune copie hors UGOS ([matrice](matrice-des-donnees.md#machine-par-machine)) | à la main, `ansible/nas.yml` |
| Hôte Proxmox (`pve`) | la VM docker, le LXC newt | processeur N150, 4 cœurs, 16 Go de RAM (15 Gio vus, 08/12/2026) ; SSD M.2 SATA d'entrée de gamme portant l'hôte et `local-lvm` ([hote-proxmox-mort.md](runbooks/hote-proxmox-mort.md)) | électricité : environ 1,50 € (10 W ; estimation : conso. typique × 0,20 €/kWh, non mesurée), VM docker et LXC compris | sa configuration en Borg (`pve_config`) ; ni image de l'hôte ni du disque | à la main, `ansible/pve.yml` |
| LXC newt (Proxmox, id 200) | Newt du site `proxmox-lxc`, Blocky | 1 cœur, 1024 Mo, 8 Go (relevé par `pct config 200` sur l'hôte Proxmox le 25/12/2026 ; la mémoire du `tfvars` passe donc les 512 Mo par défaut de `newt_lxc`) | compris dans l'hôte Proxmox | vzdump à 21:00 sur le NAS ; recréable par Tofu et `lxc.yml` | `tofu/proxmox/proxmox_newt_lxc.tf`, `ansible/lxc.yml` |
| Storage Box (Hetzner, `fsn1`) | les dépôts Borg de tous les hôtes, un sous-compte par hôte | BX11, 1 To (1024 Gio) ; 51,6 % utilisés au 16/11/2026 ([matrice](matrice-des-donnees.md#hors-de-la-maison-mentionne-dans-le-depot)) | 3,84 € TTC (rapport des coûts de novembre 2026) | 9 instantanés quotidiens, que les sous-comptes ne peuvent pas supprimer ; `delete_protection` ; aucune autre copie | `tofu/pangolin/storage_box.tf`, `ansible/backup.yaml` |
| Serveur d'exercice `drill` (Hetzner) | copie jetable de la VM docker, **éteint par défaut** | `cx53` : 16 vCPU, 32 Gio, 320 Go ; un `cpx42` (8 vCPU, 16 Gio, 320 Go, 0,13 € l'heure TTC) a suffi | à la demande : moins de 1 € l'exercice, plus l'IPv4 à 0,50 € par mois au prorata ([reconstruction-vm-docker.md](runbooks/reconstruction-vm-docker.md)) | aucune | `tofu/pangolin/drill.tf` |
| Serveurs de mesure `bench` (Hetzner) | mesures du solveur de Flip Planning sur une copie de la base de production, **éteints par défaut** | un serveur par type demandé, `ccx13` par défaut : 2 vCPU dédiés, 8 Go, 80 Go | facturé à l'heure tant qu'il existe ; à détruire une fois mesuré | aucune | `tofu/pangolin/bench.tf` |

Autour des hôtes, les abonnements fixes que le rapport des coûts compte (`ansible/roles/cost_report/defaults/main/abonnements.yml`, montants d'octobre 2026) : PikaPods (Uptime Kuma, Actual Budget) 62 € par an, kDrive 130 € par an, mail 22,80 € par an, stockage S3 6 € par an, domaines 100,83 € par an.

### Où lire le coût réel

- `cost-report.timer` publie le 1er du mois sur ntfy (topic `scripts`) le total du mois dernier et le détail par source ; la carte Coûts de Homepage le montre ([README du rôle](../ansible/roles/cost_report/README.md), [supervision.md](supervision.md#alertes-et-sondes)).
- Il lit Hetzner (serveurs Cloud, leurs sauvegardes, IP payantes, volumes, Storage Box) au **tarif courant** de l'API, sans facture ni liste par serveur dans le dépôt : les montants Hetzner du tableau viennent de celui de novembre 2026 (Hetzner : 18,93 € ; total du mois : 45,74 €, le reste étant PikaPods, kDrive, mail, S3 et domaines ; netcup et électricité non compris).
- netcup n'a pas d'API lue : son 5,90 € n'est pas dans `abonnements.yml` (liste ci-dessus), donc pas dans le rapport. À vérifier si c'est voulu.
- Le rapport des coûts ne compte ni l'électricité de la maison ni le matériel ; le tableau ci-dessus ne donne qu'une estimation de l'électricité.

## Où ça coince

Chaque hôte a un goulot connu ; les outils qui le mesurent sont les mêmes partout : le rapport mémoire du lundi (`mem_report`), les alertes Beszel, les compteurs du cgroup.

| Hôte | Goulot connu | Marge mesurée | Où la lire |
|---|---|---|---|
| VM docker | le **disque** (I/O wait sur un SSD SATA d'entrée de gamme, vu comme rotatif par l'invité), pas le CPU ni, d'abord, la RAM | CPU cumulé : quelques pour cent. RAM : à l'audit du 11/11/2026, somme des `mem_limit` d'environ 29,5 Gio pour 12 Gio de RAM ; ce n'est tenable que tant que les pics ne coïncident pas, et le dépôt ne fixe aucun seuil (voir plus bas). Disque : 190 Gio dont environ 105 Gio écrits (matrice des données) | `mem_report`, `/proc/pressure/io`, compteurs cgroup |
| VM Pangolin | non écrit dans le dépôt : elle porte Traefik, CrowdSec, Pocket ID et ntfy sur une petite VM | à compléter (pas de mesure dans le dépôt ; pas de `mem_report` sur cet hôte) | Beszel |
| flip | la mémoire : « pas de mémoire libre » à côté de la production, d'OpenPost et de Promptoramix ([ADR 0039](adr/0039-guestroll-sur-demo-planning.md)) ; c'est pourquoi la démo est partie ailleurs ([ADR 0038](adr/0038-demo-planning-publique.md)) | non chiffrée dans le dépôt | `mem_report` (tourne sur flip), Beszel |
| demo-planning | une vague de visiteurs ; c'est le serveur qui l'absorbe pour ne pas toucher la production | non chiffrée | Beszel |
| Pi | RAM : 3,8 Go ; zram de 2048 Mo pour compléter (`host_vars/pi`) | non chiffrée au-delà de la limite de 4 g du ML de repli d'Immich | `mem_report`, Beszel |
| NAS | la mémoire de `immich_ml` : `mem_limit` de 4g, **provisoire** avec OpenVINO, « à recaler après une semaine » ([defaults](../ansible/roles/immich_ml/defaults/main.yml)) ; un gros import charge ensemble CLIP, visages et OCR | le pic mesuré du ML du Pi est de 1,4 Gio (commentaire des défauts) ; celui du NAS n'est pas noté. Disque : `/volume1` de 3,7 To | Beszel (pas de `mem_report` sur le NAS), UGOS |
| Hôte Proxmox | le SSD SATA partagé avec la VM docker | non chiffrée | Beszel (CPU et mémoire de l'invité remontés avec le jeton Proxmox) |
| Storage Box | l'espace : 80 % déclenche l'alerte | 51,6 % au 16/11/2026 (529 Gio sur 1024, dont 25 Gio d'instantanés) | contrôle du lundi, console Hetzner |

### Les outils de mesure

- **`mem_report`** (docker, pi, flip ; pas le NAS ni Pangolin) : chaque lundi à 09:00, un message ntfy par hôte (conteneurs à agrandir, à réduire, sans limite) et en pied la somme des pics, la somme des `mem_limit` et la RAM ([README](../ansible/roles/mem_report/README.md), [supervision.md](supervision.md#alertes-et-sondes)).
- **Alertes Beszel** : hôte muet 5 min, CPU au-dessus de 80 % et mémoire au-dessus de 90 % sur 10 min, disque au-dessus de 85 % ; la VM docker est plus serrée (CPU 70 %, mémoire 85 %, disque 80 %, I/O wait au-dessus de 20 % sur 15 min) ([supervision.md](supervision.md#les-agents-beszel)).
- **Compteurs du disque de la VM docker** : `/proc/pressure/io` et `io.stat` du cgroup de chaque conteneur, deux relevés à 10 minutes d'écart, hors de la fenêtre de borgmatic ([resource-limits.md](conventions/resource-limits.md#disk-io-docker-vm), [disque-plein-vm-lente.md](runbooks/disque-plein-vm-lente.md#diagnostic)). Jamais `journalctl --since -30days` ni `find /` sur ce disque.
- **Rapport des coûts** : voir plus haut.

## Quand un hôte sature, quoi couper

**Proposition, à valider.** Rien de ce qui suit n'est une règle du dépôt : c'est un ordre, du moins pénible au plus pénible, construit sur ce que le dépôt dit de chaque appli. Le « comment » d'une pause est dans [app-en-pause.md](runbooks/app-en-pause.md) (quatre endroits à changer, `tofu apply` de `pangolin_config`, un merge qui redéploie `docker.yml` en entier ; en urgence, `systemctl --user disable --now dc@<appli>` d'abord).

1. **Sans toucher aux applis.** Les images obsolètes (`docker-image-prune.timer`, ou `systemctl --user start docker-image-prune.service`), les journaux (`journalctl --vacuum-size=200M`), puis relever lequel des conteneurs est collé à son `mem_limit` : le remonter à environ 2 fois son pic coûte moins qu'une pause ([disque-plein-vm-lente.md](runbooks/disque-plein-vm-lente.md#reparation)).
2. **Ce qui est à l'essai ou temporaire.** MediaManager sur le NAS (« on trial », ses qBittorrent et Prowlarr tournent derrière gluetun) ; `dav_copy`, copie temporaire sans conteneur. Le seul prix est de perdre l'essai.
3. **Ce qui est sans état ou dont l'historique compte peu.** PairDrop et BentoPDF sont sans état (`apps.md`) : rien à restaurer. Speedtest Tracker et Jellystat gardent un historique (copie SQLite et dump PostgreSQL dans Borg) : en pause leurs données restent en place, il y a seulement un trou dans les courbes. Les deux démos statiques Neonova et vitrine asso n'ont pas de données à risque.
4. **Ce qui pèse sur le disque ou le CPU de fond.** Sur la VM docker, la base de Dawarich fait 93 % des lectures mesurées (PR #1095), à son pic de minuit ([resource-limits.md](conventions/resource-limits.md#disk-io-docker-vm)) ; les traitements par lots plafonnés à `cpus: 2.00` (Papra pour l'OCR, Karakeep) peuvent attendre qu'on les relance. Sur le NAS, arrêter `immich_ml` (`systemctl stop dc@immich_ml`) reporte le calcul des photos sur le ML du Pi, qui est lui-même petit.
5. **Ce qui sert au foyer au quotidien** (Immich, Nextcloud, Jellyfin, Open WebUI, Wishlist, FreshRSS…) : à ne couper qu'en dernier, et seulement en le disant au foyer.
6. **Jamais, sans reconstruire autour** : la pile Pangolin, Pocket ID, ntfy (qui portent les accès et les alertes), borgmatic, Newt, Beszel et Uptime Kuma.

Deux limites à garder en tête :

- Une appli en pause **ne libère rien sur la Storage Box** : son dépôt et ses archives restent tels quels, seule la configuration borgmatic part ([app-en-pause.md](runbooks/app-en-pause.md#pourquoi-la-configuration-borgmatic-part)).
- Monica 3.7 (rôle `monica_v4`) n'est pas proposée : elle est en pause depuis le 08/12/2026 (`apps.md`), ses contacts étant dans Monica 6.

## Storage Box à 80 %

Ce que le dépôt dit déjà : le contrôle du lundi compte les données et les instantanés (`stats.size`) contre la taille du forfait, et échoue à 80 % ou plus, ou si le dernier instantané a plus de 48 h, ou s'il en reste moins de 7 ([ci.md](conventions/ci.md#storage-box-quota)). La rétention est fixée dans le modèle commun de borgmatic, pour tous les dépôts : 7 quotidiennes, 4 hebdomadaires, 6 mensuelles, 1 annuelle (`ansible/roles/borgmatic/templates/app.yaml.j2`), compression `zstd,10`, vérifications du dépôt tous les 15 jours et des archives tous les mois. Les instantanés de la box (9, au plus 10 sur une BX11) comptent dans l'usage. Voir [matrice-des-donnees.md](matrice-des-donnees.md#hors-de-la-maison-mentionne-dans-le-depot) pour ce que contient chaque dépôt et ce qui n'a aucune autre copie.

**Proposition, à valider** : la conduite à tenir.

1. **Voir ce qui occupe la place.** Le message du contrôle donne le total, les données et les instantanés. Par dépôt : `borg info` sur le dépôt (c'est ce que le runbook du Pi utilise pour la photothèque, 488 Go à la source, mesuré le 08/12/2026), ou la taille des dossiers `backup/<hôte>/<appli>` depuis le compte principal. Les gros dépôts attendus sont ceux d'Immich (les originaux sont dans Borg) et de la VM docker.
2. **Ne pas désactiver le plan d'instantanés.** Les instantanés de la box (9 jours) sont le filet contre un hôte compromis, pas une économie.
3. **Libérer sans perdre de protection**, dans cet ordre :
   - exclure ce qui n'a pas à être sauvegardé d'une appli (`borgmatic_app_exclude_patterns`, un `borgmatic_exclude_patterns` partagé) ; l'espace revient au prochain `compact` ;
   - supprimer le dépôt d'une appli retirée : `decommission_app` avec `decommission_app_destroy_remote_backup`, **irréversible** et à décider avant le premier passage ([README](../ansible/roles/decommission_app/README.md)) ;
   - baisser une rétention dans le modèle commun (une PR, tous les dépôts, effet au prochain `prune` puis `compact`) : à décider, ça réduit la profondeur de l'historique de tout le monde.
4. **Changer de forfait** quand l'usage monte durablement malgré cela, ou que les gros dépôts (Immich) grossissent plus vite que ce qu'on peut retirer. Le forfait est `storage_box_type = "bx11"` dans `tofu/pangolin/storage_box.tf` ; la box a `prevent_destroy` et `delete_protection`, donc **jamais un remplacement**. Le dépôt n'écrit pas si Hetzner et le provider permettent un changement de forfait en place : **à vérifier avant** d'écrire la procédure, et à faire par la console si Tofu veut remplacer la box.
5. **Seuil de décision proposé** : à 80 %, relever par étapes 1 à 3 ; au-delà de 90 %, commander le forfait. Ces deux chiffres sont à valider.

La kDrive miroir n'est pas dans Borg depuis le 07/11 pour cette raison (« ne tient pas sur la Storage Box », matrice des données).

## Essais et applis gelées

Ce qui n'est pas installé pour de bon : chacun a un hôte, un poids mémoire (les `mem_limit` des modèles de rôle, pas des mesures) et une décision à prendre. Les dates sont reprises dans le [calendrier](calendrier.md#3-echeances-datees).

| Quoi | Hôte | Mémoire (`mem_limit`) | Où on en est | À décider, et quand |
|---|---|---|---|---|
| MediaManager (essai) : films et séries demandés, cherchés par Prowlarr, téléchargés par qBittorrent derrière gluetun | NAS (`nas.yml`) | 1 Gio MediaManager + 256 Mio PostgreSQL + 1 Gio qBittorrent + 256 Mio Prowlarr + 256 Mio gluetun, soit environ 2,75 Gio de limites (pic mesuré de MediaManager : 463 Mio, le 22/11/2026) | à l'essai depuis le 01/11/2026 (première PR du rôle) ; décision début février 2027 | garder ou retirer (« Retirer l'essai », [README du rôle](../ansible/roles/mediamanager/README.md)) : date de décision : **début février 2027** (un trimestre d'essai, fixée le 08/12/2026) ; la clé WireGuard et son certificat expirent après un an |
| Monica 3.7 (`monica_v4`, `crm.sylvain.dev`) | VM docker | 1 Gio + 768 Mio quand elle tourne ; en pause depuis le 08/12/2026, donc 0 aujourd'hui | gelée ; ses contacts sont dans Monica 6 (`monica_crm`, `crm.sylvain.cloud`, qui tourne à côté) | réévaluer à la fin de mars 2027 : la supprimer ([skill `remove-app`](../ansible/roles/decommission_app/README.md)) ou la reprendre ([app-en-pause.md](runbooks/app-en-pause.md)) ; pas de pause ni de migration à proposer avant |
| `dav_copy` : copie à sens unique des agendas, tâches et contacts de Nextcloud vers Infomaniak, avant la bascule des téléphones | VM docker (une unité systemd chaque heure, pas de conteneur) | `MemoryMax=256M` | temporaire (« parallèle » de deux semaines) ; ce n'est pas une sauvegarde | fin prévue fin décembre 2026 ou début janvier 2027 (date exacte **à fixer**) : retirer le rôle, révoquer les mots de passe d'application créés pour lui |

## Avant d'ajouter une appli

Ce que le dépôt dit déjà ([resource-limits.md](conventions/resource-limits.md#doctrine)) : un `mem_limit` d'environ 2 fois le pic mesuré (`memory.peak`), jamais en dessous ; `mem_reservation` d'environ le pic pour une base ; pas de `cpus:` sauf `cpus: 2.00` et `cpu_shares: 512` pour un traitement par lots. Le rapport du lundi affiche la somme des pics et celle des `mem_limit` sans seuil ([README de `mem_report`](../ansible/roles/mem_report/README.md) : « décider d'un seuil avant d'ajouter une appli »).

**Proposition, à valider** : la règle manquante.

- La somme des `mem_limit` ne se plafonne pas : elle vaut déjà environ 2,5 fois la RAM de la VM docker (29,5 Gio pour 12 Gio, audit du 11/11/2026) et le dépôt la juge tenable tant que les pics ne coïncident pas. La règle porte sur la somme des **pics mesurés** et des `mem_reservation`.
- Avant d'ajouter une appli à la VM docker : relever dans le dernier rapport du lundi la ligne « Somme des pics », lui ajouter le pic attendu de l'appli (à défaut de mesure : celui d'une appli comparable déjà là), et ne continuer que si le total reste **sous 60 % de la RAM** (7,2 Gio sur 12). Au-dessus, mettre une appli en pause (section précédente) ou agrandir la VM d'abord. Le 60 % est un chiffre à valider ; il laisse de la place au cache de pages, dont dépend le disque lent.
- La somme des `mem_reservation` (bases) reste sous la moitié de la RAM (6 Gio sur 12), pour que la réservation protège vraiment le cache de chacune. Chiffre à valider.
- Une appli neuve entre avec le `mem_limit` de sa première semaine, recalé après 7 jours de mesure, comme `immich_ml` l'a été.
- Pour le disque : relever `/proc/pressure/io` avant et une semaine après l'ajout, sans appli à forte lecture dans la fenêtre de borgmatic, et rester sous 80 % d'usage (alerte Beszel de la VM docker).
- Les autres hôtes : flip n'a « pas de mémoire libre », le Pi a 3,8 Go : aucune appli n'y est ajoutée sans mesure préalable.

## Questions encore ouvertes

- **Agrandir la partition et le système de fichiers après `docker_vm.disk_size`.** Le dépôt prouve que `tofu apply` agrandit le disque virtuel **à chaud** (les disques sont hotpluggables, [README de `tofu/proxmox`](../tofu/proxmox/README.md)) ; l'invité, lui, agrandit sa partition et son système de fichiers au démarrage, sans réglage du dépôt : relevé sur la VM le 25/12/2026, Debian 13, cloud-init 25.1.4, les modules `growpart` et `resizefs` sont dans `/etc/cloud/cloud.cfg` et leur fréquence est `PER_ALWAYS` (à chaque démarrage, `cc_growpart.py`, `cc_resizefs.py`) ; la racine est un `ext4` sur `vda1`, dernière partition du disque, et elle remplit les 190 Gio (`lsblk`, `df`). Il faut donc **redémarrer la VM** après l'`apply`. Non essayé : un agrandissement réel suivi d'un redémarrage ; sans redémarrage, `growpart` puis `resize2fs` à la main sont la voie connue, pas une procédure jouée ([disque-plein-vm-lente.md](runbooks/disque-plein-vm-lente.md#reparation)).
- **L'électricité du premier tableau** est une estimation (consommation typique de ce matériel, 0,20 €/kWh) : la remplacer par une mesure à la prise wattmètre si elle compte.
- **Le seuil de l'alerte mémoire** : voir la proposition ci-dessus.
