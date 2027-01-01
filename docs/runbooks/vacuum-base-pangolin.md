# Compacter la base SQLite de Pangolin (VACUUM)

Procédure, pas un incident. La base `/opt/pangolin/config/db/db.sqlite` ne
rétrécit jamais seule (`auto_vacuum = 0`) : après une baisse de la rétention des
journaux (`tofu/pangolin_config/org.tf`), les lignes effacées laissent des pages
libres que SQLite réutilise, sans rendre la place au disque. Un `VACUUM` réécrit
le fichier sans elles.

Compter près de deux minutes de coupure : Pangolin arrêté 1 min 15 pour une base
de 0,9 Go le 18/11/2026, 24 s pour 795 Mio le 01/01/2027 (423 Mio après), puis
`healthy` une vingtaine de secondes après son démarrage.

Après une baisse de la rétention, attendre que la purge soit passée : Pangolin
l'exécute toutes les trois heures, à compter de son démarrage.

## Faut-il le faire

Rien ne presse tant que le disque de la VM a de la place : sans `VACUUM`, la
base cesse seulement de grossir. Mesurer d'abord, en lecture seule, Pangolin en
marche :

```bash
sudo python3 -c "import sqlite3; c=sqlite3.connect('file:/opt/pangolin/config/db/db.sqlite?mode=ro', uri=True); print({p: c.execute('pragma '+p).fetchone()[0] for p in ('page_size','page_count','freelist_count')})"
```

`freelist_count × page_size` est la place qu'un `VACUUM` rendrait. En dessous de quelques
dizaines de Mo, ne rien faire.

Ne pas comparer deux tailles lues dans deux unités (Mo décimaux, Mio).

## Ce que ça coupe

Pangolin arrêté, Traefik et Gerbil restent en marche, mais badger ne peut plus
vérifier les sessions : toutes les applis derrière le mur SSO répondent en
erreur le temps de l'arrêt. Les tunnels Newt se reconnectent seuls au redémarrage. À faire entre
08:00 et 19:00, sans déploiement de la CI en cours (un déploiement du rôle
`pangolin` relance le même compose) : `gh run list --workflow "Deploy changed
docker app" --status in_progress` doit être vide. Les moniteurs Uptime Kuma des
applis publiques peuvent alerter pendant la coupure.

Compter en libre sur le disque trois fois la taille de la base : la copie
d'avant, le fichier temporaire du `VACUUM` et le `-wal` qu'il remplit
(`df -h /opt/pangolin`).

## Procédure

Enregistrer le script dans un fichier et le lancer en root sur la VM Pangolin
(`bash vacuum-pangolin.sh`) ; ne pas le coller dans un shell ouvert, que
`set -e` et `exit` fermeraient. Le `trap` redémarre Pangolin quoi qu'il arrive.

```bash
#!/usr/bin/env bash
set -euo pipefail
cd /opt/pangolin
DB=config/db/db.sqlite
COPIE=config/db/backups/db_$(date +%F_%H-%M-%S)_avant-vacuum.sqlite

mkdir -p config/db/backups
trap 'docker compose start pangolin' EXIT
docker compose stop pangolin

# Ouvrir la base replie le -wal resté après l'arrêt : la copie est alors complète.
sqlite3 "$DB" 'PRAGMA wal_checkpoint(TRUNCATE);'
cp -p "$DB" "$COPIE"
[ "$(sqlite3 "$DB" 'PRAGMA integrity_check;')" = ok ] || { echo "intégrité KO avant VACUUM, rien fait" >&2; exit 1; }

sqlite3 "$DB" 'VACUUM;'
if [ "$(sqlite3 "$DB" 'PRAGMA integrity_check;')" != ok ]; then
  echo "intégrité KO après VACUUM : copie remise" >&2
  rm -f "$DB-wal" "$DB-shm"
  cp -p "$COPIE" "$DB"
  exit 1
fi
sqlite3 "$DB" 'PRAGMA journal_mode; PRAGMA freelist_count;'   # wal, 0
ls -l "$DB" "$COPIE"
```

Depuis le poste, le même script passe par Ansible :
`ansible pangolin -m script --become -a vacuum-pangolin.sh` depuis `ansible/`.

## Vérifier

- `docker compose ps` dans `/opt/pangolin` : `pangolin` revient `healthy` en
  moins d'une minute.
- `https://hall.sylvain.cloud` répond 200, une appli derrière le mur 401 sans
  session.
- Le mode du journal est toujours `wal` (`VACUUM` le garde) : la sauvegarde
  borgmatic en dépend ([README de borgmatic](../../ansible/roles/borgmatic/README.md)).

## Retour arrière

La copie d'avant reste dans `config/db/backups/`, purgée au bout de 30 jours
par `tmpfiles` comme les copies de migration
([README du rôle](../../ansible/roles/pangolin/README.md)). Pour la remettre :
`docker compose stop pangolin`, effacer `db.sqlite-wal` et `db.sqlite-shm`,
recopier la copie sur `db.sqlite`, vérifier `PRAGMA integrity_check;` (`ok`) et
`PRAGMA journal_mode;` (`wal`), `docker compose start pangolin`. Tout ce que
Pangolin a écrit depuis le `VACUUM` est perdu.
