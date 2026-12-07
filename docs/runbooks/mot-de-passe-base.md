# Changer le mot de passe d'une base Postgres ou MariaDB

Procédure, pas un incident : le mot de passe d'une base a fuité, ou on veut le renouveler. Rare, donc documentée plutôt que scriptée.

## Le piège

Postgres (`POSTGRES_PASSWORD`) et MariaDB (`MYSQL_PASSWORD`, `MYSQL_ROOT_PASSWORD`) ne lisent leur variable d'environnement qu'à l'**initialisation** d'un datadir vide. Changer la valeur dans `secrets/ansible.sops.yaml` puis redéployer ne change rien en base : l'appli se connecte avec le nouveau mot de passe, la base attend l'ancien, l'appli tombe.

Le dump borgmatic de la nuit tombe avec elle :

- La configuration générée (`ansible/roles/borgmatic/templates/app.yaml.j2`) prend le mot de passe de l'entrée `password` de `borgmatic_app_postgresql_databases` / `borgmatic_app_mysql_databases`. Chaque rôle la remplit avec la **même variable** que son compose.
- Grâce à la clé `container:`, borgmatic lit l'IP du conteneur (`docker container inspect`) et passe `--host <cette IP>` au client lancé par `docker exec`. La connexion se fait en TCP, mot de passe vérifié (`scram-sha-256` pour Postgres), et non par la socket locale, où l'image officielle de Postgres fait confiance à tout le monde (`trust`).
- Un dump en échec fait échouer la configuration de l'appli : borgmatic pousse `fail` vers le moniteur `Backup <app>` (états `start`, `finish`, `fail` de `app.yaml.j2`), qui passe rouge et alerte aussitôt (Telegram et ntfy).

D'où l'ordre : **d'abord la base (`ALTER`), ensuite SOPS et le redéploiement**, coup sur coup. Entre les deux, les connexions déjà ouvertes par l'appli continuent de marcher (ni Postgres ni MariaDB ne coupent une session quand son mot de passe change), seules les nouvelles échouent.

```mermaid
flowchart LR
    A[1. ALTER en base] --> B[2. fichiers à la main, puis SOPS]
    B --> C[3. redéployer l'appli]
    C --> D[4. pousser SOPS et le bump du sous-module]
    D --> E[Vérifier : appli, dump borgmatic]
    E -->|échec| R[Retour arrière : ancien mot de passe, même chemin]
```

## D'où vient chaque mot de passe

Aucun autre rôle ne lance de Postgres ni de MariaDB. La démo Keycloak n'est pas sauvegardée (`flip_planning_backup_enabled: false` dans `flip.yml`) : pas de dump à vérifier pour elle.

