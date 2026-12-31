# openwebui

[Open WebUI](https://github.com/open-webui/open-webui) (0.14.3, variante
`-slim`) sur **https://openwebui.sylvain.cloud** :
interface de chat pour le foyer. VM docker, `dc@openwebui`, un seul conteneur
`openwebui` (réseau `newt`). Derrière le SSO de Pangolin (rôle `openwebui`,
groupe Pocket ID du même nom : le foyer), puis la connexion à l'appli par
Pocket ID.

## Modèles : la passerelle IA de Pangolin, rien d'autre

Pas d'Ollama (`ENABLE_OLLAMA_API=false`, image sans), pas de RAG ni
d'embeddings locaux (image `-slim` sans torch, `BYPASS_EMBEDDING_AND_RETRIEVAL`:
un fichier joint est lu en entier dans le contexte), recherche web par un
SearXNG privé (section suivante), pas de génération d'images, exécution de code
ni partage communautaire, télémétrie coupée (`ANONYMIZED_TELEMETRY`, `SCARF_NO_ANALYTICS`, `DO_NOT_TRACK`, pas de
recherche de version).

- `OPENAI_API_BASE_URL=https://ia.sylvain.cloud/v1`, `OPENAI_API_KEY` = la clé
  virtuelle `openwebui` de `tofu/pangolin_config/ai_gateway.tf`
  (`terraform_outputs.ai_gateway_keys`), lue par le rôle (`defaults/main.yml`),
  comme Karakeep et Papra.
  **Clé absente du state** (avant l'apply de la clé) : le rôle rend
  `ENABLE_OPENAI_API=false`, aucune connexion IA, l'appli démarre quand même.
  Une rotation de la clé (`tofu apply -replace`, voir `ai_gateway.tf`) : relancer
  `docker.yml --tags openwebui`.
- Modèles `claude-haiku-5-5`, `claude-sonnet-5-5`, `claude-opus-5-5`, et
  depuis le 2026-11-25 ceux d'Infomaniak AI Tools (Mistral Small 4, Ministral 3,
  Gemma 4, Qwen 3.5 et 3.8, Kimi K2.6, Apertus ; même clé, même passerelle,
  plafond de 5 € par mois partagé sur tout Infomaniak, runbook
  `passerelle-ia.md`), et `maison` (Ollama sur le PC de Sylvain, à l'essai, même
  runbook) (`openwebui_ai_models`) : déclarés à la main dans `OPENAI_API_CONFIGS`
  (`model_ids`, dans `compose.yaml`: un JSON dans un `.env` dépend du lecteur).
  Open WebUI ne demande alors pas `/v1/models`, que la passerelle ne liste pas
  forcément. Modèle par défaut Sonnet ; titres des conversations par Haiku
  (`TASK_MODEL_EXTERNAL`) ; étiquettes, suites proposées et requêtes de
  recherche automatiques coupées : chaque génération compte dans les plafonds
  **en tokens** de la clé (2 M sur 30 jours glissants, bloquants : une fois
  atteints, le chat s'arrête jusqu'à ce que la fenêtre se vide ou qu'on
  relève le plafond par PR, `ai_gateway.tf`).
  Un dépassement se voit côté appli comme une erreur 429 de la passerelle.
- **`maison`** (Ollama du PC) : Open WebUI joint ses outils à chaque message ;
  `ia-maison on` (dotfiles, rôle `ollama`) crée un modèle qui les accepte et les
  ignore, sans quoi Ollama refuse (`does not support tools`). Les titres de ces
  conversations passent par Haiku (`TASK_MODEL_EXTERNAL`) : le début de
  l'échange part donc aussi chez Anthropic.
- `ENABLE_PERSISTENT_CONFIG=false` : le `.env` est la source de vérité. Sans lui,
  Open WebUI garde en base ce qu'il a lu au premier démarrage (clé, modèles,
  OIDC) et ignore ensuite le fichier. Conséquence : un réglage fait dans
  **Admin → Paramètres** ne survit pas à un redémarrage. Ce qui reste en base :
  comptes, conversations, préférences et modèles personnalisés des personnes.
  Un réglage voulu durablement passe par une variable du rôle.

