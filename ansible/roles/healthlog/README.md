# healthlog

[HealthLog](https://github.com/MBombeck/HealthLog) sur la VM docker,
`https://sante.sylvain.cloud` : poids, composition corporelle, tension,
sommeil, activité, bilans de labo, avec l'intégration Withings (OAuth2) et
l'import de l'export Health Connect d'Android. PWA Next.js + PostgreSQL 19.

**Licence** : PolyForm Noncommercial 1.0.0 depuis la v1.15.18 (AGPL avant).
Usage personnel autorisé ; ni usage commercial, ni redistribution d'une
version modifiée à d'autres fins. À garder en tête si l'instance est un jour
partagée au-delà du foyer.

## Ce que déploie le rôle

- `compose.yaml` : `healthlog` (l'appli, web et worker dans un processus,
  `HEALTHLOG_PROCESS_TYPE=all`) sur `newt` et le réseau interne `healthlog`,
  `healthlog-db` (`postgres:19.0-alpine`) sur le réseau interne seul. Repris
  du `docker-compose.yml` amont de la v1.46.5, sans `db-upgrade` (passage
  Postgres 16 → 18 d'une ancienne installation) ni `db-restore` (profil
  `restore`, voir plus bas). Base dans le dossier `postgresql/` (bind mount, voir plus bas) ; volumes
  nommés `healthlog_backups` (dumps d'avant migration) et `healthlog_tmp`.
- `.env` (0600) : URL publique, clés dérivées, SMTP Infomaniak, appels
  sortants coupés (géolocalisation des IP de connexion chez ipwho.is,
  vérification de version sur GitHub).
- Sauvegarde borgmatic : dump de la base (`healthlog-db`) plus `compose.yaml`
  et `.env`. Le dump nocturne de HealthLog est coupé (`DB_BACKUP_ENABLED=false`),
  sa copie S3 jamais configurée ; le dump qu'il prend avant chaque migration
  reste, dans `healthlog_backups`, hors de borg (copie de travail pour un
  retour arrière).

Aucune clé SOPS : mot de passe de la base, `ENCRYPTION_KEY`,
`API_TOKEN_HMAC_KEY` et `WITHINGS_WEBHOOK_SECRET` sont dérivés de
`app_secrets_seed` (la clé SOPS `app_secrets_master`, `backup_passphrase` sans elle ; sha256, un sel par secret), comme ceux de Dawarich.

## Premier démarrage

1. `tofu apply` dans `tofu/pangolin_config` (ressource, rôle SSO
   `healthlog`, moniteurs), puis le déploiement
   (`ansible-playbook docker.yml --tags healthlog`), puis
   `--tags homepage` pour le lien.
2. La première migration passe avant l'écoute (`start_period` de 10 min) :
   `docker logs -f healthlog` jusqu'à la bannière Next.js.
3. Ouvrir `https://sante.sylvain.cloud`, passer le SSO, **créer le compte** :
   le premier inscrit devient administrateur.
4. **Fermer l'inscription** : `/admin` → interrupteur d'inscription. Le SSO
   filtre déjà, mais rien ne sert de la laisser ouverte.
5. Activer la double authentification du compte (Paramètres → Sécurité).

## Connexion par Pocket ID

Bouton « Pocket ID » en plus du mot de passe et du passkey (`OIDC_ONLY=false`).
Le client OIDC est déclaré par `tofu/pangolin_config/pocket_id.tf` (groupe
`healthlog`, Sylvain seul) ; le rôle lit son identifiant et son secret dans les
sorties du state (`terraform_outputs`), rien dans SOPS. Inscription fermée
(étape 4) : le SSO ne crée aucun compte, il relie l'existant une fois
(e-mail vérifié dans Pocket ID, puis mot de passe dans les 10 minutes).
Procédure : [docs/runbooks/pocket-id.md](../../../docs/runbooks/pocket-id.md).

## Accès

Derrière le SSO Pangolin, les règles pays (FR, DE) et le login de HealthLog.
Ouverts sans SSO : les notifications de Withings, les quatre adresses de
l'appli Android HealthLog Sync, et la surface OAuth du connecteur MCP
(section « Connecteur MCP ») ; jetons d'accès Pangolin pour le seul `/mcp`
(`tofu/pangolin_config/website_healthlog.tf`).

- **Callback OAuth Withings** (`/api/withings/callback`) : une redirection
  de withings.com vers sante.sylvain.cloud, dans le navigateur de
  l'utilisateur, en GET de premier niveau. Le cookie de session Pangolin est
  `SameSite=Lax` (Pangolin 1.25.3, `server/auth/sessions/resource.ts`) : il
  part sur cette navigation, le callback passe le SSO comme n'importe quelle
  page. Session Pangolin expirée pendant le consentement : la page de
  connexion Pangolin, puis retour sur l'URL du callback (code encore valide).
- **Notifications Withings** (`/api/withings/webhook/<secret>`) : serveur à
  serveur, **ouvertes sans SSO et sans filtre pays** (Withings appelle depuis
  ses serveurs, sans session) : `ACCEPT` de `/api/withings/webhook/**`, un
  seul segment après `webhook/` (glob de segment de Pangolin), donc ni
  `/api/withings/webhook` lui-même, ni plus profond, ni le reste de
  `/api/withings/` (callback, connect, credentials, disconnect, status,
  sync), qui restent derrière le SSO. Ce qui protège : le secret dans le
  chemin (`WITHINGS_WEBHOOK_SECRET`, 64 caractères hexadécimaux dérivés de
  `app_secrets_seed`), comparé en temps constant à chaque verbe, 401 sinon,
  débit limité. Withings ne signe rien et n'envoie aucun en-tête : ce
  secret est le seul contrôle. À la connexion, HealthLog s'abonne
  (`Notify.subscribe`), Withings vérifie l'URL en HEAD/GET (200), puis POSTe
  une notification à chaque mesure ; HealthLog va alors chercher les
  mesures dans l'API Withings avec son jeton, le corps ne fait que dire
  quoi chercher. La synchronisation horaire reste en filet (mesures à :00,
  sommeil à :15) ; l'ECG, sans notification (HealthLog n'abonne pas sa
  catégorie), n'arrive que par la sienne, à :41. Le secret est en clair dans
  le journal d'accès de Traefik sur Pangolin ; `log_agent` le masque avant
  VictoriaLogs (`log_agent_redactions`). Version relue :
  `path_bypass_images.json` (Renovate ne
  fusionne jamais une montée de HealthLog, les sources de `reread` sont
  relues avant).
- **Appli Android HealthLog Sync**
  ([healthlog-android-sync](https://github.com/MBombeck/healthlog-android-sync),
  Health Connect vers HealthLog) : pas de session Pangolin ni de réglage
  d'en-têtes, donc `ACCEPT` des quatre adresses exactes qu'elle appelle
  (`healthlog_android_sync_paths`), sans filtre pays : `/api/version`
  (publique, lue avant l'association), `/api/health-connect/pair` (code à
  usage unique, 10 minutes, 10 essais par IP et par quart d'heure),
  `/api/health-connect/state` et `/api/health-connect/batch` (jeton du
  téléphone, qui n'ouvre rien d'autre). La page qui crée le code
  (`/api/health-connect/pairing`) reste derrière le SSO. Associer :
  Paramètres → Intégrations → Android, scanner le QR code. Téléphone perdu :
  le déconnecter au même endroit, son jeton est révoqué.
- **Téléphone (PWA)** : le navigateur du téléphone passe le SSO comme le
  poste, puis le login HealthLog ; la PWA installée garde les cookies du
  navigateur. Un jeton d'accès Pangolin n'apporterait rien : le navigateur
  ne peut pas envoyer les en-têtes `P-Access-Token-*`, et `?p_token=` ne
  sert qu'à poser le même cookie de session (le `start_url` du manifeste
  est `/`, sans la requête). À l'expiration de la session Pangolin, se
  reconnecter au SSO.

## Withings

Les identifiants de l'appli développeur Withings se saisissent **par
utilisateur dans HealthLog**, chiffrés en base (`ENCRYPTION_KEY`) : pas de
variable d'environnement, pas de clé SOPS. Sans eux, HealthLog tourne,
Withings n'est simplement pas connecté.

1. <https://developer.withings.com/> → Partner Hub → créer une application
   **Public API** (plan gratuit « Start for Free » : poids, composition,
   tension, pouls, sommeil, pas ; pas la VOP, l'âge vasculaire ni l'ECG).
2. **Callback URL** : `https://sante.sylvain.cloud/api/withings/callback`
   (exactement, schéma compris).
3. Noter le **Client ID** et le **Client Secret** dans KeePassXC (entrée
   « Withings — HealthLog »). Le secret lit tout l'historique santé du
   compte lié : jamais dans un chat ni un ticket.
4. HealthLog → Paramètres → Intégrations → Withings : coller les deux,
   enregistrer, **Connecter Withings**, consentir sur withings.com
   (`user.metrics`, `user.activity`). Retour sur la page des intégrations,
   « Connecté » ; les 30 derniers jours sont importés.

Vérifier l'abonnement : se peser hors des minutes :00 à :05 ; la pesée doit
apparaître en quelques secondes, sans attendre la synchronisation horaire
(« Tester la connexion », dans le menu de la carte, ne vérifie que le jeton
OAuth, pas l'abonnement). Vérifier que le chemin passe le SSO, sans le vrai
secret (jamais sur une ligne de commande ni dans un ticket) :
`curl -sI https://sante.sylvain.cloud/api/withings/webhook/0` répond 401
(HealthLog), pas une redirection vers le SSO.

Rotation du secret client (fuite) : en régénérer un dans le Partner Hub,
le recoller dans HealthLog, reconnecter. Voir
`docs/runbooks/rotation-des-secrets.md`.

## Notifications (ntfy)

HealthLog publie sur `https://ntfy.sylvain.cloud`, topic `healthlog`, avec son
propre jeton en écriture seule (producteur `healthlog` du rôle `ntfy`, clé SOPS
`ntfy_healthlog_token`). L'URL publique suffit : `POST /` est déjà ouvert dans
Pangolin, avec le contrôle du jeton par ntfy, et HealthLog publie en JSON à la
racine. Pas de `NOTIFICATION_PRIVATE_ORIGINS` : l'adresse interne
(`http://ntfy:8080`) demanderait d'ouvrir une cible privée sans rien apporter.

1. `/settings/notifications`, carte ntfy : activer, URL du serveur
   `https://ntfy.sylvain.cloud`, topic `healthlog`, le jeton, enregistrer.
2. Appli ntfy du téléphone : s'abonner au topic `healthlog`.
3. Envoyer le test de la carte. Une erreur 401 : jeton inconnu de ntfy ; 403 :
   pas de jeton, ou un topic qui n'est pas le sien (`ntfy_publishers`).

Un échec (jeton refusé, panne de Pangolin ou de la ligne) est retenté après
30 s, 5 min, 30 min et 2 h ; **au cinquième d'affilée, HealthLog coupe le
canal** (`give_up_after_5_failures`, `src/lib/notifications/retry-policy.ts` de
l'amont) et plus rien ne part sur ntfy, sans alerte côté homelab. Le réactiver
sur la carte.

**Boutons du rappel d'humeur** : sur ntfy, ce rappel porte trois réponses que
l'appli du téléphone envoie en `POST /api/notifications/action/<jeton>` sur
`sante.sylvain.cloud`, sans session Pangolin. Ce chemin reste derrière le SSO :
Pangolin répond à la place de HealthLog, rien n'est enregistré, parfois sans
erreur visible. Répondre dans HealthLog (toucher la notification ouvre `/mood`).
Les faire marcher demanderait un ACCEPT de plus (`local.path_bypasses`, relecture
dans `path_bypass_images.json`) et un masquage dans `log_agent_redactions` : le
jeton signé (une réponse d'humeur, 6 h, usage unique) est dans le chemin.

## Claude (API)

Le Coach, les briefings, les rapports et les analyses de HealthLog passent par
l'API d'Anthropic, avec une clé personnelle saisie dans `/settings/ai`
(fournisseur **Anthropic**, modèle `claude-opus-5-5` dans le champ
personnalisé). Pas de variable d'environnement, pas de clé SOPS : la clé est
chiffrée en base (`ENCRYPTION_KEY`), copie dans KeePassXC (entrée
« Anthropic — HealthLog »).

**Ce qui sort** : le contexte de santé nécessaire (mesures, cibles, historique
du Coach) part chez Anthropic à chaque appel, **y compris en tâche de fond** :
au niveau Standard, les cartes d'état se régénèrent après les synchronisations
(toutes les 6 h au plus), sans ouvrir l'appli. S'ajoutent les bilans scannés et,
si « lire les documents automatiquement » est actif, chaque document envoyé.
Pour limiter : Réglages → IA → Usage de l'IA → **Économe** (cartes une fois par
jour, bilan court, documents lus à la demande, pas de raisonnement de fond) ;
la page estime les jetons par jour de chaque niveau. Retirer la clé (bouton
dédié : enregistrer un champ vide la garde) coupe ces appels.

**Coût** : à l'usage, sur la facture de l'API. Utiliser une clé limitée à un
workspace dédié, avec sa propre limite de dépense, pour ne pas couper les autres
usages du compte Anthropic.

**Modèle** : son nom vit en base, ni Renovate ni les moniteurs ne le voient. À
son retrait, l'appli reste verte mais les appels IA échouent et les cartes ne
se rafraîchissent plus. Vérifier avec **Tester le fournisseur actif**
(`/settings/ai`), qui donne le modèle et la cause d'un échec. L'entrée par
défaut de la liste retombe sur le défaut de l'amont, `claude-sonnet-4-6`.
Rotation : `docs/runbooks/rotation-des-secrets.md`.

### Par la passerelle IA (depuis le 2026-11-09)

HealthLog accepte une URL de base : tout hôte qui n'est pas `anthropic.com`
passe par son client OpenAI (`src/lib/ai/anthropic-host.ts`). Pour passer par
la passerelle de Pangolin (une clé à HealthLog, sans clé
Anthropic dans l'appli) : dans `/settings/ai`, URL de base
`https://ia.sylvain.cloud/v1`, clé = clé virtuelle `healthlog`, lue depuis un
worktree à jour de `main`, sans l'afficher ailleurs que dans le champ :

```bash
mise exec -- tofu -chdir=tofu/pangolin_config output -json ai_gateway_keys | jq -r .healthlog | wl-copy
```

puis **Tester le fournisseur actif**, et révoquer l'ancienne clé Anthropic
personnelle. Le modèle reste celui du champ personnalisé (`claude-opus-5-5`).
Le journal des appels de la passerelle est gardé 90 jours depuis le 12/11/2026 :
prompts et réponses (données de santé) en clair dans la base de Pangolin et ses
sauvegardes (`docs/runbooks/passerelle-ia.md`).

## Connecteur MCP (Claude.ai, Open WebUI)

Décision du 08/12/2026 (revient sur celle du 02/11, qui gardait `/mcp` fermé) :
le serveur MCP de HealthLog est branché à Claude.ai et à Open WebUI, en lecture
seule, comme celui de Monica (`tofu/pangolin_config/website_healthlog.tf`) :

- `/mcp` : `PASS` (saute le filtre pays, Claude.ai appelle des États-Unis), le
  jeton d'accès Pangolin exigé (`claude-ai`, `openwebui` : sortie
  `healthlog_mcp_client_access_tokens`, `connector_url` à coller), puis le
  jeton `hlk_` de HealthLog obtenu par OAuth.
- Ouverts sans SSO (`ACCEPT`, `healthlog_mcp_public_paths`) : la découverte
  OAuth (`/.well-known/oauth-protected-resource`,
  `/.well-known/oauth-authorization-server`, et leurs formes suffixées `/mcp`,
  ouvertes pour que HealthLog y réponde lui-même : 307 vers son
  `/auth/login`, pas de JSON, le client se rabat sur la racine),
  l'enregistrement
  (`/api/mcp/oauth/register`, sans état, limité en débit) et le jeton
  (`/api/mcp/oauth/token`, PKCE, usage unique, audience `<APP_URL>/mcp`). La
  page d'accord (`/api/mcp/oauth/authorize`) reste derrière le SSO.
- Module **MCP** coupé pour le compte (Réglages → Modules) : `/mcp` répond
  404. La découverte, `register` et `token` répondent toujours (seuls
  l'interrupteur global de l'API et `APP_URL` les tiennent), sans rien
  donner sans un code d'autorisation accordé. Jeton `health:read` seulement,
  refusé sur toute route REST ; l'administration (cookie seul) est hors
  d'atteinte par MCP.
- Branchement : Claude.ai, Réglages → Connecteurs → connecteur personnalisé,
  URL `connector_url` de `claude-ai`, puis accord dans HealthLog ; Open WebUI :
  README du rôle `openwebui`, « Outil Santé ». Révoquer : Réglages → Connecteur
  MCP → Connexions (HealthLog), et `tofu apply -replace` du jeton Pangolin.

## Clé de chiffrement

`ENCRYPTION_KEY` chiffre les jetons Withings, les identifiants des
intégrations, la clé API d'Anthropic, les canaux de notification (jeton ntfy)
et le coffre de documents. Elle est dérivée de la graine `app_secrets_seed` (la clé SOPS
`app_secrets_master`, qui existe ; `backup_passphrase` seulement sans elle).
Pour la recalculer (coffre, écran de sauvegarde de HealthLog) :
`docs/runbooks/healthlog.md`, « Récupérer les clés ». **Tourner la graine
change cette clé**, et
HealthLog refuse alors de démarrer (contrôle de clé au démarrage) ou ne lit
plus ces colonnes. Avant une telle rotation, figer l'ancienne valeur :

```bash
printf '%s-healthlog-encryption' "$(sops decrypt --extract '["app_secrets_master"]' secrets/ansible.sops.yaml)" | sha256sum | cut -d' ' -f1
```

puis créer la clé SOPS `healthlog_encryption_key` avec ce condensat (elle
prime sur le défaut du rôle), ou passer par la rotation de HealthLog
(`ENCRYPTION_KEYS` + `ENCRYPTION_ACTIVE_KEY_ID`, `docs/ops/encryption-key-rotation.md`
de l'amont). Même chose pour `healthlog_db_password` (mot de passe de la
base, `docs/runbooks/mot-de-passe-base.md`) et `healthlog_api_token_hmac_key`
(la changer déconnecte tout le monde et invalide les jetons d'API). Le
secret du webhook (`healthlog_withings_webhook_secret`) peut, lui, changer,
mais **Déconnecter Withings avant** de déployer le nouveau secret, puis
Connecter après : la déconnexion désabonne l'URL bâtie sur le secret en
cours ; faite après le déploiement, elle viserait la nouvelle URL et
l'ancien abonnement resterait chez Withings, qui y enverrait chaque mesure
en 401.

Le `.env` est dans l'archive borg avec le dump : une restauration retrouve
la clé qui ouvre ce dump.

## Données PostgreSQL : dossier `postgresql/`, ancien volume gardé

Depuis le 12/11/2026 la base vit dans `/opt/apps/healthlog/postgresql/` (bind mount sur
`/var/lib/postgresql`, même point de montage qu'avant : PostgreSQL 18 range ses
fichiers sous `18/docker`), et non plus dans le volume nommé
`healthlog_postgres_data`. Raison : auditd surveille `/var/lib/docker` en récursif,
chaque ouverture de fichier de la base y était enregistrée (README du rôle
`security`). Dossier à `70:70` en `0700` (uid de `postgres` dans l'image
alpine), créé par Ansible avant le premier démarrage. Pas dans borg : le dump
reste la sauvegarde (le test de restauration et le mode `drill_mode` ne
touchent que le dump, rien n'y change).

**Migration au déploiement** (`tasks/migrate_postgres_volume.yml`) : seulement
si le volume nommé existe et contient des données, et que `postgresql/` est
absent ou vide. `dc@healthlog` est arrêté (appli et base, `compose stop` puis
contrôle qu'aucun conteneur du projet ne tourne), le volume est copié avec
`cp -a` dans `postgresql.migrating/`, comparé (même nombre d'entrées, un
`PG_VERSION` présent), puis renommé en `postgresql/`. Le nouveau compose est
posé ensuite et le service redémarre dessus. Un échec relance l'appli sur
l'ancien compose et son volume, supprime la copie partielle et fait échouer
le play : PostgreSQL ne démarre jamais sur un dossier vide ou à moitié copié.
Un deuxième passage ne fait rien. Arrêt attendu : la durée de la copie (base
de quelques dizaines de Mo : quelques secondes) plus l'arrêt et le démarrage
des deux conteneurs, de l'ordre de la minute.

**L'ancien volume n'est pas supprimé** : c'est le filet de retour arrière.

- Retour arrière : remettre l'ancien compose (revert du commit, déployer :
  le compose rend de nouveau `healthlog_postgres_data`) ; le volume porte les
  données d'avant la migration, celles écrites depuis sont perdues (ou à
  rejouer depuis `postgresql/`). Si `postgresql/` est non vide et qu'il faut
  refaire la migration : `systemctl --user stop dc@healthlog`, `sudo rm -rf
  /opt/apps/healthlog/postgresql`, redéployer le rôle migré.
- Suppression, à lancer à la main une fois la base vérifiée (quelques jours,
  une sauvegarde borg passée) : `docker volume rm healthlog_postgres_data`. Le
  volume est sous `/var/lib/docker/volumes` : tant qu'il existe il n'est plus
  écrit, donc sans effet sur auditd. Retirer ensuite
  `tasks/migrate_postgres_volume.yml` et son `include_tasks` (PR à part).

## Restauration

Le test de restauration (`.github/restore-test/apps.json`, `postgresql`)
rejoue le dump dans un `postgres:19.0-alpine` jetable, puis démarre l'appli de
l'archive dessus (champ `start`, réseau interne, `HEALTHLOG_PROCESS_TYPE=web`,
aucun Withings) : son contrôle de démarrage rouvre une valeur chiffrée avec la
clé du `.env` archivé, `/api/health` répond 503 `encryption_key_mismatch`
sinon. Restauration réelle : `pg_restore` du dump borgmatic dans
`healthlog-db`, appli arrêtée, avec le `.env` de la même archive (commandes :
`docs/runbooks/healthlog.md`, « Restauration depuis Borg »). La restauration
d'essai à la main de ce runbook (02/11/2026) reste la preuve avec de vraies
données. Les dumps d'avant migration de HealthLog
(`healthlog_backups`) se rejouent avec son service `db-restore` (profil
`restore` du compose amont, `docs/ops/disaster-recovery.md`).

## Mises à jour

Releases hebdomadaires, migrations de schéma au démarrage : Renovate
ouvre les PR (correctifs dans la PR hebdomadaire groupée, mineures une par
une), **jamais en fusion automatique** (appli à état, hors de la liste des
images sans état de `renovate.json`). Lire les notes de version, merger,
le déploiement suit (`deploy-docker-app`). Les montées majeures de
Postgres attendent le Dependency Dashboard et suivent
`docs/runbooks/postgres-majeure.md` (export/réimport ; 18 vers 19 le 22/11/2026).

## Import des pas (Health Connect)

Décision : export planifié de Health Connect vers kDrive, **import manuel**
par glisser-déposer. Rien d'automatisé, aucun jeton d'API HealthLog créé
(la route d'import n'accepte qu'un jeton complet, `*`). Le zip contient la
base Health Connect **en clair** : accepté sur kDrive.

Sur le téléphone (Pixel 7, une fois) :

1. Paramètres → Applications → Santé Connect (Health Connect) → Gérer les
   données → Exporter et importer (« Sauvegarde et restauration » selon la
   version) → **Export planifié**.
2. Destination : l'appli kDrive (fournisseur de stockage ; Health Connect
   refuse le stockage du téléphone lui-même), un dossier dédié, fréquence
   **hebdomadaire**.
3. Le premier export sort vide (bug connu) : vérifier que le second contient
   bien `health_connect_export.db` dans `Health Connect.zip`.

À chaque import (hebdomadaire, ou quand on veut) :

1. Télécharger `Health Connect.zip` depuis kDrive (web, appli de bureau ou
   téléphone).
2. HealthLog → Paramètres → Export & Import → carte **Health Connect
   export** : y déposer le zip. L'import tourne en tâche de fond, la carte
   suit son état (`GET /api/import/health-connect-export/status`) ; trois
   envois par minute au plus, 1 Gio maximum.
3. Supprimer la copie téléchargée sur le poste. HealthLog efface le zip et la
   base extraite à la fin de la tâche.

Ce que fait l'import : pas, calories actives et distance en un total par
jour (une seule appli par jour, la première de la liste de priorité de
Health Connect, sinon la plus grosse : pas de double comptage téléphone et
montre), sommeil, fréquence cardiaque, poids. Les enregistrements de
Withings présents dans l'export sont ignorés quand l'intégration Withings
est connectée. Réimporter le même fichier n'écrit rien (empreinte SHA-256) ;
un export plus récent n'ajoute que le neuf. Détail :
`docs/integrations/health-connect.md` de l'amont.
