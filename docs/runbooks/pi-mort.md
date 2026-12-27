# Le Raspberry Pi (ou son SSD) est mort

Joué en partie le 25/12/2026 : les données et Immich, en entier, sur une [copie jetable](#exercice-copie-jetable) (36 min). La réinstallation d'un Pi, elle, n'a jamais été jouée (voir [runbooks/README](README.md#jamais-joues)).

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
   Le Pi actuel est un Pi 4 Model B Rev 1.2 ; son image d'origine date de
   juillet 2024 (`/etc/rpi-issue`), montée en Debian 13 depuis. L'image d'un
   Pi neuf est un choix (le Pi est « à la main », hors Tofu).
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
   ansible-playbook pi.yml --tags immich   # compose, .env, dc@immich et /etc/borgmatic.d/immich.yaml ; Immich démarre à vide
   ```

   (même méthode que [reconstruction-pangolin.md](reconstruction-pangolin.md),
   étapes 4 et 5. `--tags backup` seul ne pose que la configuration de sauvegarde :
   sans `compose.yaml`, les étapes 5 et 6 échouent.) Ensuite, en root sur le Pi,
   `systemctl stop borgmatic.timer` : sans cela, une sauvegarde de cet Immich vide
   devient la dernière archive, celle que restaurent les étapes 5 et 6.
   Le Newt du site `pi` reprend ses identifiants de SOPS
   (`newt_pi_client_id`) : le site Pangolin n'est pas recréé.
5. **Restaurer avant de lancer Immich**, en root sur le Pi :

   ```bash
   borgmatic=/root/.local/bin/borgmatic
   config=/etc/borgmatic.d/immich.yaml
   $borgmatic list --config $config
   # À côté puis déplacé, sur le même disque : une seule copie de la photothèque
   # à la fois (la forme jouée le 25/12/2026, celle de drill-restore-app).
   mkdir -p /opt/restore
   $borgmatic extract --config $config --archive latest --destination /opt/restore
   systemctl --user -M sylvain@ stop dc@immich   # démarré à vide à l'étape 4
   for d in library timelapse_output timelapse_config; do
     # Rejouée après une première passe, la boucle ne doit rien déplacer ni effacer :
     # sans cette garde, la photothèque déjà en place passerait en `.vide`, puis serait supprimée.
     [ -d "/opt/restore/opt/apps/immich/$d" ] || { echo "$d : déjà déplacé ou absent de l'extraction"; continue; }
     rm -rf "/opt/apps/immich/$d.vide"
     [ ! -e "/opt/apps/immich/$d" ] || mv "/opt/apps/immich/$d" "/opt/apps/immich/$d.vide"
     mv "/opt/restore/opt/apps/immich/$d" /opt/apps/immich/
   done
   ```

   `library` pèse 488 Go, dont 386 Go d'originaux (08/12/2026) : sur le SSD de
   931,5 Go elle ne tient pas deux fois, donc extraire sur ce même disque, où `mv`
   ne recopie rien. Ne pas extraire sur `/` : l'archive porte aussi les
   configurations borgmatic. **Durée** : 35 min sur un serveur du datacenter de la
   Storage Box ; sur le Pi, plus long (connexion de la maison, disque USB,
   processeur), non mesuré : à 500 Mbit/s, la ligne seule demande plus de deux heures.
6. **La base** : la démarrer seule, puis rejouer le dump, Immich arrêté
   (sinon il migre pendant le rejeu) :

   ```bash
   cd /opt/apps/immich && docker compose up -d database
   # Le dump porte les droits du rôle de Power Tools : pg_restore s'arrête
   # sur un rôle absent. Créé ici vide, pi.yml lui donne connexion et mot de
   # passe à l'étape 7. « already exists » : l'étape 4 l'a déjà créé, continuer.
   docker compose exec database sh -c 'until pg_isready -h 127.0.0.1 -U postgres; do sleep 2; done; psql -U postgres -c "CREATE ROLE power_tools"'
   # Le premier démarrage a déjà créé le schéma : base recréée vide avant le dump.
   docker compose exec database sh -c 'dropdb -U postgres --force --if-exists immich && createdb -U postgres immich'
   $borgmatic restore --config $config --archive latest
   ```

   L'enchaînement à la main n'a pas été joué : l'exercice est passé par
   `drill-restore-app`, qui fait les mêmes gestes.

   Si le `pg_restore` de l'hôte refuse le dump, rejouer avec celui du
   conteneur, comme pour [healthlog.md](healthlog.md#restauration-depuis-borg).
7. **Le reste**, comme au déploiement normal :

   ```bash
   ansible-playbook pi.yml --check --diff
   ansible-playbook pi.yml
   ```

   Puis `systemctl start borgmatic.timer` en root sur le Pi, si le playbook ne l'a pas fait.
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
  est mesurée sur un serveur loué (36 min, ci-dessous), pas sur le Pi.

## Exercice : copie jetable

Toute la photothèque restaurée depuis Borg sur un serveur Hetzner loué quelques
heures, avec un Immich complet, sans toucher au Pi. Mêmes outils et même isolation
que [reconstruction-vm-docker.md](reconstruction-vm-docker.md). Environ 1 €. Aussi le
plus court chemin pour **revoir les photos** si la maison est perdue. Ne fusionner
aucune PR qui déploie pendant ce temps.

1. **Serveur** : 640 Go de disque local (`cpx62`, 0,25 €/h ; vérifier qu'il dépasse la
   photothèque d'au moins 60 Go) ; le plan ne crée que trois objets :
   ```bash
   ip=$(curl -4 -s https://ifconfig.me)
   mise exec -- tofu -chdir=tofu/pangolin apply -var "drill={enabled=true,name=\"immich-drill\",server_type=\"cpx62\",allowed_ssh_cidrs=[\"$ip/32\"]}"
   mise exec -- tofu -chdir=tofu/pangolin output -raw drill_known_hosts_line > ansible/known_hosts.drill
   ( umask 077; mise exec -- tofu -chdir=tofu/pangolin output -raw storage_box_restore_test_ssh_private_key > "$XDG_RUNTIME_DIR/drill_borg_key" )
   ```
2. **Base puis Immich à vide** (2 min chacun), depuis `ansible/` :
   ```bash
   D="-e drill_target=drill -e drill_source=pi -e docker_drill_key_file=$XDG_RUNTIME_DIR/drill_borg_key"
   ansible-playbook pi.yml $D --tags setup
   ansible-playbook pi.yml $D --tags immich
   ```
3. **Couper la sortie des conteneurs**, en root sur la copie, avant toute donnée. L'image
   d'Immich n'a ni `wget` ni `curl` : essayer avec `node`, qui doit répondre 200 avant
   la règle et échouer après :
   ```bash
   t() { docker exec immich_server node -e 'fetch("https://example.com",{signal:AbortSignal.timeout(6000)}).then(r=>console.log(r.status),()=>console.log("coupé"))'; }
   t; iptables -I DOCKER-USER -o "$(ip route show default | awk '{print $5}')" -j REJECT; t
   ```
   Un redémarrage de la copie efface cette règle : la reposer avant de laisser
   tourner Immich (la base restaurée porte les réglages OAuth et SMTP de la vraie).
4. **Données** : le rôle PostgreSQL de Power Tools d'abord (étape 6 de « Réparation »),
   puis la restauration hors de la session SSH :
   ```bash
   docker exec immich_postgres psql -U postgres -c 'CREATE ROLE power_tools'
   systemd-run --unit=restaure drill-restore-app immich ; journalctl -fu restaure
   ```
5. **Contrôler** : l'empreinte SHA-1 de chaque original est dans la base
   (`asset.checksum`) ; la recalculer sur tous les fichiers et comparer (75 s mesurées,
   14 processus en parallèle sur le disque local).
6. **Détruire** : « Destruction » de
   [reconstruction-vm-docker.md](reconstruction-vm-docker.md#destruction-fait-partie-de-la-procedure).

Résultat du 25/12/2026, archive de la nuit : 504 Go sur le disque, extraction en 35 min 9 s,
base rejouée en 51 s. Les **99 560 originaux ont la bonne empreinte**, les 273 475
vignettes et vidéos dérivées sont là ; 1 000 photos et vidéos tirées au hasard s'ouvrent par
l'API (aperçu et original). Un seul fichier cité par la base manque, un `.xmp` : il manque
aussi sur le Pi, ce n'est pas la sauvegarde.

### Remettre les photos en ligne depuis la copie

**Seulement si le Pi est mort ou perdu.** La copie prend le tunnel du Pi (site Pangolin
`pi`) : avec un Pi vivant, les deux se disputeraient le trafic. Une fois l'étape 5
passée, `https://photos.sylvain.cloud` revient avec ses comptes, sa connexion Pocket ID
et l'accès de l'appli mobile ; ni le DNS ni `tofu/pangolin_config` ne changent.

1. Débrancher le Pi, s'il existe encore ; dans Pangolin, le site « Raspberry PI » est
   hors ligne.
2. Ouvrir la sortie du tunnel (udp/51820 vers Pangolin). Le même `-var` qu'à l'étape 1,
   avec `newt=true` ; le plan ne change que le pare-feu :
   ```bash
   mise exec -- tofu -chdir=tofu/pangolin apply -var "drill={enabled=true,newt=true,name=\"immich-drill\",server_type=\"cpx62\",allowed_ssh_cidrs=[\"$ip/32\"]}"
   ```
   Tant que la copie sert, tout `apply` de `tofu/pangolin` sans ce `-var` la **détruit**.
3. Sur la copie, retirer la coupure de l'étape 3 (Immich doit joindre Pocket ID, Newt
   doit joindre Pangolin) :
   ```bash
   iptables -D DOCKER-USER -o "$(ip route show default | awk '{print $5}')" -j REJECT
   ```
4. Depuis `ansible/`, avec le `$D` de l'étape 2 :
   ```bash
   ansible-playbook pi.yml $D -e drill_newt=true -e immich_domain=photos.sylvain.cloud --tags newt,immich
   ```
5. Vérifier : `docker logs newt` dit « Tunnel connection to server established », puis
   la cible passe à `healthy` (une minute) ; ouvrir le site depuis un téléphone en 4G.

**Rien n'est sauvegardé depuis la copie** (Borg y est en lecture seule) : dire au foyer de
ne rien effacer des téléphones. Le serveur coûte environ 180 € par mois : c'est un
dépannage, le temps d'un Pi neuf. Le jour de la bascule, arrêter Newt sur la copie avant
de l'allumer sur le Pi, laisser les téléphones renvoyer leurs photos récentes, puis détruire.

Essayé le 25/12/2026 avec un Immich vide, un tunnel et une adresse d'essai créés pour
l'occasion : tunnel monté en 17 s ; sans compte, renvoi vers la page de connexion ; avec
un jeton d'appli, une photo envoyée, son aperçu et l'original relus à l'identique. **Pas
essayé** : la reprise du vrai site `pi`, ni la connexion Pocket ID depuis la copie.

## À vérifier sur place

**Sur le Pi actuel**, tant qu'il marche :

- Nom d'hôte : `reese` ([docs/conventions/ansible.md](../conventions/ansible.md)
  le dit aussi) ; passer à `pi` reste à choisir, puis vérifier le nom du bail
  dans la Bbox (`pi.lan` est servi par la Bbox, pas par Blocky).
- Système (Debian 13), EEPROM (aucun `BOOT_ORDER`, seul `POWER_OFF_ON_HALT=0` :
  `vcgencmd bootloader_config` donne aussi `BOOT_UART=0` et `WAKE_ON_GPIO=1`),
  disque (SSD USB de 931,5 Go) : à relire après un changement de disque ou de
  version.

**Interface de la Bbox** :

- Le bail réservé `192.168.1.96` : la MAC qu'il vise, à changer pour un Pi
  neuf ([bbox-remplacee.md](bbox-remplacee.md)).
- DNS annoncés par le DHCP : ceux de la Bbox (`192.168.1.200` puis `192.168.1.96` seulement si la bascule vers Blocky a été faite).

**Beszel et Uptime Kuma** : page S.M.A.R.T. du Pi non vide, moniteur
« S.M.A.R.T. Raspberry Pi » vert ; sinon le pont USB ne remonte rien et le
contrôle trimestriel à la main est le seul
([sante-des-disques.md](sante-des-disques.md)).