## Connexion : Pocket ID, mot de passe gardé

Client `openwebui` (`tofu/pangolin_config/pocket_id.tf`, groupe = rôle Pangolin
`openwebui`, PKCE S256, rappel `/oauth/oidc/callback`) ; le rôle relit
l'identifiant, le secret et l'émetteur dans les sorties Tofu (rien à saisir,
rien dans SOPS). Rendu seulement quand les trois existent (après l'apply de
`pangolin_config`, relancer `docker.yml --tags openwebui`).

- Inscription locale fermée (`ENABLE_SIGNUP=false`). Un compte naît au premier
  login Pocket ID (`ENABLE_OAUTH_SIGNUP`), rôle `user` (`DEFAULT_USER_ROLE`) ;
  seul le groupe Pocket ID filtre qui peut se connecter.
- **Sylvain se connecte le premier** : le premier compte de la base devient
  administrateur, quel que soit le chemin. Les promotions suivantes se font dans
  Admin → Utilisateurs (Open WebUI ne lit aucun rôle dans le jeton ici : pas
  de groupe `openwebui-admin`).
- Liaison d'un compte existant par e-mail (`OAUTH_MERGE_ACCOUNTS_BY_EMAIL`),
  **sans contrôle de `email_verified`** : sûr tant que seul l'administrateur
  crée les comptes Pocket ID et que `ALLOW_OWN_ACCOUNT_EDIT=false` (rôle
  `pocket_id`), comme Karakeep et MediaManager.

### Conversation partagée hors du foyer

