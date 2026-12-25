# Santé des disques : S.M.A.R.T., usure, scrub Btrfs

Ce qui prévient avant qu'un disque ne meure (NAS, SSD de l'hôte Proxmox), ce
qui ne prévient pas, et les contrôles à faire à la main. Une fois le disque
mort : [disque-nas-mort.md](disque-nas-mort.md),
[hote-proxmox-mort.md](hote-proxmox-mort.md).

Écrit depuis le dépôt et le code de Beszel 0.21.1 (l'image du hub est en
0.21.2 : ce qui est lu dans le code est à revérifier). Rien ici n'a été relevé
sur un hôte, sauf mention : ce qui touche le matériel, UGOS ou l'interface de Beszel est marqué « à
vérifier ».

## Une alerte sonne : premier réflexe

```mermaid
flowchart TD
    A[Alerte] --> B{Laquelle ?}
    B -->|Beszel : disque FAILED| C[Copier ce qui compte, puis disque-nas-mort.md ou hote-proxmox-mort.md]
    B -->|Moniteur S.M.A.R.T. hôte down ou message ntfy scripts| D[Lire le message : N constats]
    D --> E[smartctl -H -A sur le disque nommé]
    E --> F{Seuil du tableau trimestriel franchi ?}
    F -->|oui| C
    F -->|non, hausse isolée| G[Noter les valeurs, relire au prochain contrôle]
    D -->|disque illisible| H[Pont USB ou permission : page S.M.A.R.T. de Beszel]
    B -->|Thin pool Proxmox down| I[lvs -a sur pve : libérer de la place]
```

## Ce que le dépôt fait déjà

| Hôte | Disques lus par l'agent Beszel | Déclaré dans |
|---|---|---|
| `nas` | `sda` et `sdb` (WD40EFZZ, la paire du RAID 1) ; `sdc` (WD30EZRX en USB) laissé hors de l'agent depuis son décrochage USB, suivi par `smart_check` ; `sdb` négocie son lien SATA à 3 Gb/s au lieu de 6 (constaté, pas une panne) | `host_vars/nas` |
| `pve` | `sda`, le SSD M.2 SATA qui porte l'hôte, `local-lvm` et donc **tout** le disque de la VM docker | `pve.yml` |
| `pi` | le NVMe derrière un pont USB : peut ne rien remonter | `host_vars/pi` |

Un disque listé qui disparaît (USB débranché ou décroché) empêche la
recréation du conteneur de l'agent (`devices:` du compose : Docker refuse un
périphérique absent, vécu au NAS) : le retirer de la liste avant le
prochain déploiement, le remettre une fois rebranché.

La VM docker, flip, Pangolin et le LXC ne voient qu'un disque virtuel : leur
usure se lit sur `pve` (ou chez Hetzner). Les autres hôtes n'ont rien à lire.

**Alerte automatique.** Beszel prévient quand l'état d'un disque **empire**
depuis `PASSED` (`internal/alerts/alerts_smart.go`), sans rien à déclarer dans
`beszel_alerts` ni seuil à régler. En 0.21.1 l'état ne prend que les valeurs
`PASSED`, `FAILED` et `UNKNOWN` (`agent/smart_parse.go`) : l'alerte réelle est
`PASSED` vers `FAILED`, le `WARNING` du code d'alerte n'est jamais produit.
Le disque est relu toutes les heures par défaut : l'alerte peut arriver une
heure après le verdict. Le message part aux
utilisateurs du système (`config.yml` : le compte administrateur) par leurs
canaux : l'e-mail (SMTP réglé dans l'interface du hub) et Telegram (clés
SOPS `beszel_telegram_bot_token` et `beszel_telegram_chat_id`, présentes ;
[README du rôle](../../ansible/roles/beszel/README.md)).
Un disque `UNKNOWN` (illisible) ne déclenche rien, et un disque qui passe
d'`UNKNOWN` à `FAILED`, ou qui apparaît déjà `FAILED`, non plus : seule la
transition depuis `PASSED` prévient. Un système en sourdine dans l'interface
(notifications silencieuses) ne reçoit rien.

À côté : l'alerte `Temperature` (80 °C sur 10 min) sur `nas`, `pi`, `pve`, et
`Status` (hôte muet 5 min) partout.

## Ce que Beszel ne fait pas

L'état d'un disque est le verdict global de `smartctl` (`agent/smart_parse.go`).
Donc :

- **Pas d'alerte sur l'usure.** Le pourcentage utilisé d'un SSD est affiché
  parmi les attributs, pas surveillé. Un SSD SATA ne passe en `FAILED` que
  lorsque l'attribut d'usure franchit le seuil du constructeur : tard.
- **Pas d'alerte sur les secteurs réalloués, en attente ou non corrigeables**
  d'un disque dur : un WD Red peut en accumuler en restant `PASSED`.
- **Rien si le disque n'est pas lu** (pont USB sans passage SMART, permission) :
  il faut le voir dans la page S.M.A.R.T. du système.

