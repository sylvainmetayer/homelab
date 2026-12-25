# Le Raspberry Pi (ou son SSD) est mort

Jamais joué de bout en bout : restauration complète non planifiée (voir [runbooks/README](README.md#jamais-joues)).

Le Pi (192.168.1.96) fait tourner Immich (avec Selfie
Timelapse) et le premier Blocky. Il est volontairement hors de Proxmox
([ADR 0020](../adr/0020-garder-le-raspberry-pi-pour-immich.md)) : sa seule
sauvegarde est **Borg** (`backup/pi/immich`, chaque nuit à 01:00). Pas de
vzdump, pas d'image.

## Symptôme

- `photos.sylvain.cloud` répond 503, le moniteur Immich est rouge, le Newt du
  site `pi` est hors ligne.
- Moniteur « DNS Raspberry Pi » rouge : **plus d'Internet sur le poste de
  Sylvain**, le seul réglé sur Blocky (constaté par Sylvain, décembre 2026,
  [ADR 0012](../adr/0012-filtrage-dns-blocky.md)). Premier geste, avant de
  réparer le Pi : le contournement d'urgence de [dns-blocky.md](dns-blocky.md)
  (donner le DNS de la Bbox au poste à la main).
- Le Pi ne répond plus au ping ; `mise run ssh_pi` échoue.

## Diagnostic

1. Courant, câble, voyants. Brancher écran et clavier : le Pi démarre-t-il ?
2. Le SSD : un NVMe derrière un pont USB (Beszel ne remonte peut-être pas son
   S.M.A.R.T., `host_vars/pi` ; le moniteur « S.M.A.R.T. Raspberry Pi » de
   `smart_check` passe `down` s'il est illisible). Un Pi qui boote sur un
   autre SSD de test dit si c'est le Pi ou le disque.
3. **Les photos prises depuis la dernière sauvegarde de 01:00 ne sont que sur
   les téléphones.** Ne rien supprimer sur les téléphones avant le premier
   passage de borgmatic après la restauration.
4. Le dépôt Borg est-il intact ? Dernière archive récente, moniteur « Backup
   Immich » vert avant la panne ; sinon, lire
   [sauvegarde-et-restauration.md](sauvegarde-et-restauration.md).

## Réparation

1. **Système** : Raspberry Pi OS (Debian 13, `docs/conventions/ansible.md`) sur
   le SSD avec l'outil officiel Raspberry Pi Imager : nom d'hôte `reese`
   (celui du Pi actuel ; passer à `pi` reste un choix à
   faire), compte `sylvain`, clé SSH. Aucun `BOOT_ORDER` à reporter : le Pi
   démarre sur le SSD USB avec l'ordre par défaut, sans carte SD insérée.
   Le Pi actuel (relevé le 25/12/2026) : Raspberry Pi 4 Model B Rev 1.2,
   Debian 13 (trixie), noyau `6.18.65+rpt-rpi-v8`, et `/etc/rpi-issue` dit
   « Raspberry Pi reference 2024-07-04 » (pi-gen) : l'image d'origine date de
   juillet 2024 et le système a été monté en Debian 13 depuis. L'image exacte
   à poser pour un Pi neuf reste un choix (le Pi est « à la main », hors Tofu).
2. **Réseau** : IP `192.168.1.96`. Le Pi l'obtient par DHCP (« Wired connection 1 ») : le bail est réservé dans la
   Bbox, par adresse MAC, sans quoi un Pi ou une Bbox neufs lui donneraient une
   autre adresse : un **nouveau Pi a une nouvelle MAC**, mettre la réservation à
   jour ([bbox-remplacee.md](bbox-remplacee.md)). C'est l'IP que Blocky publie
   (et que le DHCP annoncera comme DNS après la bascule, reportée) ; Immich et l'accès `pi.internal` la
   visent aussi.
3. **Clé d'hôte** : à lire sur le Pi (écran et clavier), jamais par
   `ssh-keyscan` ; remplacer la ligne `pi,pi.internal,…` d'`ansible/known_hosts`
   par PR ([cle-hote-ssh-changee.md](cle-hote-ssh-changee.md)). La CI lit ce
   fichier.
4. **Base et clé de sauvegarde**, depuis `ansible/`, `--check --diff` avant :

   ```bash
   ansible-playbook 00-setup.yaml --limit pi
   ansible-playbook pi.yml --tags setup    # Docker, security, borgmatic, newt
   ansible-playbook backup.yaml            # autorise la nouvelle clé chez backup-pi
   ansible-playbook pi.yml --tags backup   # /etc/borgmatic.d/immich.yaml
   ```

   (même méthode que [reconstruction-pangolin.md](reconstruction-pangolin.md),
   étapes 4 et 5. `--tags backup` pose bien la config d'Immich : la tâche
   « Configure borgmatic backup for immich » porte le tag `backup` et le
   passe à l'`include_role`, `ansible/roles/immich/tasks/main.yml`.)
   Le Newt du site `pi` reprend ses identifiants de SOPS
   (`newt_pi_client_id`) : le site Pangolin n'est pas recréé.
5. **Restaurer avant de lancer Immich**, en root sur le Pi :

   ```bash
   borgmatic=/root/.local/bin/borgmatic
   config=/etc/borgmatic.d/immich.yaml
   $borgmatic list --config $config
   # Directement en place : le SSD ne tient pas la photothèque deux fois.
   # Forme non essayée : vérifier d'abord le chemin par `borgmatic list`.
   $borgmatic extract --config $config --archive latest --path opt/apps/immich --destination /
   ```

   Le dossier `library` (les photos) pèse ce que pèse la photothèque (488 Go,
   dont 386 Go d'originaux, mesuré le 08/12/2026 ; `borg info` donne la taille) : sur le SSD de 931,5 Go
   elle ne tient pas deux fois, d'où l'extraction directe en place, sans copie
   intermédiaire.
6. **La base** : la démarrer seule, puis rejouer le dump, Immich arrêté
   (sinon il migre pendant le rejeu) :

   ```bash
   cd /opt/apps/immich && docker compose up -d database
   # Le dump porte les droits du rôle de Power Tools : pg_restore s'arrête
   # sur un rôle absent. Créé ici vide, pi.yml lui donne connexion et mot de
   # passe à l'étape 7.
   docker compose exec database sh -c 'until pg_isready -h 127.0.0.1 -U postgres; do sleep 2; done; psql -U postgres -c "CREATE ROLE power_tools"'
   $borgmatic restore --config $config --archive latest
   ```

   Si le `pg_restore` de l'hôte refuse le dump, rejouer avec celui du
   conteneur, comme pour [healthlog.md](healthlog.md#restauration-depuis-borg).
7. **Le reste**, comme au déploiement normal :

   ```bash
   ansible-playbook pi.yml --check --diff
   ansible-playbook pi.yml
   ```

   Blocky revient avec le rôle (`--tags blocky` seul si on ne veut que lui).
   Un redémarrage du Pi applique le réglage mémoire du noyau
   (`host_vars/pi`).

## Vérification

- `docker ps` sur le Pi : tout `Up` ; `https://photos.sylvain.cloud` répond ;
  la photothèque a ses photos et ses albums (la CI ne le contrôle que sur la
  base, [restore-test](../../.github/restore-test/README.md)).
- Le site `pi` est en ligne dans Pangolin ; `dig +short @192.168.1.96 example.com`
  répond ; moniteur « DNS Raspberry Pi » vert.
- L'appli mobile renvoie ses photos manquantes ; la sauvegarde de 01:00
  réussit (moniteur « Backup Immich »), et seulement alors les téléphones
  peuvent être allégés.

## Prévention

- **Le Pi est un point de défaillance unique pour le DNS du poste de Sylvain** (constaté par Sylvain, décembre 2026 : Blocky du Pi arrêté, plus d'Internet sur ce poste ; le reste de la maison utilise le DNS de la Bbox, jusqu'à la bascule du DHCP, à réévaluer vers mars 2027). Le garder à jour et sain, et savoir faire le contournement de [dns-blocky.md](dns-blocky.md) sans lui.
- Garder `backup/pi/immich` éprouvé : le test de restauration de la CI le
  rejoue le 1er et le 15 du mois (base et échantillon de fichiers, pas la
  photothèque entière).
- La photothèque n'a qu'une copie hors du Pi (Borg). Le Pi n'est pas dans
  vzdump et ne le sera pas (ADR 0020) ; la durée d'une restauration complète
  n'a pas été mesurée : à faire une fois, sur un SSD de rechange.

## À vérifier sur place

**Sur le Pi actuel**, tant qu'il marche :

- Nom d'hôte : `reese` ([docs/conventions/ansible.md](../conventions/ansible.md)
  le dit aussi) ; passer à `pi` reste à choisir, puis vérifier le nom du bail
  dans la Bbox (`pi.lan` est servi par la Bbox, pas par Blocky).
- Système (Debian 13), EEPROM (aucun `BOOT_ORDER`, seul `POWER_OFF_ON_HALT=0` :
  `vcgencmd bootloader_config` donne aussi `BOOT_UART=0` et `WAKE_ON_GPIO=1`),
  disque (SSD USB de 931,5 Go) : relevés sur le Pi le 25/12/2026, conformes ;
  à relire après un changement de disque ou de version.

**Interface de la Bbox** :

- Le bail réservé `192.168.1.96` : la MAC qu'il vise, à changer pour un Pi
  neuf ([bbox-remplacee.md](bbox-remplacee.md)).
- DNS annoncés par le DHCP : ceux de la Bbox (`192.168.1.200` puis `192.168.1.96` seulement si la bascule vers Blocky a été faite).

**Beszel et Uptime Kuma** : page S.M.A.R.T. du Pi non vide, moniteur
« S.M.A.R.T. Raspberry Pi » vert ; sinon le pont USB ne remonte rien et le
contrôle trimestriel à la main est le seul
([sante-des-disques.md](sante-des-disques.md)).