Un lien `/s/<id>` (partage d'une conversation) se lit sans SSO ni compte, de
tout pays, **seulement** si le partage est ouvert à tous, compte ou non
(audience `anyone` de la fenêtre de partage, à ne pas confondre avec
« public », qui veut dire tous les comptes de l'instance) : Pangolin laisse
passer les chemins de cette page (`local.openwebui_share_paths`,
`tofu/pangolin_config/website_openwebui.tf`), et Open WebUI répond 401 à tout
autre partage sans compte (la page part alors vers `/auth`, derrière le SSO).

- Ouvrir un partage à tous : l'administrateur le peut d'office ; un autre
  compte a besoin de la permission `sharing.open_chats`, non accordée ici.
- Les fichiers joints et les avatars de la conversation demandent un compte
  côté Open WebUI : ils manquent sur la page publique, quoi que fasse
  Pangolin.
- Une montée de l'image ne fusionne jamais seule : ses routes sont relues
  avant (`tofu/pangolin_config/path_bypass_images.json`).

### Appli Android (Conduit)

Conduit passe le mur SSO de Pangolin avec un jeton d'accès de la ressource
(`pangolin_resource_access_token.openwebui_clients`, un par appareil, lu avec
`tofu output -json openwebui_client_access_tokens` dans `tofu/pangolin_config`),
saisi dans ses en-têtes personnalisés (`P-Access-Token-Id`, `P-Access-Token`).
Le jeton n'ouvre aucun chemin et ne saute pas le filtre pays. Ensuite la
connexion d'Open WebUI par le formulaire : un compte né par Pocket ID se pose
d'abord un mot de passe (étape 1 ci-dessous). Depuis Open WebUI 0.14.2, il faut
Conduit 4.3.5 au moins : avant, la connexion tombe au bout de 15 minutes. Détail :
[`docs/acces-mobile.md`](../../../docs/acces-mobile.md).

### Secours

Le formulaire e-mail / mot de passe reste actif (`ENABLE_LOGIN_FORM=true`) ;
un compte créé par OIDC a un mot de passe aléatoire inconnu.

1. Pocket ID injoignable, mais on est déjà administrateur ailleurs : Admin →
   Utilisateurs → le compte → champ « nouveau mot de passe », puis connexion
   par le formulaire. À faire **une fois pour le compte de Sylvain**, avant
   d'en avoir besoin.
2. Plus aucun accès : depuis l'hôte, poser un mot de passe dans la base
   (le conteneur tourne sous l'uid de déploiement, `webui.db` lui appartient) :

   ```bash
   docker exec -i openwebui python - <<'PY'
   import sqlite3, bcrypt
   db = sqlite3.connect("/app/backend/data/webui.db")
   h = bcrypt.hashpw(b"<mot de passe provisoire>", bcrypt.gensalt()).decode()
   print(db.execute("UPDATE auth SET password=? WHERE email=?", (h, "<adresse>")).rowcount)  # 1
   db.commit()
   PY
   ```

   (essayé en local sur la version épinglée, connexion par le formulaire
   ensuite). Changer le mot de passe aussitôt.
3. Pangolin lui-même : le compte propriétaire interne de l'organisation
   (`docs/runbooks/pocket-id.md`, « Secours »).

## Outil « Monica » : MCP de Monica 6, par OAuth

Open WebUI appelle le serveur MCP de Monica (`crm.sylvain.cloud`, rôle
`monica_crm`) par son URL publique : le jeton Pangolin `openwebui` passe le mur
sur `/mcp` (dans l'URL, sortie `monica_crm_mcp_client_access_tokens` de
`tofu/pangolin_config`), et Monica demande en plus un jeton OAuth, que chaque
personne obtient avec son propre compte Monica (outil dans la conversation,
page d'accord de Monica, « Autoriser »). Connexion sans `access_grants` :
administrateurs seulement, comme les journaux.

Le client OAuth d'Open WebUI chez Monica s'enregistre une fois, à la main, et
son enregistrement (chiffré par Open WebUI avec `WEBUI_SECRET_KEY`, client
public, sans secret) vit dans SOPS : `openwebui_monica_oauth_client_info`. Sans
cette clé ou sans le jeton Pangolin, la connexion n'est pas rendue.

À refaire si la base de Monica ou `WEBUI_SECRET_KEY` change (le client
n'existe plus, ou l'enregistrement ne se déchiffre plus) :

1. Open WebUI, panneau d'administration, Intégrations, « + » : type MCP, URL
   `connector_url` du jeton `openwebui`, identifiant `monica` (il fait partie
   de l'adresse de retour), authentification « OAuth 2.1 », « Enregistrer le
   client », puis enregistrer.
2. « Exporter » la connexion : la valeur de `info.oauth_client_info` va dans
   SOPS (`openwebui_monica_oauth_client_info`, avec son entrée dans
   `secrets/secrets-rotation.yaml`), puis bump du sous-module et
   `docker.yml --tags openwebui`.
3. Chez Monica, l'ancien client se retire dans les réglages, sécurité,
   applications connectées.

Désactiver : `openwebui_mcp_monica_enabled: false` (en `vars:` de l'entrée du
rôle dans `docker.yml`). Le jeton Pangolin `openwebui` est dans l'URL de la
connexion, donc dans `compose.yaml` (0600) : à faire tourner avec les autres
jetons de la sortie `monica_crm_mcp_client_access_tokens`.

## Outil « Santé » : MCP de HealthLog, par OAuth

Même schéma que Monica : Open WebUI appelle `https://sante.sylvain.cloud/mcp`
avec le jeton Pangolin `openwebui` dans l'URL (sortie
`healthlog_mcp_client_access_tokens` de `tofu/pangolin_config`), puis HealthLog
demande un jeton OAuth (`health:read` et `health:write` : lire, et ajouter une
mesure sans rien modifier ni supprimer) que Sylvain obtient avec
son compte HealthLog (page d'accord de HealthLog, « Autoriser »). Connexion sans
`access_grants` : administrateurs seulement, ce qui la réserve à Sylvain.

Prérequis côté HealthLog : le module **MCP** allumé dans Réglages → Modules
(sinon `/mcp` répond 404).

Enregistrement du client, une fois, à la main (identifiant `healthlog`, il fait
partie de l'adresse de retour) : comme pour Monica ci-dessus, avec l'URL
`connector_url` du jeton `openwebui` de `healthlog_mcp_client_access_tokens` ;
la valeur exportée `info.oauth_client_info` va dans SOPS
(`openwebui_healthlog_oauth_client_info`, avec son entrée dans
`secrets/secrets-rotation.yaml`), puis bump du sous-module et
`docker.yml --tags openwebui`. Le client de HealthLog est sans état (identifiant
signé) : rien à retirer côté HealthLog, une connexion se révoque dans Réglages →
Connecteur MCP → Connexions.

Désactiver : `openwebui_mcp_healthlog_enabled: false` (en `vars:` de l'entrée
du rôle dans `docker.yml`). Le jeton Pangolin `openwebui` est dans l'URL de la
connexion, donc dans `compose.yaml` (0600) : après sa rotation
(`healthlog_mcp_client_access_tokens`), relancer `docker.yml --tags openwebui`.

## Outil « journaux » : MCP de VictoriaLogs, pour Sylvain seul

Open WebUI interroge les journaux du homelab en langage naturel par le serveur
MCP officiel de VictoriaLogs (conteneur `mcp-victorialogs`, rôle
`victoria_logs`, README du rôle). Le rôle ne fait que déclarer la connexion :
`TOOL_SERVER_CONNECTIONS` (compose.yaml, comme les modèles ; `type: mcp`, URL
`http://mcp-victorialogs:8081/mcp`, sans authentification) et rejoindre le
réseau interne `victoria-logs-mcp`, créé par le compose de `victoria_logs`
(rôle placé avant celui-ci dans `docker.yml`, pour que le réseau existe).

- **Administrateurs seulement** : la connexion n'a pas de `access_grants`, et
  `has_connection_access` (v0.13.3, `utils/access_control`) réserve alors la
  connexion aux comptes `admin`. Le foyer (rôle `user`) ne la voit ni ne
  l'appelle.
- Le conteneur est sur un réseau interne partagé avec Open WebUI seul : `/mcp`
  n'a aucune authentification, c'est ce réseau qui la tient. Il lit par vmauth,
  avec un compte à jeton limité à `/select/logsql/.*`.
- Désactiver : `openwebui_mcp_victorialogs_enabled: false` **et**
  `victoria_logs_mcp_enabled: false` ensemble (le réseau n'existe plus sinon,
  Open WebUI ne démarre pas).
- **Pas de réglage dans l'interface** (`ENABLE_PERSISTENT_CONFIG=false`) : la
  connexion vient du compose, et reste en lecture seule dans
  Admin → Paramètres → Intégrations.
- À faire une fois : dans un chat, menu « + » (outils) → activer « Journaux
  (VictoriaLogs) » ; un modèle à appel d'outils fiable (Sonnet ou Opus).

## Outil « Tes liens » : Karakeep, en lecture seule

Dans une conversation, « qu'est-ce que j'avais gardé sur tel sujet ? » cherche
dans Karakeep. Ni conteneur ni MCP (celui de Karakeep est en stdio et sait
effacer) : Open WebUI appelle l'API de Karakeep par le réseau `newt-karakeep`
(`http://karakeep:3000/api/v1`), décrite par `files/karakeep-openapi.json`, qui
ne déclare que trois lectures : chercher, lire un article, lister les étiquettes.

- **Le texte des liens trouvés part vers le modèle de la conversation**, donc en
  ligne par la passerelle IA. Le modèle `maison` ignore les outils : la
  recherche n'y marche pas.
- Clé Karakeep à part, à créer une fois : Karakeep → Réglages → Clés API, nom
  `openwebui`, droits **Bookmarks : lecture** et **Tags : lecture**, rien
  d'autre. La ranger dans le SOPS sous `openwebui_karakeep_api_key` (avec son
  entrée dans `secrets-rotation.yaml`), puis `docker.yml --tags openwebui`.
  Sans clé, l'outil n'est pas déclaré.
- Administrateurs seulement, comme les autres outils : c'est la bibliothèque du
  compte Karakeep de la clé.
- Dans un chat : menu « + » (outils) → « Tes liens (Karakeep) ».
- À relire à une montée de version de Karakeep : les trois adresses du fichier.

## Outil « Repas et courses » : Popote

« Qu'est-ce qu'on mange ce soir ? », « ajoute du lait à la liste » : même montage
que Karakeep, sur l'API de Popote (`files/popote-openapi.json`), par le réseau interne
`popote-api`. Il lit les repas,
les recettes et la liste, et n'écrit que des ajouts à la liste et des repas
encore vides (« prévois mes dîners ») : rien n'y est retiré ni remplacé. Clé dérivée
(`popote_api_key`, rôle `popote`), rien à ranger. Administrateurs seulement. Menu
« + » → « Repas et courses (Popote) ».

## Outil « Tes procédures » : docs.sylvain.cloud

« Comment je restaure une photo ? » : deux lectures sur le site public de la doc
(`files/docs-openapi.json`), `index.json` pour la liste des guides puis
`<id>.json` pour le texte et l'adresse à citer. Ces fichiers sont écrits par le
build du site (`chatFiches`, `docs-site/lib.js`) : la doc est à jour à chaque
fusion, rien à redéployer ici. Les ADR et les conventions n'y sont pas. Sans clé ;
menu « + » → « Tes procédures (docs) ». Une panne d'Internet à la maison coupe
l'outil comme le chat lui-même : les runbooks restent dans le dépôt cloné.

## Outil « Ton homelab » : l'état, en lecture seule

« Tout va bien ? », « pourquoi c'est lent ? » : une seule lecture,
`/etat.json`, servie par `homepage-kuma-summary` (rôle `homepage`) sur `newt` :
sondes en panne, sauvegardes et contrôles à regarder, réponses les plus lentes,
processeur, mémoire et disque de chaque machine. Ces chiffres et les noms de nos
applications partent vers le modèle en ligne ; ni adresse, ni clé, ni nom d'une
sonde créée à la main (seulement leur nombre). Sans clé ; menu « + » → « Ton
homelab (état) ». Pour la cause d'une panne, l'outil des journaux.

## Sauvegarde

Borgmatic par le modèle partagé : `data/` (uploads ; `cache/` exclu, il se
retélécharge), `compose.yaml` et `.env` (clé de session, secret OIDC, clé de la
passerelle). La base `data/webui.db` est en WAL (défaut d'Open WebUI,
`DATABASE_ENABLE_SQLITE_WAL`) : le hook du rôle `borgmatic` en fait une copie
cohérente par `VACUUM INTO` dans le dossier de staging, sa copie vivante
exclue de l'archive ; jamais le `sqlite_databases` de borgmatic ni le fichier
vivant. Moniteur « Backup Open WebUI », test de restauration
(`.github/restore-test/apps.json`, tables `user` et `auth`).

À savoir au premier déploiement : `webui.db` n'existe qu'après le premier
démarrage (migrations) ; elle entre dans la configuration borgmatic au passage
suivant du rôle, et le test de restauration échoue « aucun dump ni copie
sqlite » d'ici là, puis « table attendue absente » tant que personne ne s'est
connecté (table `user` vide). Se connecter, puis relancer
`docker.yml --tags openwebui`.

## Recherche web : SearXNG privé, dans ce compose

Un second conteneur `searxng` (image officielle, étiquette + condensat dans
`openwebui_searxng_image`), **sans aucune exposition** : pas de ressource
Pangolin, pas de port publié, pas de réseau `newt`. Il ne sert qu'à Open WebUI.
Sans état : pas de sauvegarde (réglages dans `searxng/settings.yml` rendu par le
rôle, cache en tmpfs).

- Réseaux : `searxng` (`internal: true`, Open WebUI + SearXNG, aucune sortie) et
  `searxng-egress` (SearXNG seul, la sortie vers les moteurs). SearXNG n'est pas
  sur `newt` : ce réseau est partagé avec toutes les apps publiées.
- `settings.yml` : `search.formats` avec `json` (Open WebUI interroge
  `/search?format=json`), `server.limiter: false` (le limiteur exige Valkey ;
  un seul client interne, aucun besoin), `secret_key` dérivée de
  `app_secrets_seed` (`backup_passphrase` par défaut ; pas d'entrée SOPS), langue `fr`, `safe_search: 1`,
  moteurs `openwebui_searxng_engines` (peu, une seule IP domestique).
- Variables Open WebUI (relevées dans `config.py` v0.13.3 ; `ENABLE_RAG_WEB_SEARCH`
  est l'ancien nom) : `ENABLE_WEB_SEARCH=true`, `WEB_SEARCH_ENGINE=searxng`,
  `SEARXNG_QUERY_URL=http://searxng:8080/search`, `SEARXNG_LANGUAGE=fr`,
  `WEB_SEARCH_RESULT_COUNT`, `WEB_SEARCH_CONCURRENT_REQUESTS=1`.
  **Sans embeddings (image slim)** : `BYPASS_WEB_SEARCH_EMBEDDING_AND_RETRIEVAL=true`
  (`routers/retrieval.py`, `process_web_search` : les documents sont rendus tels
  quels au contexte au lieu d'être vectorisés) ; `BYPASS_WEB_SEARCH_WEB_LOADER=true`
  tant que `openwebui_web_search_load_pages` vaut false : seuls les extraits de
  SearXNG vont au modèle, Open WebUI ne télécharge aucune page (moins de tokens
  dans le plafond de la clé IA). Passer la variable à true pour lire les pages
  entières.
- La requête est le message de la conversation tel quel
  (`ENABLE_SEARCH_QUERY_GENERATION=false`, un appel IA de moins par recherche).
- À faire à la main : dans une conversation, activer le bouton « Recherche web »
  (ou le laisser par défaut dans les réglages du modèle). Les moteurs
  (`duckduckgo`, `google`, `startpage`, `wikipedia`) peuvent limiter ou bloquer
  une IP : si les résultats se vident, `docker logs searxng` et ajuster la liste
  (Brave était cassé à l'essai du 2026-11-09, d'où son absence).
- Renovate : image montée à la main comme le reste du rôle (pas d'automerge).
  Le conteneur tourne sous l'uid de déploiement, `read_only`, `cap_drop: ALL` : l'entrypoint
  ne change de propriétaire qu'en root et se contente d'un avertissement
  (« not owned by searxng ») dans les journaux.

## Durcissement et limites

`no-new-privileges`, `cap_drop: ALL`, sous l'uid de déploiement
(`docs/conventions/container-hardening.md`). L'image est construite pour root :
sous un autre uid, Open WebUI ne peut pas recopier ses fichiers de
personnalisation dans `/app/backend/open_webui/static` et journalise une
dizaine de lignes `Permission denied` à chaque démarrage. Sans effet (essayé
en local : migrations, connexion, liste des modèles). `mem_limit: 1200m` :
pic mesuré à 563 Mio en local (podman, premier démarrage avec toutes les
migrations, aucune conversation), 340 Mio au repos ; à recaler sur le pic
réel (`memory.peak`) après quelques jours. Pas de `cpus:` (pas de travail de
fond). Sonde : `/health` (200 sans compte) pour Pangolin et pour le conteneur
(`start_period` 180 s, migrations).

Renovate : pas d'automerge (appli à état dont l'image migre sa base au
démarrage), PR hebdomadaire manuelle ; une montée de minorité relit d'abord les
notes de version et `backend/open_webui/config.py`.
