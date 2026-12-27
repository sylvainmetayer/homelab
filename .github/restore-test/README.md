# Test de restauration des dépôts borg

`.github/workflows/restore-test.yaml` (le 1er et le 15 du mois à 10:00 UTC,
ou à la main) restaure la dernière archive de chaque dépôt de `apps.json` sur
un runner GitHub, loin des hôtes qui la produisent (issue #444). Pour chaque
dépôt (`.github/scripts/restore_test.py`) :

- la dernière archive doit dater de moins de 28 h (une nuit manquée
  suffit) : une sauvegarde qui ne tourne plus (un dump qui échoue chaque
  nuit, comme celui de Nextcloud en octobre 2026) laisse une vieille archive
  qui, elle, se restaure ;
- l'archive doit contenir un dump ou une copie SQLite de chaque type listé
  dans `databases` (`apps.json`), et d'aucun autre : un type dont plus aucun
  dump ni copie ne s'écrit fait échouer l'app au lieu de passer sur les seuls
  fichiers. Ce contrôle est par type ; chaque base nommée dans
  `expected_tables` doit en plus être présente : une seconde base listée là
  qui disparaît fait échouer l'app ;
- un échantillon de 20 fichiers (≤ 5 Mio) est extrait : borg vérifie chaque
  bloc qu'il déchiffre. Sans les attributs étendus (`--noxattrs`) : UGOS pose
  `ug.archive_bit` sur les fichiers du NAS, qu'un Linux ordinaire refuse, et
  borg sortirait en 1 sur une archive saine ;
- les dumps PostgreSQL (`pg_restore`) et MariaDB (`mariadb`) sont rejoués
  dans un conteneur jetable de l'image de la base du rôle (lue dans son
  `compose.yaml`) ;
- les copies SQLite (`/var/lib/borgmatic-sqlite/<dépôt>/`) passent
  `PRAGMA integrity_check` ;
- le contenu de chaque base est lu : les tables de `expected_tables` doivent
  exister et avoir au moins une ligne, et une base sans liste doit avoir au
  moins une table non vide (sauf `allow_empty_databases`, voir plus bas). Un
  dump d'un schéma sans données échoue. Une base que l'app a recréée vide
  garde des lignes dans ses tables de migrations : seules ses
  `expected_tables` peuvent la repérer, si elles ne se remplissent pas seules
  au démarrage.

- si l'entrée a un `start` (HealthLog, Papra, Pocket ID), l'appli de l'archive
  démarre sur la base restaurée et sa sonde doit répondre (voir `start` plus
  bas). Le démarrage de Nextcloud n'est pas fait, voir
  « Pourquoi pas Nextcloud ».

