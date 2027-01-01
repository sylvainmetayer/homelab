# immich

Immich sur le Raspberry Pi (`pi.yml`), avec des outils qui s'en servent :
Immich Power Tools et Immich Selfie Timelapse (`docs/apps.md`).
Son machine learning tourne d'abord sur le NAS (rôle `immich_ml`, OpenVINO) ; le conteneur
`immich-machine-learning` d'ici reste en secours, et une montée d'Immich se déploie aussi
là-bas à la main (`ansible/roles/immich_ml/README.md`).

## Immich Power Tools (`power-tools.sylvain.cloud`)

[immich-power-tools](https://github.com/immich-power-tools/immich-power-tools)
(AGPL-3.0, Next.js, image `ghcr.io/immich-power-tools/immich-power-tools:0.25.0`
épinglée par digest, arm64 compris ; la 0.25.0 date du 2026-10-05, Immich 3
exigé depuis la 0.22). Gestion en masse : personnes (fusion, suggestions),
lieux manquants, décalage de dates, albums potentiels, analyses, recherche.

**Connexion par Immich, sans clé d'API** (depuis le 2026-11-06). Avec
`IMMICH_API_KEY`, tout visiteur sans cookie était traité comme le propriétaire
de la clé (`getCurrentUser`, `user.utils.ts`) et `/api/immich-proxy/*`
relayait n'importe quel appel à l'API avec elle. La clé est retirée : le bouton
« Se connecter avec Pocket ID » (`OAUTH_ENABLED`) passe par l'OAuth d'Immich
(`/api/oauth/authorize`, appelé côté serveur sur `EXTERNAL_IMMICH_URL`, joint
depuis le Pi par l'IP de la maison), le rappel
`https://power-tools.sylvain.cloud/api/auth/oauth/callback` est déclaré sur le
client `immich` de Pocket ID, et le cookie de session porte le jeton Immich de
la personne. Sans cookie, les routes protégées échouent fermées. Les requêtes
directes à la base d'Immich (rôle `power_tools`, lecture seule) filtrent sur
l'utilisateur connecté, sauf `albums/[id]/public-info` (sans authentification)
et `albums/[id]/assets` (sans contrôle d'appartenance) : qui connaît l'UUID
d'un album en lit les métadonnées, pas les photos (elles passent par le proxy,
donc par les droits Immich). Lu dans le code de la 0.25.0, non essayé.

**Accès** : rôle Pangolin `immich-power-tools`, donné par le groupe Pocket ID
du même nom (le foyer). Le jeton d'accès du healthcheck (`websites.tf`)
franchit le SSO mais ne donne plus aucun droit sur la photothèque : sans
session Immich, l'appli n'agit pas.

**Recherche « Find » par la passerelle IA** (depuis le 2026-11-09). Power Tools
n'appelle l'IA qu'au format OpenAI (`AI_BASE_URL`, `AI_API_KEY`, `AI_MODEL`,
`src/helpers/ai.helper.ts`, sortie structurée par `response_format`) et
seulement pour analyser la requête : les photos restent chez Immich (Smart
Search). Il passe par la passerelle de Pangolin (`https://ia.sylvain.cloud/v1`,
`tofu/pangolin_config/ai_gateway.tf`), qui sert le point compatible OpenAI
d'Anthropic (capacité `openai_chat`) : Haiku 5.5, clé virtuelle
`immich_power_tools` à 5 $/mois (conso visible par clé dans Pangolin). La clé
est lue par `pi.yml` dans le state (`terraform_outputs.ai_gateway_keys`) ;
absente, les trois variables ne sont pas rendues et Find tourne sans IA. Essai
du 09/11 par curl : JSON structuré correct.

**Accès direct à la base d'Immich.** L'appli se connecte à PostgreSQL
(`immich_postgres:5432`, réseau `db`, base `immich`) avec un rôle à elle,
`power_tools` (`immich_power_tools_db_username`), mot de passe dérivé de
`immich_db_password` (`immich_power_tools_db_password`, posé dans le
`compose.yaml`, `0600` ; pas de clé SOPS). Lu dans les sources (0.25.0, revu le
10/11 : `src/config/db.ts` n'est appelé qu'en `select` et en `db.execute` de
`SELECT`, les `insert`/`update`/`delete` visent tous `appDb`, le SQLite) :

- **lit** (`SELECT` par drizzle et SQL brut, pour les analyses, la carte
  thermique, les lieux manquants, les albums potentiels, les visages
  similaires) : assets, exif, personnes et visages, albums ;
- **n'écrit pas** : aucun `INSERT`, `UPDATE`, `DELETE` ni DDL contre cette base
  dans le code (recherche de `db.insert|update|delete` et de SQL d'écriture :
  rien) ; toutes les modifications de la photothèque passent par l'API d'Immich
  avec la clé ;
- **écrit** seulement dans son propre SQLite (`/app/data`, workflows, imports,
  réglages), jamais dans la base d'Immich.

Le rôle (tâche « Give Power Tools a read-only PostgreSQL role », `docker exec
psql` dans `immich_postgres` une fois healthy, SQL par stdin) a `SELECT` sur
les tables du schéma `public`, celles des migrations futures comprises
(`ALTER DEFAULT PRIVILEGES`), et ses transactions sont en lecture seule
(`default_transaction_read_only`) : une écriture échoue deux fois. Il lit
encore toute la base d'Immich, hachages des mots de passe et des clés d'API,
sessions et liens de partage compris : une compromission de l'appli les
expose, sans pouvoir les modifier. Le mot de passe est reposé à chaque
déploiement : une rotation de `immich_db_password` le suit. SQL essayé le
10/11 contre un `postgres:14` local (création une seule fois, tables futures
lisibles, `INSERT` refusé) ; non essayé contre la base du Pi avant le
déploiement. Base absente ou pas healthy (Molecule, premier déploiement) : la
tâche est sautée et un message le dit, relancer `pi.yml --tags immich`. Le dump
d'Immich porte les droits du rôle : `pg_restore` s'arrête si le rôle manque,
une restauration le crée d'abord ([pi-mort.md](../../../docs/runbooks/pi-mort.md),
étape 6).