Aucun réglage du rôle `beszel` ne comble cela : ses alertes sont les types du
hub, et il n'en existe pas pour les attributs. Le rôle `smart_check` le fait,
voir « Alerte hebdomadaire sur l'usure et les secteurs ».

## À régler dans l'interface de Beszel (https://monitoring.sylvain.cloud)

À faire une fois, puis après un changement de disque. Rien ne se pose par
Ansible, et le dépôt ne peut pas le vérifier.

1. **Un canal qui arrive.** Réglages, notifications : le SMTP fonctionne
   (envoyer le message de test) ; sinon un SMTP absent rend l'alerte S.M.A.R.T.
   muette. À vérifier.
2. **Les disques sont lus.** Pages S.M.A.R.T. de `nas` (`sda` et `sdb`), de
   `pve` (un disque) et du `pi`, état `PASSED`, modèle et température renseignés. Un disque
   absent ou `UNKNOWN` ne préviendra jamais ; pour le pont USB du Pi,
   `smartctl` peut exiger un type (`beszel_agent_smart_devices`, champ `type`).
3. **Le système a bien un utilisateur** (le compte administrateur) : il vient de
   `config.yml`, rien à faire sauf si l'interface montre un système sans
   utilisateur.

## Contrôle trimestriel à la main (usure, secteurs)

Lecture seule, en root sur `pve`, avec `sudo` sur le NAS (`/usr/sbin/smartctl` y est ; l'agent Beszel du NAS emporte le sien : `docker exec beszel-agent smartctl --version` donne 7.5, relevé le 25/12/2026).

```bash
smartctl -H -A /dev/sda    # sur chaque disque : sda, sdb, sdc au NAS (sdc s'il est revenu) ; sda sur pve
smartctl -H -A -d sntrealtek /dev/sda   # sur le Pi (voir sa ligne ci-dessous)
```

| Disque | À lire | Remplacer ou racheter quand |
|---|---|---|
| NAS (HDD ; `sdc` fait exception, voir « Alerte hebdomadaire ») | 5 `Reallocated_Sector_Ct`, 197 `Current_Pending_Sector`, 198 `Offline_Uncorrectable` (valeur brute, `RAW_VALUE`) ; 199 `UDMA_CRC_Error_Count` (câble) | 197 ou 198 supérieur à 0 : copier ce qui compte et remplacer le disque, sans attendre qu'il croisse. 5 supérieur à 0 **et en hausse** d'un contrôle à l'autre : idem. 199 en hausse : changer le câble ou le pont USB |
| `pve` (SSD SATA) | l'attribut d'usure du modèle : 177 `Wear_Leveling_Count`, 173, 169, 202, 231 ou 233 (valeur **normalisée** `VALUE`, 100 neuf, qui descend ; sur certains modèles le brut est le pourcentage déjà consommé, lire le nom de l'attribut) ; 232 `Available_Reservd_Space` | normalisée sous 20 : racheter ; sous 10 : sans attendre. Le modèle n'est pas dans le dépôt (SSD 512 Go, usure à 100 au premier relevé) |
| `pi` (NVMe, pont USB) | `smartctl -H -A -d sntrealtek /dev/sda` : `Percentage Used`, `Available Spare`, `Media and Data Integrity Errors` | `Percentage Used` au-delà de 80 : racheter ; `Available Spare` sous 20 ou erreurs d'intégrité non nulles : sans attendre. Si le pont ne remonte rien, ce contrôle est le seul |

Noter la date et les valeurs hors du dépôt, pour voir la pente. Une pente vaut mieux qu'un seuil.

## Scrub Btrfs du NAS

UGOS n'est pas géré par le dépôt (aucune modification système d'UGOS) : le rôle
`nas` ne touche que les réglages NFS. **Pas de timer posé par le dépôt**, parce
qu'un `btrfs scrub` programmé de l'extérieur ajoute une unité systemd au système
d'UGOS, peut doubler un scrub qu'UGOS programme déjà, et que le RAID 1 est
un `md` sous Btrfs (`md1`, puis LVM, puis Btrfs sur `/volume1` ; `lsblk` le montre), ce
qui change ce que le scrub répare.

**Relevé le 25/12/2026** (`sudo btrfs scrub status /volume1`) : un scrub a tourné le samedi 07/11/2026 à 00:58, 3 h 18, 1,92 Tio, « no errors found » ; d'après [disque-nas-mort.md](disque-nas-mort.md) il a été lancé à la main ; s'il en existe un de planifié dans UGOS : non relevé. **À vérifier dans UGOS** (menu à chercher : stockage, volume `volume1`,
maintenance ou vérification) :

1. Existe-t-il un scrub planifié du volume, et quand a-t-il tourné la dernière
   fois ? S'il y en a un, **ne rien ajouter**.
2. Sinon, le lancer à la main un dimanche en journée et le planifier si UGOS le
   permet. Éviter 21:00 (vzdump), 02:30 (borgmatic), 04:00 (kDrive) et
   10:00 les 2 et 16 du mois (test de restauration vzdump, qui relit l'archive
   sur le NAS) : le scrub lit tout le volume et ralentit les quatre.

Lecture seule, sur le NAS, pour constater (sans rien lancer) :

```bash
sudo btrfs scrub status /volume1   # dernier scrub, erreurs trouvées et corrigées
sudo btrfs device stats /volume1   # tous les compteurs doivent être à 0
```

État relevé : un seul scrub a tourné, lancé à la main (3 h 18 pour 1,93 Tio), et aucun scrub ni
vérification `md` n'est planifié que l'on ait trouvé (ni `/etc/cron.d/mdadm` ni
timer ; la table `pool_cron_plan` de `/etc/nas_storage/storage_db.db`, où UGOS
semble planifier ses tâches par pool, est vide, lien avec le scrub non prouvé). Le RAID 1 étant un `md` sous Btrfs, un scrub détecte une corruption des données sans la réparer depuis l'autre disque ; `mismatch_cnt` de `md1` (`/sys/block/md1/md/`) était à 0.
À régler dans le gestionnaire de stockage d'UGOS (libellé « nettoyage des
données », menu non relevé). Pour relire sans rien changer :

