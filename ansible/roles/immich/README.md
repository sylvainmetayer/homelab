# immich

Immich sur le Raspberry Pi (`pi.yml`), avec des outils qui s'en servent :
Immich Kiosk, Immich Power Tools et Immich Selfie Timelapse (`docs/apps.md`).
Son machine learning tourne d'abord sur le NAS (rôle `immich_ml`, OpenVINO) ; le conteneur
`immich-machine-learning` d'ici reste en secours, et une montée d'Immich se déploie aussi
là-bas à la main (`ansible/roles/immich_ml/README.md`).

## Immich Kiosk (`kiosk.sylvain.cloud`)

Cadre photo plein écran de [damongolding/immich-kiosk](https://github.com/damongolding/immich-kiosk),
image `ghcr.io/damongolding/immich-kiosk:0.48.1` (binaire Go, distroless,
utilisateur `nonroot`). Dans ce rôle et pas dans un rôle à part : il appelle `immich-server` par le réseau `immich` du projet
compose, et Immich reste sur le Pi ([ADR 0020](../../../docs/adr/0020-garder-le-raspberry-pi-pour-immich.md)).

**Rendu seulement si la clé SOPS `immich_kiosk_api_key` existe**
(`immich_kiosk_enabled`, dérivée). La clé
est dans le `compose.yaml` (`0600`, `diff: false`), en `KIOSK_IMMICH_API_KEY`.
Retirer la clé supprime le conteneur au déploiement suivant : le compose
change, le handler redémarre `dc@immich`, dont le `docker compose up
--remove-orphans` retire le service disparu (rôle `docker_service`). De même
pour Power Tools (`immich_power_tools_enabled: false`).

Clé : compte de Sylvain, Account Settings → API Keys, nom `immich-kiosk`,
**lecture seule**. Permissions (doc amont, « Installation »), sans les
boutons « j'aime » et « masquer » : `asset.read`, `asset.view`,
`asset.download`, `album.read`, `album.statistics`, `archive.read`,
`face.read`, `memory.read`, `person.read`, `person.statistics`,
`server.about`, `tag.read`, `user.read`. Ni `asset.update` ni aucune
permission `create`, `update` ou `delete` : à vérifier en créant la clé (les
noms exacts viennent de la doc amont, non essayés contre cet Immich). Rotation :
`docs/runbooks/rotation-des-secrets.md`.

Réglages : `KIOSK_BEHIND_PROXY=true`, `KIOSK_DISABLE_CONFIG_ENDPOINT=true`
(sinon `/config` rendrait la configuration, clé comprise). Pas de volume, pas de
port publié, pas de sauvegarde. Rôle Pangolin `immich-kiosk` sans membre
(administrateurs seulement), un test d'invariant de `pangolin_config` le garde
lié à cette seule ressource.

`mem_limit: 256m` est une valeur prudente, **à remesurer** sur le Pi.

**La TV de la maison.** Elle ne peut pas passer le SSO : l'adresse de la maison
l'évite (`immich_kiosk_home_ip`, `tofu/pangolin_config/website_immich_kiosk.tf`).
Tout appareil derrière cette adresse, Wi-Fi invité compris, voit donc le cadre
photo sans connexion. Hors de la maison, le SSO reste exigé. Si l'IP de la ligne
change, mettre à jour `home_ip` et appliquer `pangolin_config`.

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