Les journaux d'un dépôt public sont publics : les commandes qui portent des
chemins de l'archive (`borg list`, `borg extract`) ou des lignes d'un dump
(`pg_restore`, `mariadb`) n'y montrent pas leurs arguments, les requêtes sur le
contenu non plus, et aucune commande n'y montre sa sortie d'erreur (seule exception : la dernière ligne de
`borg list --json`, le message de borg quand le dépôt ne s'ouvre pas). Cette
ligne et les commandes borg affichées passent par `redact()` : URL `ssh://`,
`compte@hôte`, hôte de la Storage Box et chemins (absolus, entre guillemets ou
à plusieurs segments) sont masqués, le message de borg et le nom de
l'exception restent. Ni
journaux des conteneurs de base, ni détail d'`integrity_check`, ni traceback
Python (seulement le type de l'exception). Pour le détail d'un échec, rejouer
la commande depuis un poste.

Les sauvegardes vzdump de Proxmox (VM docker, LXC newt), qui ne passent pas
par Borg, ont leur propre test sur l'hôte même, le 2 et le 16 du mois
(rôle `vzdump_restore_test`, `ansible/pve.yml`) : voir
`docs/runbooks/test-restauration-vm.md`.

Rien d'autre n'est téléchargé : immich ne coûte que la liste de l'archive,
le dump de sa base et l'échantillon.

Le dernier job pousse le résultat global sur le moniteur Uptime Kuma
« Restore test » (`tofu/pangolin_config/restore_test_monitor.tf`, 20 jours :
le provider plafonne un push à 24). Le détail par app est dans le run. Un run
manuel limité à quelques apps ne pousse rien.

## Accès et secrets

Environnement GitHub `restore-test`, lisible depuis `main` seulement
(`tofu/github/environments.tf`), distinct de `production` pour que
ce workflow ne puisse lire ni la clé age ni la clé de déploiement :

- `RESTORE_TEST_SSH_KEY`, `RESTORE_TEST_STORAGE_BOX` : sous-compte Storage
  Box `restore-test` (`tofu/pangolin/storage_box.tf`), **en lecture seule**,
  dossier racine `backup/` : il lit les dépôts `backup/<hôte>/<dépôt>` de
  tous les hôtes et ne peut rien effacer. borg 1.x pose un verrou même pour
  lire, d'où `--bypass-lock`. Sa clé publique est déposée dans
  `backup/.ssh/authorized_keys` par `ansible/backup.yaml`. La clé d'hôte de
  la Storage Box est celle des hôtes (`backup_storage_box_host_key`,
  `ansible/group_vars/all/variables.yml`) ;
- `RESTORE_TEST_BORG_PASSPHRASE` : `backup_passphrase`, commune à tous les
  dépôts, et rien d'autre : la graine des secrets d'appli (`app_secrets_master`,
  ADR 0034) n'y va pas, `restore_test.py` ne dérive aucun secret ;
- `RESTORE_TEST_PUSH_URL` : le moniteur.

## `apps.json`

Clé : celle du moniteur de sauvegarde (entrée de `local.websites`, ou
`pangolin`, ou `jellyfin` et `media` sur le NAS) ; `tofu test` de `pangolin_config` échoue si une app sauvegardée
manque ou si une app retirée y reste. Ce test ne voit que les sauvegardes qui
ont un moniteur : `check_restore_coverage.py` (job Lint) part de ce que les rôles
sauvegardent (`borgmatic_app_name`, une par instance de `flip_planning`) et échoue
sur un dépôt ni dans ce fichier ni dans son `EXCLUDED`, qui porte la raison écrite
de chaque exclusion, sur une entrée qu'aucun rôle ne sauvegarde et sur une
exclusion périmée. Exclus aujourd'hui : `mediamanager` (à l'essai), `ugos_config`
(fichiers texte d'UGOS, rôle `nas`). Une sauvegarde
dont l'interrupteur `<x>_backup_enabled` vaut `false` n'est pas exigée (`kdrive`) ;
passée à `true`, elle le redevient.

- `host` : hôte de `backup_storage_box_hosts`, dossier `backup/<host>` ;
- `repo` : dossier du dépôt sous celui de l'hôte, et `borgmatic_app_name`
  (dossier de staging SQLite) ;
- `role` : rôle Ansible dont le `compose.yaml` donne l'image de la base ; un rôle
  qui tient plusieurs dépôts (`jellyfin` : `jellyfin` et `media`) a une entrée par dépôt ;
- `databases` (obligatoire, liste parmi `postgresql`, `mysql`, `sqlite`) :
  ce que l'archive doit contenir, ni plus ni moins, d'après la configuration
  borgmatic du rôle (`borgmatic_app_postgresql_databases`,
  `_mysql_databases`, `_sqlite_databases`) ; `[]` pour une app sans base.
  `test_restore_test_databases.py` (job Lint) vérifie l'accord avec les
  tâches du rôle ;
- `expected_tables` (obligatoire si `databases` n'est pas vide) : `{ base :
  [tables] }`, ce qui doit exister et avoir au moins une ligne. La base est le
  nom du dump, ou le nom du fichier SQLite d'origine (`db.sqlite`, celui de
  chaque copie d'un glob). Une table hors du schéma `public` s'écrit
  `schéma.table`. Y mettre ce qu'une instance en service remplit forcément,
  jamais une table qui peut se vider seule. Choisies dans le schéma amont de la
  version épinglée, sans lire les vraies archives : à revoir si une montée de
  version renomme une table, l'app échoue alors avec « table attendue absente ». `test_restore_test_content.py`
  (job Lint) vérifie la forme et l'exige sur chaque app qui a une base ;
- `expected_path` (facultatif, chemin tel que borg l'archive, sans `/` initial :
  `opt/apps/immich/library`) : l'archive doit contenir au moins un fichier
  dessous. Avec `source_directories_must_exist: true` (gabarit borgmatic) une
  source absente fait échouer la sauvegarde ; ce contrôle attrape l'archive qui
  n'a plus les données alors que le dump et `compose.yaml` passent. Posé là où
  le dossier de données porte des fichiers autres que la base SQLite (dont la
  copie vivante est exclue) ;
- `dump_file` (facultatif, `{path, name, image_role}`) : un dump `pg_dump -Fc`
  que l'app écrit elle-même dans son dossier de données avant borg (hook
  `before`, OpenPost), donc archivé comme simple fichier et non vu par
  `postgresql_databases`. `path` : chemin dans l'archive ; `name` : nom de la
  base (clé d'`expected_tables`) ; `image_role` : rôle dont le `compose.yaml`
  donne l'image PostgreSQL (celle de `mediamanager`, suivie par Renovate :
  OpenPost embarque un PostgreSQL 17). Le fichier est rejoué par `pg_restore`
  dans un conteneur jetable, comme un dump borgmatic, et `expected_tables` est
  exigé comme pour une base ;
- `allow_empty_databases` (facultatif, liste de bases, mêmes noms) : une base
  listée peut n'avoir aucune table ou aucune ligne sans faire échouer l'app ;
  ses `expected_tables` éventuelles restent exigées, et les autres bases de
  l'app restent tenues d'avoir du contenu. Réservé à une base que rien n'oblige
  à remplir : file d'attente vidée après traitement (`queue.db` de Karakeep,
  `tasks.sqlite` de Papra), journal (`auxiliary.db` de Beszel) ; jamais pour
  faire taire une vraie app ;
- `paused` (facultatif, booléen) : app en pause
  (`docs/runbooks/app-en-pause.md`), arrêtée exprès et sans sauvegarde. Le run
  complet la saute ; un run manuel qui la nomme restaure sa dernière archive
  sans en exiger l'âge. Le `tofu test` de `pangolin_config` exige `paused`
  exactement sur les apps dont le moniteur de sauvegarde est en pause.

- `start` (facultatif, `{dir, service, probe, env, sqlite}`) : démarre
  l'appli de l'archive sur la base PostgreSQL rejouée (un seul dump) ou sur
  des copies de ses bases SQLite. `dir` :
  dossier de l'appli dans l'archive (`opt/apps/healthlog`), dont le script
  extrait `compose.yaml` (l'image exacte du service `service`, digest compris)
  et `.env` (clés de chiffrement comprises, celles de la sauvegarde et non une
  graine : le test ne dérive aucun secret). `probe` : commande lancée dans le
  conteneur, qui doit sortir en 0 en moins de 300 s. `env` : réglages qui
  remplacent ceux du `.env`, `{db}` et `{name}` étant l'hôte et le nom de la
  base rejouée. `sqlite` (exigé si l'app n'a que des bases SQLite) : pour
  chaque dossier du conteneur, les bases à y poser, sous leur nom d'origine ;
  `[]` donne un dossier vide où l'appli peut écrire. L'appli travaille sur une
  seconde copie, avec le compte du runner. Ajouter une appli : un `start` dans
  son entrée, sans code, si son image contient de quoi se sonder (pas Ardoise,
  distroless). Garanties, toutes tenues par le script et non par `env` :
  - l'appli et la base sont sur un réseau Docker `--internal`, sans sortie :
    aucun envoi, aucune synchronisation, aucun push, même si un réglage oublié
    en demandait ;
  - rien de la sortie de l'appli n'est affiché (données et secrets) : le
    journal ne porte que la ligne de commande, publique, et le verdict ;
  - HealthLog : `HEALTHLOG_PROCESS_TYPE=web` (aucun worker, donc aucune
    synchronisation Withings, dont les jetons de la base ne servent jamais
    depuis une copie), SMTP et OIDC vidés ; Papra : SMTP et OIDC vidés ;
    Pocket ID : SMTP vidé.

  `docker run --env-file` garde les guillemets d'une valeur, que compose
  retire : toute variable entre guillemets dans le `.env` d'un rôle doit être
  redonnée dans `env` (vérifié par `test_restore_test_content.py`).

  Ce que prouve la sonde HealthLog (`/api/health`) : au démarrage l'appli
  rouvre une valeur scellée dans `encryption_key_canaries` avec la clé du
  `.env` de l'archive ; clé perdue ou autre, elle répond 503
  `encryption_key_mismatch` et le test échoue au bout de 300 s. D'où la
  table dans `expected_tables` : sans ligne de contrôle, l'appli en écrirait
  une neuve et la sonde passerait sans rien prouver. Elle prouve aussi que
  l'appli, à l'image de l'archive, lit le schéma du dump (migrations à jour).
  Elle ne lit ni mesure ni jeton Withings.
  Coût : ~25 s mesurées sur un poste avec l'image déjà là ; sur un runner, le
  téléchargement d'une image de 1,6 Go (estimé 1 à 2 min, non mesuré) s'y ajoute
  pour HealthLog seule.

  Pocket ID chiffre ses clés de signature avec `ENCRYPTION_KEY` : essayé le
  27/12/2026 en local sur une base neuve, il démarre avec sa clé et s'arrête
  avec une autre. Papra (`/api/health`) prouve seulement que l'appli à l'image
  de l'archive ouvre sa base et que ses migrations passent ; les documents ne
  sont pas montés.

### Pourquoi pas Nextcloud

Le démarrer demanderait de la logique propre à Nextcloud, hors d'un champ
d'`apps.json` : surcharge de `config.php` (hôte et compte de la base, Redis),
conteneur Redis, `occ` pour lire quelque chose, dossier `data` (monté vide
puisque son extraction coûterait des dizaines de Gio), et le script d'init de
l'image qui peut lancer une mise à jour. Pour ce que ça apporterait en plus du dump rejoué et des tables lues, c'est
trop : à ne pas faire. Reste non couvert : un `config.php` perdu ou illisible
(`secret`, `passwordsalt`), que le test ne regarde pas ; un contrôle de présence
du dossier `config` coûterait un second `expected_path`, à ajouter si Nextcloud
y pose un jour problème.

## Lancer à la main

Actions → « Restore test » → Run workflow ; `apps` restreint à une liste
(`betisier,rss`), vide pour tout tester et mettre à jour le moniteur.