```bash
sudo sqlite3 -readonly -header /etc/nas_storage/storage_db.db 'select * from pool_cron_plan;'
```

Des compteurs non nuls, ou des erreurs non corrigeables, valent une alerte :
copier ce qui compte, puis [disque-nas-mort.md](disque-nas-mort.md). Le RAID 1 étant
un `md` sous Btrfs, le scrub **détecte** une corruption mais ne la répare
pas depuis le second disque : la vérification du RAID (`md`) est l'affaire
d'UGOS, à vérifier aussi (`cat /proc/mdstat` : `[UU]` tant que les deux disques sont là ; relevé le 25/12/2026 : `md1` `raid1` `[2/2] [UU]`, `sync_action` `idle`, et `/etc/cron.weekly/` du NAS contient `checkarray` et `mdcheck` ; qui les lance et si UGOS programme sa propre vérification : non relevé).

## Remplissage du thin pool de pve

Beszel ne mesure que `/` de `pve`, pas `local-lvm`. Le rôle `thin_pool_check`
([README](../../ansible/roles/thin_pool_check/README.md)) lit `lvs` toutes les
6 heures et pousse le moniteur Uptime Kuma « Thin pool Proxmox » : down (Telegram
et ntfy) dès que les données **ou** les métadonnées d'un thin pool atteignent
85 %. Un pool plein
gèle la VM docker et le LXC : libérer de la place (`lvs -a`, disque de la VM
docker) avant d'agrandir quoi que ce soit.

## Alerte hebdomadaire sur l'usure et les secteurs

Le rôle `smart_check` ([README](../../ansible/roles/smart_check/README.md))
comble ce que Beszel ne fait pas. Chaque lundi à 07:30, `smart-check.timer` lit
chaque disque par `smartctl -j` sur `pve` (`sda`), le Pi (le NVMe, `-d
sntrealtek`) et le NAS (`sda`, `sdb`, et `sdc` en `-d sat` : il a décroché du bus
USB une fois, puis est revenu), applique **les seuils du tableau
du contrôle trimestriel ci-dessus**, publie sur ntfy (topic `scripts`) et
pousse le moniteur Uptime Kuma « S.M.A.R.T. <hôte> ».

- **Elle sonne sur une hausse**, pas à chaque passage : chaque constat garde le
  plus haut niveau déjà annoncé, par numéro de série (le chemin au NAS, dont le
  `smartctl` n'en donne pas). `sdc` (défaillant : 2167 secteurs en attente et 2031 non corrigeables au dernier
  relevé, 680 Mo dessus ; il reste branché mais rien ne doit compter sur lui,
  la règle « remplacer le disque » du tableau trimestriel ne s'applique pas à
  lui, cause du décrochage non établie ; signature au noyau : `tag#0 timing out command, waited 30s` puis `usb 4-2: USB disconnect` dans `dmesg`, plus de `/dev/sdc`) sonnera une fois au premier passage, puis seulement si un
  compteur grossit. Ce qui reste en cours se lit dans le message du moniteur
  (« N constat(s) : … »). Une alerte annoncée et ignorée ne revient donc pas :
  le contrôle trimestriel reste la relecture de fond.
- **Un disque illisible** trois fois de suite, à 15 s d'intervalle (un disque
  USB en veille refuse la première lecture), met le moniteur en `down` (le Pi
  derrière son pont, par exemple) : le silence ne passe pas pour une bonne santé.
- Le contrôle à la main reste utile pour la pente, que l'alerte ne dit pas.

Déploiement : `pi.yml` par la CI (installe `smartmontools`, absent du Pi),
`pve.yml` et `nas.yml` à la main : `ansible-playbook pve.yml --tags smart_check`
et `ansible-playbook nas.yml --tags smart_check`, après un `tofu apply` de
`tofu/pangolin_config` (les trois moniteurs), sans quoi rien n'est poussé.