Pas de `JWT_SECRET` : sans lui, les liens de partage publics de l'appli
(`/api/share-link/*`, qui se passent de session) ne peuvent pas être générés.
Aucune clé Google Maps : la carte thermique ne sert pas. Pour Power Tools, les `AI_*` ne sont posées
que pour la recherche « Find » (plus haut) : pas de clé, pas de fournisseur d'IA.

Durcissement : l'utilisateur `nextjs` (uid 1001, `USER` de l'image),
`read_only`, `cap_drop: ALL`, `no-new-privileges`, `tmpfs` sur `/tmp` et
`/app/data` (SQLite de l'appli : workflows, imports et réglages se perdent à un
redémarrage, rien n'est sauvegardé ; `mode=1777` plutôt que `uid=1001`, que
podman refuse). Essayé en local (podman, mêmes options) : démarre
(« Ready in 283ms »), `GET /api/health` répond `{"status":"healthy"}` (sans
appel à la base), `/` répond 200 ; **non essayé** : une session contre un vrai
Immich et sa base. `mem_limit` :
512m (~93 Mio mesurés au repos), à remesurer sur le Pi (`mem_report`).
Pas de volume, pas de port publié, pas de sauvegarde.

## Recherche par phrase (`photos.sylvain.cloud/phrase/index.html`)

Une petite page (`files/phrase/`) qui découpe « Zoé à la plage en août 2023 » en
personne, ville, dates, sujet et texte lu sur la photo (entre guillemets), puis
ouvre la recherche d'Immich déjà remplie.
Le découpage est fait par des règles, sans IA, dans le navigateur.

- **Servie par Immich** : le dossier est monté en lecture seule sous
  `/build/www/phrase`. Même adresse, donc même session, même mur SSO et même
  politique de sécurité de contenu que le reste : pas de clé d'API, et ni script
  ni style en ligne dans la page (Immich les bloque).
- **Après une montée d'Immich** : la page lit `/api/people`,
  `/api/search/suggestions?type=city` et ouvre `/search?query=<JSON>`. Si l'un
  des trois change, elle affiche une erreur ou des résultats trop larges. Si Immich
  déplace `/build/www`, l'adresse ouvre l'accueil d'Immich à la place de la page.
  Rien ne le signale : l'ouvrir une fois après la montée. Immich n'en dépend pas.