| Appli (rôle) | Hôte, playbook, tag | Conteneur de la base | Utilisateur (appli et dump), base | Source du mot de passe |
|---|---|---|---|---|
| Immich (`immich`) | pi, `pi.yml`, `immich` | `immich_postgres` (`ghcr.io/immich-app/postgres:14-…`) | `postgres` (superutilisateur), `immich` | SOPS `immich_db_password` |
| Dawarich (`dawarich`) | docker, `docker.yml`, `dawarich` | `dawarich-db` (`postgis/postgis:17-3.5-alpine`) | `dawarich`, `dawarich` | **dérivé** : `sha256(app_secrets_seed ~ '-dawarich-db')` (`defaults/main.yml`) |
| HealthLog (`healthlog`) | docker, `docker.yml`, `healthlog` | `healthlog-db` (`postgres:19.0-alpine`) | `healthlog`, `healthlog` | **dérivé** : `sha256(app_secrets_seed ~ '-healthlog-db')` |
| Jellystat (`jellystat`) | docker, `docker.yml`, `jellystat` | `jellystat-db` (`postgres:19.0-alpine`) | `jellystat`, `jellystat` | **dérivé** : `sha256(app_secrets_seed ~ '-jellystat-db')` |
| MediaManager (`mediamanager`), **à l'essai** | NAS, `nas.yml` (à la main), `mediamanager` | `mediamanager-db` (`postgres:17.12`) | `mediamanager`, `mediamanager` | **dérivé** : `sha256(app_secrets_seed ~ '-mediamanager-db')` |
| Flip Planning, production (`flip_planning`) | flip, `flip.yml`, `flip_planning` | `flip-planning-db` (`postgres:19.0`) | `festival`, `festival` | SOPS `prod_planning_db_password` (`vars:` de l'entrée de `flip.yml`) |
| Flip Planning, Keycloak de production | flip, `flip.yml`, `flip_planning` | `flip-planning-keycloak-db` | `keycloak`, `keycloak` | SOPS `prod_planning_keycloak_db_password` |
| Betisier (`betisier`) | docker, `docker.yml`, `betisier` | `betisier_db` (`lscr.io/linuxserver/mariadb:11.8.10`) | `betisier` ; root a le même mot de passe | SOPS `betisier_db_password` |
| Monica (`monica_v4`) | docker, `docker.yml`, **`monica`** | `monica_v4_db` (linuxserver 11.8.10) | `monica` ; root a le même mot de passe | SOPS `monica_v4_db_password` |
| Nextcloud (`nextcloud`) | docker, `docker.yml`, `nextcloud` | `nextcloud_db` (`mariadb:12.3.3`, image officielle) | `nextcloud` ; root a le même mot de passe | SOPS `nextcloud_db_password` |
| BookStack (`wiki`) | docker, `docker.yml`, `wiki` | `bookstack_db` (linuxserver 11.8.10) | `bookstack` ; root a le même mot de passe | SOPS `wiki_db_password` (le défaut du rôle, `wiki`, n'est jamais utilisé) |

Autres lecteurs du mot de passe, à changer aussi :

- Immich : `.env` (`DB_PASSWORD`, templaté) ; le worker distant du poste, `compose/immich/.env` (à la main, hors dépôt) : Postgres n'est publié en 5432 sur le LAN que le temps du worker (`immich_remote_worker`, rôle `immich`).
- Dawarich : `.env` (`DATABASE_PASSWORD`, templaté).
- HealthLog : `.env` (`DATABASE_URL`, templaté) ; compose (`POSTGRES_PASSWORD`, lu à l'initdb seulement).
- Jellystat : `.env` (`POSTGRES_PASSWORD`, templaté) ; compose (`POSTGRES_PASSWORD`, lu à l'initdb seulement).
- MediaManager : `config/config.toml` (`[database] password`, templaté) ; compose (`POSTGRES_PASSWORD`, lu à l'initdb seulement). **Pas de dump** : borgmatic en conteneur sur le NAS ([README du rôle](../../ansible/roles/mediamanager/README.md)).
- Flip Planning production : `.env` (`DB_PASSWORD`, templaté).
- Keycloak de production : `compose.yaml` (`KC_DB_PASSWORD`, `POSTGRES_PASSWORD`, templaté).
- Betisier : `/opt/apps/betisier/config/config.inc.php` (`DBPASSWD`, à la main).
- Monica : `.env` (`DB_PASSWORD`, templaté).
- Nextcloud : `config.php` de Nextcloud (`dbpassword`) ; le conteneur `nextcloud` ne reçoit aucune variable de base.
- BookStack : `/opt/apps/wiki/config/www/.env` (`DB_PASSWORD`). Le `DB_PASS` du compose est ignoré : l'image actuelle ne lit que `DB_PASSWORD`, dans ce `.env`.

Sur les MariaDB, root et l'utilisateur de l'appli partagent la même clé SOPS (`MYSQL_ROOT_PASSWORD` et `MYSQL_PASSWORD` du compose) : on change les deux, sinon le SOPS ment sur root. Les comptes root diffèrent selon l'image :

- **image officielle** (`mariadb:*`, Nextcloud) : `root@localhost` et `root@%` ont le mot de passe. On se connecte en root avec `MYSQL_ROOT_PASSWORD`, lu dans l'environnement du conteneur.
- **linuxserver** (`lscr.io/linuxserver/mariadb`, Betisier, Monica, BookStack) : seul `root@%` a un mot de passe. `root@localhost` (socket du conteneur) n'en a **pas**, l'image le crée ainsi (`/etc/s6-overlay/s6-rc.d/init-mariadb-initdb/run`). On s'y connecte sans mot de passe et on ne touche pas à ce compte.

## Avant de commencer

1. Pas pendant la sauvegarde de la nuit : `borgmatic.timer` part à 01:00 et `borgmatic.service` enchaîne ensuite les configurations de l'hôte une à une, parfois longtemps. Un dump lancé entre l'`ALTER` et le redéploiement échouerait. Sur l'hôte, `systemctl is-active borgmatic.service` doit répondre `inactive`.
2. Ne pas merger, pendant l'opération, de PR qui touche le rôle de l'appli : `deploy-docker-app` redéploierait depuis `main`, donc avec l'ancien mot de passe.
3. Une appli en pause n'a pas sa base démarrée : ne pas tourner son mot de passe pendant la pause. Le faire après la reprise ([app-en-pause.md](app-en-pause.md)), appli de nouveau en marche.

Tout se lance **depuis `ansible/`**, mise actif. Le nouveau mot de passe naît sur le poste, dans un dossier `0700` sur tmpfs, et n'apparaît jamais sur une ligne de commande (ni `ps`, ni historique du shell, ni `ansible/run.log`). Il est hexadécimal : rien à échapper en SQL, en YAML ou dans un fichier PHP.

```bash
cd ansible
appli=monica_v4                 # rôle, cf. tableau
cle=monica_v4_db_password       # clé SOPS, cf. tableau
umask 077
r=/dev/shm/rotation-$appli; mkdir -p "$r"
sops decrypt --extract "[\"$cle\"]" ../secrets/ansible.sops.yaml > "$r/ancien"   # pour le retour arrière
# Dawarich n'a pas de clé SOPS (mot de passe dérivé, cf. tableau) : la ligne
# ci-dessus échoue, l'ancien se recalcule comme le fait le rôle (tant que
# `app_secrets_master` n'existe pas, la graine est `backup_passphrase`).
# printf '%s-dawarich-db' "$(sops decrypt --extract '["backup_passphrase"]' ../secrets/ansible.sops.yaml)" | sha256sum | cut -d' ' -f1 > "$r/ancien"
test -s "$r/ancien" || echo "ancien vide : pas de retour arrière possible, s'arrêter"
openssl rand -hex 24 > "$r/nouveau"
```

Fonction pour passer une commande à l'hôte **avec l'entrée standard** (le SQL qui contient le mot de passe voyage par là). Elle reprend les tâches `mise run ssh*` : clé d'hôte vérifiée contre `ansible/known_hosts`, rebond par Pangolin pour flip.

```bash
ssh_hote() {  # ssh_hote <docker|pi|flip> '<commande distante>'
  # </dev/null : l'entrée standard (le SQL) est pour ssh, pas pour
  # l'inventaire ni les `tofu show` qu'il lance.
  local h ip; h=$(ansible-inventory --host "$1" </dev/null) || return 1
  ip=$(jq -er .ansible_host <<<"$h") || return 1
  eval "ssh -i ~/.ssh/keepassxc.pub -o UserKnownHostsFile=known_hosts -o StrictHostKeyChecking=yes $(jq -r '.ansible_ssh_common_args // ""' <<<"$h") sylvain@$ip \"\$2\""
}
```

## Réparation (la rotation)

### 1. Postgres : `ALTER ROLE` dans le conteneur

Immich, Dawarich, HealthLog, Jellystat, Flip Planning (chaque instance, et la base Keycloak de la démo Keycloak). Exemple Immich :

```bash
hote=pi ctr=immich_postgres user=postgres db=immich
printf 'ALTER ROLE "%s" PASSWORD '\''%s'\'';\n' "$user" "$(cat "$r/nouveau")" > "$r/alter.sql"
ssh_hote "$hote" "docker exec -i $ctr psql -U $user -d $db -v ON_ERROR_STOP=1" < "$r/alter.sql"
```

Réponse attendue : `ALTER ROLE`. `psql` passe par la socket du conteneur (`trust`) : aucun mot de passe à fournir pour entrer.

### 1 bis. MariaDB : `ALTER USER` dans le conteneur

Monica, Nextcloud, BookStack. Exemple Monica :

```bash
hote=docker ctr=monica_v4_db user=monica
# linuxserver (monica_v4, wiki) : root@localhost sans mot de passe
racine='exec mariadb -u root'
# image officielle (nextcloud) : mot de passe de root lu dans l'environnement
# racine='MYSQL_PWD="$MYSQL_ROOT_PASSWORD" exec mariadb -u root'

# Les comptes à changer : l'appli et root, là où ils ont un mot de passe.
echo "SELECT CONCAT(QUOTE(user), '@', QUOTE(host)) FROM mysql.user WHERE user IN ('$user', 'root') AND authentication_string <> '';" \
  | ssh_hote "$hote" "docker exec -i $ctr sh -c '$racine -N'" > "$r/comptes"
cat "$r/comptes"      # Monica : 'root'@'%' et 'monica'@'%' ; Nextcloud : root@localhost en plus
while read -r compte; do
  printf "ALTER USER %s IDENTIFIED BY '%s';\n" "$compte" "$(cat "$r/nouveau")"
done < "$r/comptes" > "$r/alter.sql"
ssh_hote "$hote" "docker exec -i $ctr sh -c '$racine'" < "$r/alter.sql"
```

Aucune sortie : réussi. `MYSQL_PWD` reste dans l'environnement du conteneur, jamais dans les arguments d'une commande.

**Betisier** ne passe pas par là : sa base n'a pas de volume nommé, le service `betisier-reset` (`docker compose down -v` puis `up`, chaque jour) la recrée depuis `dump.sql` avec le mot de passe du compose.

1. Faire les étapes 2 et 3 (SOPS, redéploiement).
2. Sur la VM, lancer la recréation : base neuve, nouveau mot de passe.
   ```bash
   systemctl --user start betisier-reset.service
   ```
3. Un simple redéploiement ne suffit pas : compose réutilise le volume anonyme (`/config`) du conteneur recréé, donc l'ancienne base.

### 2. Les autres lecteurs, puis SOPS

1. D'abord les fichiers écrits à la main (liste « Autres lecteurs » ci-dessus), sur l'hôte (`mise run ssh`), avec un éditeur (`sudo` si le fichier n'est pas à `sylvain`), en collant le contenu de `$r/nouveau` :
   - BookStack : `DB_PASSWORD=` de `/opt/apps/wiki/config/www/.env` ;
   - Betisier : `define('DBPASSWD', "…");` de `/opt/apps/betisier/config/config.inc.php` ;
   - Nextcloud : `'dbpassword' => '…',` du `config.php`, que trouve `sudo grep -rl "'dbpassword'" /opt/apps/nextcloud/config --include=config.php` (`www/nextcloud/config/config.php` chez linuxserver) ;
   - Immich : `DB_PASSWORD=` de `compose/immich/.env` sur le poste, si le worker distant sert encore, et `REDIS_PASSWORD=`, dérivé du mot de passe de la base (`immich_redis_password`) : le relire dans `/opt/apps/immich/.env` du Pi après le run du playbook.
2. Puis SOPS, sur le poste. `--value-stdin` attend une **chaîne JSON** (entre guillemets) : un mot de passe nu est refusé (« Value for --set is not valid JSON »), ce qui ne laisse rien à moitié écrit. `printf` est une commande interne du shell, la valeur ne passe dans aucun `ps` :
   ```bash
   printf '"%s"' "$(cat "$r/nouveau")" | sops set --value-stdin ../secrets/ansible.sops.yaml "[\"$cle\"]"
   git -C ../secrets diff --stat ansible.sops.yaml   # une seule clé change (plus les métadonnées sops)
   ```

**Dawarich, HealthLog, Jellystat** n'ont pas de clé SOPS : leur mot de passe est dérivé de la graine `app_secrets_seed` (`backup_passphrase` tant que la clé SOPS `app_secrets_master` n'existe pas), qu'on ne change pas pour ça.

1. Créer la clé SOPS avec la même commande. Elle prime sur le défaut du rôle (SOPS est dans la couche `include_vars`) :
   - Dawarich : `dawarich_db_password` ;
   - HealthLog : `healthlog_db_password` (sel `-healthlog-db`) ;
   - Jellystat : `jellystat_db_password` (sel `-jellystat-db`).
2. Ajouter une valeur factice du même nom à `ansible/molecule/_shared/vars/fake_secrets.yml`, comme pour toute nouvelle clé lue par un rôle.

### 3. Redéployer l'appli

```bash
ansible-playbook docker.yml --tags monica --check --diff   # puis sans --check
```

Playbook et tag : colonne « Hôte » du tableau (`pi.yml --tags immich`, `flip.yml --tags flip_planning`…). Le rôle réécrit compose et `.env` (`diff: false` : le `--diff` ne montre que « changed ») et la configuration borgmatic (`/etc/borgmatic.d/<appli>.yaml`). Son handler redémarre `dc@<appli>`, ce qui recrée les conteneurs dont l'environnement a changé.

### 4. Pousser le changement de SOPS

1. Commiter `ansible.sops.yaml` dans le sous-module `secrets/` et pousser sur le `main` de `homelab-secrets`.
2. Ouvrir une branche de `homelab` avec le bump du sous-module (`git add secrets`, et `fake_secrets.yml` pour Dawarich), PR, merge sans attendre : tant que `main` porte l'ancien mot de passe, le prochain déploiement CI de ce rôle le remettrait.
3. Effacer les fichiers de travail :
   ```bash
   rm -r "$r"
   ```

## Vérification

1. L'appli répond : son moniteur Uptime Kuma est vert, `docker ps` montre la base et l'appli `healthy` ou `Up`, et les journaux de l'appli (`docker logs --since 10m <conteneur de l'appli>`) n'ont pas d'`authentication failed` / `Access denied`.
2. Le dump passe, avec le vrai chemin de borgmatic (TCP vers l'IP du conteneur) : lancer une sauvegarde de cette appli seule, sur son hôte :
   ```bash
   sudo /root/.local/bin/borgmatic --config /etc/borgmatic.d/<appli>.yaml create --verbosity 1
   ```
   Elle crée une vraie archive et pousse vers `Backup <appli>`, c'est voulu. `--dry-run` ne prouverait rien : borgmatic n'y lance aucun dump. Le nom du fichier est celui de `borgmatic_app_name` (`immich`, `monica_v4`, `flip_planning`…), `ls /etc/borgmatic.d` au besoin.
3. Le test de restauration (le 1er et le 15, `.github/restore-test/`) n'est pas concerné : il rejoue le dump dans un conteneur jetable, et un dump ne contient pas le mot de passe de l'utilisateur (`pg_dump` d'une base, comme `mariadb-dump`, n'emporte pas les comptes).

## Retour arrière

Si l'appli ne repart pas et que la cause n'est pas évidente, remettre l'ancien mot de passe par le même chemin.

1. En base : refaire l'étape 1 (ou 1 bis) avec `$r/ancien` à la place de `$r/nouveau`.
   - Exception, Nextcloud **avant** le redéploiement : son `MYSQL_ROOT_PASSWORD` est encore l'ancien alors que root a déjà le nouveau. Entrer à la main, en collant `$r/nouveau` :
     ```bash
     docker exec -it -e MYSQL_HISTFILE=/dev/null nextcloud_db mariadb -u root -p
     ```
   - Betisier n'a rien à refaire en base : son `betisier-reset.service`, relancé après le redéploiement, la recrée avec le mot de passe remis.
2. SOPS : `git -C ../secrets checkout -- ansible.sops.yaml` si le changement n'est pas encore commité, sinon `git revert` du commit (dans `secrets/`, puis bump du sous-module). Remettre aussi à l'ancienne valeur les fichiers à la main de l'étape 2.
3. Redéployer (étape 3), vérifier (ci-dessus).

## Prévention

- Une base neuve d'appli Postgres garde le mot de passe hors de SOPS, tiré une fois et rangé à côté du cluster, comme le faisait le pilote `nginx_demo` (retiré le 2026-10-29 ; extraits dans [le README de `nas_storage`](../../ansible/roles/nas_storage/README.md)) : SOPS ne peut alors plus diverger de la base.
- Rien n'automatise la rotation (une tâche Ansible faisant l'`ALTER`) : pas justifié tant qu'aucune rotation n'est planifiée.

## Historique : comment la procédure a été testée

Le 2026-10-28, sur des conteneurs **jetables** du poste (podman), jamais sur les bases des hôtes, avec les images épinglées par les rôles (majeures comprises) : `postgres:18.6-alpine` et `postgres:14-alpine` (Immich est en 14), `mariadb:12.3.3` (officielle) et `lscr.io/linuxserver/mariadb:11.8.9`.

- Pour chaque image : base et utilisateur créés comme le font les composes, rotation avec les commandes ci-dessus (`ssh_hote` remplacé par un shell local).
- Ancien mot de passe refusé et nouveau accepté depuis un autre conteneur du même réseau (le chemin de l'appli).
- Dump à la façon de borgmatic (`docker exec`, `--host` = IP du conteneur) en échec avec l'ancien et réussi avec le nouveau, puis conteneurs et réseau supprimés.
- Testés aussi : le refus d'une valeur non JSON par `sops set --value-stdin` (sops 3.13.3, sur un fichier SOPS jetable), le `sed` de Nginx demo (retiré depuis), la fonction `ssh_hote` (arguments reçus par un faux `ssh`, `ProxyCommand` de flip compris).
- Non testés en conteneur : les fichiers des applis elles-mêmes (`config.php` de Nextcloud, `.env` de BookStack et Monica, `config.inc.php` de Betisier), lus dans leurs sources ou leurs images.