- **Depuis la barre d'adresse de Firefox** : un marque-page vers
  `…/phrase/index.html#%s` avec un mot-clé.
- **Test** : `node ansible/molecule/immich/phrase.test.js` (joué par le job Ansible lint).

## Gazette

`gazette.sylvain.cloud` : choisir des photos d'Immich, écrire leur texte, et les
partager depuis le téléphone vers l'appli Famileo. Projet à part, dépôt privé
`sylvainmetayer/gazette`, dont l'image est publique (elle ne contient ni clé ni
donnée) et suivie par son étiquette `main`, épinglée par son digest (Renovate le monte). Aucun appel à Famileo : ses conditions
réservent l'envoi à son site et à son appli.

- **Clé** : SOPS `immich_gazette_photos_key`, une clé d'API du compte Immich de
  Sylvain limitée à `asset.read`, `asset.view`, `asset.download`, `person.read`,
  `album.read`, `album.create` et `albumAsset.create`. Absente, le conteneur n'est
  pas rendu.
- **Voyages** : clé SOPS `gazette_trek_key`, clé d'API de TREK (portées `trips`,
  `places`, `accommodations`) ; absente, pas d'onglet. Pangolin demande en plus
  son jeton d'accès (`gazette_trek_access_token`, `website_gazette.tf`) :
  appliquer `tofu/pangolin_config` avant de fusionner (la fusion déploie le Pi),
  sinon relancer `pi.yml --tags immich` après l'apply. Renouveler ce jeton :
  `tofu apply -replace=pangolin_resource_access_token.gazette_trek`, puis le
  même playbook.
- **Qui la voit** : SSO, rôle `gazette` créé sans membre (s'ajouter au groupe
  Pocket ID `gazette`, puis se reconnecter), et la page ne répond qu'aux noms de
  `GAZETTE_USERS` : le compte local de Pangolin, admin, reçoit un 403. Cet
  en-tête, seuls Newt et Immich pourraient l'écrire : Gazette n'a qu'eux sur son
  réseau (`newt-gazette`, ADR 0045). Sauf sur une copie jetable qui sert les
  photos après la mort du Pi (`-e drill_newt=true`) : `host_vars/pi` ne s'y
  applique pas, tout est sur `newt`. Une personne de plus : sa clé Immich, une
  entrée dans `GAZETTE_USERS`.
- **Rien n'est gardé ici** : les photos envoyées sont dans l'album Immich
  « Gazette : envoyées ».

## Montée en v4 et PostgreSQL 19 (2026-12-24)

[Guide amont](https://immich.app/blog/v4-migration). L'image
`postgres:19-vectorchord1.5.0-upgrade` migre le cluster 14 à son premier
démarrage : le nouveau est dans `postgres/19`, l'ancien (schéma d'Immich 3
compris) dans `postgres/14.bak`. Immich reconstruit ensuite ses index
vectoriels. Répété le 24/12 sur une copie de la base du Pi (2 Go) : migration
en 85 s, index en 80 s, pic de 0,8 Gio.

Migration faite sur le Pi le 24/12 (environ 4 min de coupure) ; l'image est
depuis celle sans `-upgrade`. `postgres/14.bak` se supprime à la main après
quelques jours sans souci : avec lui part le retour arrière.

**Retour arrière** (perd ce qui a été ajouté dans la base depuis la montée),
`dc@immich` arrêté : supprimer `postgres/19`, remettre le contenu de
`postgres/14.bak` dans `postgres/`, revenir aux images v3.4.3 et `postgres:14-…`
(Pi, NAS et `compose/immich/`) par un revert de #1988 **et** de #1987 : sans le
second, l'image `-upgrade` referait la migration.

Les modèles de machine learning passent à la révision `v2`
(`MACHINE_LEARNING_MODEL_REVISION`, défaut de la v4). Comparés le 24/12 sur
25 photos à ceux d'avant, sur l'iGPU du NAS : mêmes visages détectés,
similarité moyenne des vecteurs de 0,999 (recherche) et 0,998 (visages) ; rien
à recalculer.
