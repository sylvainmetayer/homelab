# Accès sans le SSO : applis mobiles, flux, liens de partage

Toutes les ressources publiques de Pangolin sont derrière le SSO (le « mur » de connexion Pangolin), sauf trois : Betisier, Promptoramix et la démo de Flip Planning ([Ressources sans SSO](#ressources-sans-sso)). Or un téléphone qui synchronise ses contacts, une appli mobile, un assistant hébergé, un build sur Cloudflare ou un visiteur qui ouvre un lien de partage n'ont pas de session Pangolin. Ce document recense, appli par appli, ce qui passe **sans** le SSO, quel client s'en sert et ce qui protège le contenu derrière : le « mode mixte », navigateur derrière le SSO, clients non interactifs par des ouvertures étroites.

Il décrit `tofu/pangolin_config` au 2026-12-07 (listes de chemins relues ce jour contre `local.path_bypasses` et les `website_*.tf`). Le code fait foi : chaque liste est la `local.<app>_*_paths` de `website_<app>.tf`, avec en commentaire la vérification faite par l'appli pour chaque chemin ; la liste complète des ouvertures est écrite dans le test `path_bypasses_open_exactly_the_reviewed_paths` (`tofu/pangolin_config/tests/invariants.tftest.hcl`). Un chemin ajouté ou retiré là doit l'être ici aussi.

```mermaid
flowchart TD
  req([Requête sur une ressource publique]) --> bs{"Chemin avec un antislash ?"}
  bs -- oui --> drop1["DROP (priorité 1)"]
  bs -- non --> acc{"Règle ACCEPT de chemin ?<br/>(priorité 2 à 9)"}
  acc -- oui --> open["Servi sans SSO, de tout pays<br/>l'appli vérifie son secret"]
  acc -- non --> pass{"Règle PASS de chemin ?<br/>(priorité 3, 7)"}
  pass -- oui --> tok["Filtre pays sauté<br/>jeton d'accès Pangolin exigé"]
  pass -- non --> home{"IP de la maison ?<br/>(ACCEPT, priorité 9)"}
  home -- oui --> open2["Servi sans SSO"]
  home -- non --> ctry{"Pays FR, DE<br/>ou de voyage ?"}
  ctry -- non --> drop2["DROP (priorité 99)"]
  ctry -- oui --> sso["Mur SSO Pangolin<br/>puis Pocket ID"]
```

## L'ordre des règles

Badger (le middleware de Pangolin dans Traefik) lit les règles d'une
ressource par priorité croissante. La première qui correspond décide, et les
règles passent **avant** le SSO (`rules.tf`) :

| Priorité | Règle | Effet |
|---|---|---|
| 1 | `DROP` des chemins qui contiennent un `\` (`backslash_guard`), sur toute ressource qui a une règle de chemin | Pangolin ne normalise pas `\`, que Node change en `/` : `/shared/..\..\api/trips` passerait pour `/shared/*` |
| 2 à 9 | `ACCEPT` de chemin (`local.path_bypasses`, 2 à 6 aujourd'hui), les `PASS` de chemin (priorité 3 : `/mcp` de TREK et de Monica 6, Beszel, VictoriaLogs, le site `sylvain.dev`, la démo ; 7 pour Karakeep) | `ACCEPT` : servi tout de suite, **sans SSO et sans filtre pays**. `PASS` : saute les règles pays, garde l'authentification Pangolin |
| 9 (2 pour Dawarich) | `ACCEPT` de l'IP de la maison (`home_ip`, Immich, Dawarich, TREK) | toute la ressource, sans SSO, depuis la connexion de la maison |
| 10, 11 | `PASS` pays FR, DE | vers l'authentification (SSO) |
| 20 | `PASS` pays de voyage (`var.travel_countries`) | idem, jusqu'à la date de fin |
| 99 | `DROP` tous pays | refus |

Conséquence : un `ACCEPT` de chemin répond au **monde entier**. On ne peut pas
écrire « ce chemin, depuis la France seulement » : une règle ne porte que sur
un critère, et un `ACCEPT` placé derrière le `PASS` FR ne serait jamais
atteint. Ce qui protège ces chemins, c'est le secret de l'appli (jeton de
partage, mot de passe, clé d'API, signature), jamais Pangolin.

## Chemins ouverts sans SSO (`ACCEPT`)

| Appli (ressource) | Chemins publics | Client | Ce qui protège |
|---|---|---|---|
| Dawarich (`tracks.sylvain.cloud`) | `/s/*`, `/api/v1/shared/*`, `/cable`, `/shared/*`, `/api/v1/maps/hexagons`, `/assets/*`, `/maps_maplibre/*`, `/site.webmanifest`, `/favicon.ico` | lien de partage (trajet, trace, carte en direct), statistiques du mois partagées | UUID aléatoire, expiration, révocation, phrase magique facultative ; `/shared/...` : `sharing_uuid` et `public_accessible?`. `/cable` et `/api/v1/maps/hexagons` acceptent aussi la session Rails ou une clé d'API (déjà des identifiants complets du compte) |
| Flip Planning (`flip-planning.sylvain.cloud`) | `/mcp/*` | assistants hébergés (Claude, ChatGPT, Le Chat, Gemini) | clé partagée `PLANNING_MCP_API_KEY` (en-tête `X-Api-Key`), 401 sans elle |
| Flip Planning (`flip-planning.sylvain.cloud`) | `/auth/realms/planning/*`, `/auth/resources/*` (Keycloak) | l'appli elle-même (découverte du realm, clés, jetons, via le NAT de Pangolin), navigateurs, clients MCP hébergés (enregistrement dynamique, hors FR et DE) | la connexion et les politiques de client de Keycloak. Le realm `master` et la console d'admin (`/auth/admin`) restent derrière le SSO Pangolin, le PIN et le filtre pays |
| Demo Planning (`demo-planning.sylvain.dev`) | `/mcp/*` | idem | sa propre `PLANNING_MCP_API_KEY`, distincte de la production |
| Guestroll (`guestroll.sylvain.cloud`) | `/e/*`, `/g/*`, `/api/e/*`, `/api/g/*`, `/api/media/*`, `/api/messages/*/audio`, `/unsubscribe/*`, `/api/unsubscribe/*`, `/_next/static/*`, `/favicon.ico`, `/icon.svg`, `/apple-icon.png` | les invités d'un événement (QR code), les destinataires d'un lien de galerie et ceux d'un courriel (lien de désinscription), sans compte | le slug de l'événement (8 caractères au hasard, renouvelable) ou le jeton du lien, code d'accès en option ; chaque photo, vidéo ou message vocal revérifie le cookie de l'invité (404 sinon) ; désinscription : jeton signé, qui ne retire que cette adresse ; écritures vérifiées same-origin, et limitées en débit sauf la désinscription (note) |
| HealthLog (`sante.sylvain.cloud`) | `/api/withings/webhook/**` (un seul segment après `webhook/` : ni `/api/withings/webhook`, ni plus profond, ni le reste de `/api/withings/`) | serveurs de Withings : vérification de l'URL (HEAD/GET) puis une notification (POST) par mesure | secret de 64 caractères hexadécimaux dans le chemin (`WITHINGS_WEBHOOK_SECRET`), comparé à chaque verbe, 401 sinon, débit limité ; le corps ne fait que dire quoi aller chercher dans l'API Withings (note) |
| HealthLog, appli Android | `/api/version`, `/api/health-connect/pair`, `/api/health-connect/state`, `/api/health-connect/batch` (exacts) | HealthLog Sync, qui envoie les données de Health Connect | `/api/version` est publique et répond de tout pays (version et identifiant de build de HealthLog, canal, liste des fonctions : de quoi cibler une faille connue, rien sur l'utilisateur) ; `pair` : code à usage unique valable 10 minutes, essais limités par IP ; `state` et `batch` : jeton `Bearer` propre au téléphone, révoqué en le déconnectant dans HealthLog. `/api/health-connect/pairing` (création du code) reste derrière le SSO |
| HealthLog, boutons du rappel d'humeur | `/api/notifications/action/**` (un seul segment après `action/`) | appli ntfy du téléphone, quand on appuie sur un bouton de la notification | jeton signé (HMAC) dans le chemin, valable 6 heures, une réponse par rappel, débit limité ; il note une humeur et ne lit rien |
| HealthLog, OAuth du MCP | `/.well-known/oauth-protected-resource`, `/.well-known/oauth-authorization-server` (et leurs formes suffixées `/mcp`, auxquelles HealthLog répond par un 307 vers son `/auth/login`), `/api/mcp/oauth/register`, `/api/mcp/oauth/token` | serveurs des assistants (Claude.ai) et Open WebUI | documents de découverte statiques (404 sans `APP_URL`) ; `/api/mcp/oauth/register` sans état (identifiant de client signé, aucune écriture), limité en débit par IP ; ouverts même module MCP coupé ; `/api/mcp/oauth/token` exige le code PKCE S256 à usage unique, lié au client et à l'audience `/mcp`, ou le jeton de rafraîchissement. Reste derrière le SSO : `/api/mcp/oauth/authorize` (page d'accord), `/api/mcp/tokens`, `/api/mcp/connections` |
| Karakeep (`keep.sylvain.cloud`) | `/public/lists/*`, `/_next/static/*`, `/api/public/*`, `/api/trpc/publicBookmarks.getPublicBookmarksInList`, `/api/v1/rss/lists/*` | lien d'une liste publique, son flux RSS | liste marquée publique ; images et fichiers signés par le serveur, avec expiration (note) |
| Ardoise (`ardoise.sylvain.cloud`), MoneyBuster | `/status.php`, `/ocs/v2.php/cloud/capabilities`, `/ocs/v2.php/apps/cospend/*`, `/index.php/apps/cospend/api/ping`, `/index.php/avatar/*` (Ardoise répond 404 : sans ce chemin, MoneyBuster reçoit la page de connexion et plante); pour un projet rejoint par QR code, `/index.php/apps/cospend/api/projects/*`, `/index.php/apps/cospend/apiv2/projects/*/bills` (`local.ardoise_client_paths`) | appli Android MoneyBuster | HTTP Basic : identifiant et mot de passe d'appli créé sur `/compte` (stocké haché), 10 essais faux bloquent l'adresse dix minutes ; par QR code, le jeton du lien d'invité, pour saisir des dépenses au plus |
| Ardoise, son appli Android | `/api/v1/*` (`local.ardoise_api_paths`) | l'appli Android d'Ardoise (à venir), qui n'a pas de session Pangolin | jeton `Bearer` sur chaque route : mot de passe d'appli (stocké haché) ou jeton d'un lien d'invité sans mot de passe (saisie au plus), essais faux limités par adresse. Deux routes sans jeton : `GET /api/v1/auth` (nom de l'émetteur et du client OIDC) et `POST /api/v1/auth/oidc`, qui échange chez Pocket ID un code PKCE du client `ardoise-android` (groupe `ardoise`) contre un mot de passe d'appli |
| Ardoise, invités | `/i/*`, `/static/*` (`local.ardoise_guest_paths`) | la personne qui reçoit son lien d'invité : lecture, ou saisie de dépenses | jeton du lien (128 bits), un par personne, retirable dans les réglages du projet ; jetons inconnus limités par adresse |
| Monica 6 (`crm.sylvain.cloud`), OAuth du MCP | `/.well-known/oauth-protected-resource/mcp`, `/.well-known/oauth-protected-resource`, `/.well-known/oauth-authorization-server`, `/.well-known/oauth-authorization-server/mcp`, `/oauth/register`, `/oauth/token` | serveurs des assistants (Claude.ai…) | documents de découverte statiques ; `/oauth/register` n'écrit qu'une fiche de client (Monica n'a pas d'écran pour la créer avant), sans effet tant qu'une personne connectée ne l'a pas acceptée ; `/oauth/token` exige le code PKCE ou le jeton de rafraîchissement ; débits limités par Monica. Restent derrière le SSO : `/oauth/authorize` (page d'accord), `/oauth/revoke`, `/api/v1`, `/dav/addressbooks` |
| Monica 6, agenda des dates | `/dav` (exact), `/dav/principals/*`, `/dav/calendars/*` (`local.monica_crm_calendar_paths`) | DAVx5, pour les anniversaires dans l'agenda du téléphone | clé d'API de Monica en mot de passe sur chaque requête (401 sinon), débit limité à 60 requêtes par minute une fois la clé acceptée (les 401 ne sont pas comptés) ; agendas en lecture seule. Le chemin du carnet d'adresses n'est pas ouvert, mais une clé volée lit tout de même, par `REPORT`, les fiches des contacts ayant une date (adresse déduite des événements) et peut les envoyer à la corbeille par `COPY` et son en-tête `Destination` |
| Nextcloud (`sylvain.cloud`, l'apex), clients | `/status.php`, `/index.php/204`, `/remote.php/*`, `/ocs/v1.php/*`, `/ocs/v2.php/*`, `/index.php/login/v2` (exact), `/login/v2/poll`, `/index.php/login/v2/poll`, `/index.php/core/wipe/*`, `/index.php/core/preview`, `/index.php/core/preview.png`, `/index.php/apps/files_trashbin/preview`, `/index.php/apps/files_versions/preview`, `/index.php/apps/files/api/v1/thumbnail/*`, `/index.php/apps/cospend/api-priv/*`, `/index.php/apps/cospend/api/ping` (exact), `/.well-known/caldav`, `/.well-known/carddav` (`local.nextcloud_client_paths`) | clients de synchronisation (bureau, Android, iOS), DAVx5, Thunderbird, appli Android Cospend | mot de passe d'application seulement sur DAV, OCS et les routes de Cospend (`token_auth_enforced`, rôle `nextcloud`) ; la moitié navigateur du login flow v2, le formulaire de connexion et les réglages restent derrière le SSO. Tout OCS est ouvert : un mot de passe d'application administrateur y atteint aussi l'API de provisioning |
| Nextcloud, partages | `/s/*`, `/public.php/*`, l'API et les aperçus de `files_sharing`, theming, `/dist/*`, les dossiers statiques de `/core`, les fichiers statiques des applis (`/apps/*/js/*`… et `/custom_apps`), `/csrftoken`, la visionneuse PDF, les points publics de Text (`local.nextcloud_share_paths`, liste complète dans le test) | visiteur d'un lien de partage public | jeton aléatoire du partage, mot de passe et expiration facultatifs, vérifiés par `files_sharing` (note) |
| Enclosed (`pwpush.sylvain.cloud`) | `/0*`, `/assets/*`, `/api/notes/0*`, `/api/notes/0*/exists` (`local.enclosed_read_paths`) | le destinataire d'une note : lecture seule, par le lien reçu | identifiant de la note (ULID en minuscules, qui commence par `0`) et clé de déchiffrement dans le fragment du lien ; une note se détruit à sa première lecture. La création (`/`, `POST /api/notes`) reste derrière le SSO : un `*` seul entre deux `/` aurait aussi ouvert `/api/notes`, d'où `0*` |
| Open WebUI (`openwebui.sylvain.cloud`), conversation partagée | `/s/*-*`, `/_app/*`, `/static/*`, `/assets/*`, `/manifest.json`, `/api/config`, `/api/v1/chats/share/*-*` (`local.openwebui_share_paths`) | la personne qui reçoit le lien `/s/<id>` d'une conversation : lecture seule | identifiant du partage (UUID) ; Open WebUI ne répond sans compte que si le partage est ouvert à tous, compte ou non (audience `anyone`), 401 sinon. Les fichiers joints et les avatars demandent un compte : non ouverts, ils manquent sur la page. `*-*` : un seul segment, pour ne pas ouvrir `/api/v1/chats/share/all` |
| ntfy (`ntfy.sylvain.cloud`) | `/`, `/uptime-kuma`, `/scripts`, `/github`, `/canary`, `/healthlog`, `/mediamanager`, `/guestroll`, `/ardoise`, `/fraicheur`, `/*/json`, `/*/ws`, `/*/auth` | appli ntfy du téléphone (abonnements) ; publieurs : Uptime Kuma, scripts des hôtes, CI GitHub, webhook Canarytokens.org, HealthLog, MediaManager, Guestroll, Ardoise, Fraîcheur, chacun sur son topic | comptes de ntfy : rien sans authentification (`auth-default-access: deny-all`), le téléphone sous le compte `sylvain`, chaque producteur avec un jeton en écriture seule sur son topic. L'interface web reste derrière le SSO |
| OpenPost (`posts.sylvain.cloud`) | `/media/*` (`local.openpost_media_paths`) | serveurs d'Instagram, Threads, Facebook et TikTok, qui vont chercher le média à l'URL reçue | l'autorisation d'OpenPost derrière : session ou jeton de l'espace de travail, ou lien signé par le serveur (`sig` et `exp`, HMAC), 401 sinon. Le reste de la ressource reste derrière le SSO et le filtre pays |
| Popote (`popote.sylvain.cloud`), agenda | `/agenda/*.ics` (`local.popote_calendar_paths`) | l'agenda du téléphone, qui s'y abonne depuis ses serveurs | secret de 128 bits dans l'adresse, 404 sans lui ; il se change et s'arrête en bas de la page des repas : qui a l'adresse lit les plats prévus, sans prénom, absence ni allergie |
| Fraîcheur (`maison.sylvain.cloud`), boutons des notifications | `/c/*` (`local.fraicheur_answer_paths`) | appli ntfy du téléphone, quand on appuie sur « Fait » ou « Pas cette fois » | jeton de 128 bits dans l'adresse, un par annonce, valable une semaine, 404 sans lui : qui a l'adresse lit cette annonce (les gestes conseillés, avec le nom des pièces) et y répond, rien d'autre |
| Promptoramix (`promptoramix.sylvain.cloud`) | `/coup` et `/health` seulement (le reste : DROP) | fonctions edge Supabase du tournoi Linkx, sans plage d'IP fixe | signature HMAC de chaque POST (`LINKX_SECRET`) ; `/health` ne révèle rien. Pangolin ne filtre pas la méthode HTTP. Plus aucune ouverture d'appli entière |
| TREK (`travels.sylvain.cloud`), OAuth du MCP | `/.well-known/oauth-protected-resource/mcp`, `/.well-known/oauth-protected-resource`, `/.well-known/oauth-authorization-server`, `/.well-known/oauth-authorization-server/mcp`, `/.well-known/openid-configuration`, `/mcp/.well-known/oauth-protected-resource`, `/mcp/.well-known/oauth-authorization-server`, `/mcp/.well-known/openid-configuration`, `/oauth/token` | serveurs des assistants (Claude.ai…) | documents de découverte statiques ; `/oauth/token` exige le code PKCE ou le jeton de rafraîchissement plus le secret du client, débit limité par TREK. Restent derrière le SSO : `/oauth/authorize`, `/oauth/consent`, `/oauth/register`, `/oauth/revoke`, `/oauth/userinfo` |
| TREK, partages | `/assets/*`, `/theme-boot.js`, `/shell-guard.js`, `/icons/icon.svg`, `/icons/icon-white.svg`, `/icons/apple-touch-icon-180x180.png`, `/shared/*`, `/api/shared/*`, `/public/journey/*`, `/api/public/journey/*`, `/uploads/covers/*`, `/uploads/places/*` | lien de partage d'un voyage, album de voyage | jeton de 24 octets aléatoires (voyage : 90 jours ; album : sans expiration, révoqué en le supprimant), vérifié à chaque requête (note) |
| TREK, agenda | `/api/feed/user/*.ics` | l'agenda Infomaniak, qui s'y abonne depuis ses serveurs | jeton dans l'adresse (UUID aléatoire, sans expiration, renouvelable ou désactivable dans TREK) : qui a l'adresse lit les voyages non archivés, sauf ceux finis depuis plus de 90 jours, réservations comprises. `/api/feed/user/token` et les flux d'un seul voyage restent derrière le SSO |
| Wishlist (`cadeaux.sylvain.cloud`) | `/lists/*`, `/_app/*`, `/fonts/*`, `/api/assets/*`, `/api/users/public`, `/api/lists/*/items/*/claims` | la famille, par un lien de liste publique envoyé par message | liste publique (l'administrateur du groupe l'autorise), réservation refusée (404) sur une liste non publique (note) |

Notes :

- **Guestroll** : `/admin` et `/api/admin/*` restent derrière le SSO 
- **HealthLog** : Le callback OAuth et toute l'appli restent derrière le SSO 
- **Karakeep** : RSS d'une liste privée seulement avec son `rssToken`. La procédure tRPC est écrite en entier : `publicBookmarks.*` laissait passer un lot tRPC avec `apiKeys.exchange` 
- **Nextcloud, partages** : `/apps/*/js/*` et ses voisins valent pour tout chemin de `/apps` qui contient un segment `js` (`css`, `img`, `l10n`) : sans SSO, mais pas sans l'authentification de Nextcloud. `/core/*` n'est jamais ouvert en entier (`/core/ajax/update.php`) 
- **TREK, partages** : `/uploads/covers/*` et `/uploads/places/*` n'ont **aucun** jeton : le nom de fichier (UUID) suffit, et une URL déjà donnée répond encore après la révocation du partage 
- **Wishlist** : `/lists/create` et la gestion des listes redirigent vers la connexion. Les images (`/api/assets/*`) sont servies sans contrôle : noms `<slug>-<horodatage>.webp`. `/api/users/public` crée un invité sans session ni accès 

## Chemins qui gardent l'authentification Pangolin (`PASS` + jeton d'accès)

Un `PASS` saute les règles pays mais laisse la requête aller à
l'authentification de Pangolin : une session SSO, ou un **jeton d'accès** de
la ressource (`pangolin_resource_access_token`), envoyé en en-têtes
`P-Access-Token-Id` / `P-Access-Token` ou dans l'URL (`?p_token=<id>.<jeton>`).

| Appli | Chemin | Client, jeton | Puis, côté appli |
|---|---|---|---|
| TREK | `/mcp` (exact, priorité 3) | assistants : jetons `claude-ai` (dans l'URL du connecteur, Claude.ai n'envoie pas d'en-tête) et `claude-code` (`tofu output -json trek_mcp_client_access_tokens`) | jeton OAuth de TREK. Depuis la maison aussi, le jeton Pangolin est exigé : le `PASS` passe avant l'`ACCEPT` de l'IP |
| Monica 6 (`crm.sylvain.cloud`) | `/mcp` (exact, priorité 3) | assistants : jetons `claude-ai` (dans l'URL du connecteur), `claude-code` et `openwebui` (dans l'URL de la connexion d'Open WebUI, rôle `openwebui`) (`tofu output -json monica_crm_mcp_client_access_tokens`) | jeton OAuth ou clé d'API de Monica |
| HealthLog (`sante.sylvain.cloud`) | `/mcp` (exact, priorité 3) | assistants : jetons `claude-ai` (dans l'URL du connecteur) et `openwebui` (dans l'URL de la connexion d'Open WebUI, rôle `openwebui`) (`tofu output -json healthlog_mcp_client_access_tokens`) | jeton `hlk_` de HealthLog obtenu par OAuth (`health:read`, `health:write` : ajout seul), module MCP allumé pour le compte |
| Beszel (`monitoring.sylvain.cloud`) | `/api/beszel/agent-connect` (exact, priorité 3) | agents de Pangolin, de flip et du VPS de la démo, un jeton par agent (`beszel_agent_hub_headers`) | jeton de l'agent (`X-Token`), puis son empreinte, figée à la première connexion. Les agents du LAN passent par le port publié sur la VM docker, pas par Pangolin |
| VictoriaLogs (`logs.sylvain.cloud`) | `/insert/jsonline` (exact, priorité 3) | agents Vector de Pangolin, de flip et du VPS de la démo, un jeton par agent (`log_agent_access_tokens`) | compte vmauth de l'agent, en écriture seule sur ce chemin. Les agents du LAN passent par le port publié sur la VM docker, pas par Pangolin |
| TREK, Dawarich, FreshRSS, Karakeep (build de `sylvain.dev` ; Gazette lit aussi `/api/v1/trips` de TREK, avec son propre jeton) | TREK `/api/v1/stats`, `/api/v1/trips`, `/api/v1/trips/**` ; Dawarich `/api/v1/stats`, `/api/v1/countries/visited` ; FreshRSS `/api/query.php` ; Karakeep `/api/v1/lists/<id>/bookmarks` (priorité 7, créé seulement quand `SITE_KARAKEEP_LIST_ID` existe) | le build du site `sylvain.dev` sur Cloudflare Pages (hors FR et DE), un jeton par appli (sorties `trek_site_build_access_token`, `dawarich_site_build_access_token`, `rss_site_build_access_token`, `karakeep_site_build`) | clé d'API de l'appli (TREK : portées `stats`, `trips`, `places` ; FreshRSS : jeton de requête `t=`) ; chemins exacts, sans joker ([tofu/site/README.md](../tofu/site/README.md)). Dawarich et Karakeep n'ont pas de clé à portée : elle ouvre tout le compte, d'où ces chemins exacts seuls |
| Demo Planning (`demo-planning.sylvain.dev`) | `/*` (`demo_planning_worldwide`, priorité 3) | tout visiteur, de tout pays | aucune authentification Pangolin (la ressource n'a pas de SSO) : le `PASS` ne sert qu'à sauter le filtre pays ([ADR 0038](adr/0038-demo-planning-publique.md)) |

Sans règle de chemin, d'autres clients passent le SSO avec un jeton d'accès,
mais **restent soumis au filtre pays** (FR, DE et les pays de voyage) :

- Karakeep : appli mobile, extension du navigateur et serveur MCP, un jeton
  chacun (`tofu output -json karakeep_client_access_tokens`), puis la clé
  d'API de Karakeep. Toute l'API, tRPC compris, reste derrière le SSO et le
  filtre pays : en voyage hors de ces pays, l'appli mobile est refusée.
- Papra : deux clients, un jeton chacun (`tofu output -json
  papra_client_access_tokens` dans `tofu/pangolin_config`) : `mobile`, l'appli
  mobile officielle, et `claude-code`, le serveur MCP local de Claude Code
  (`scripts/papra-mcp`, jeton en en-têtes `P-Access-Token-Id` et
  `P-Access-Token`, puis une clé d'API de Papra).
  Dans l'appli (1.1.0 ou plus), écran du serveur : « Auto-hébergement »,
  serveur `https://papra.sylvain.cloud`, puis « En-têtes personnalisés »
  (« Custom headers » en anglais) `P-Access-Token-Id` et `P-Access-Token`
  avec les valeurs de la sortie ; ensuite le compte Papra. Aucun chemin ouvert : toute l'API
  reste derrière le SSO et le filtre pays.
- Immich : appli mobile, un jeton par appareil (`mobile`, lu avec
  `tofu output -json immich_client_access_tokens` dans `tofu/pangolin_config`),
  saisi dans Paramètres → Avancé → En-têtes de proxy personnalisés
  (`P-Access-Token-Id` et `P-Access-Token`), puis la connexion Immich. Le
  jeton passe aussi le code PIN Pangolin de la ressource. Aucun chemin ouvert :
  hors de la maison, toute la ressource reste derrière le SSO et le filtre
  pays (en voyage hors de ces pays, l'appli est refusée).
- Homebox : serveur MCP local de Claude Code (`scripts/homebox-mcp`), un
  jeton (`claude-code`, lu avec `tofu output -json homebox_client_access_tokens`
  dans `tofu/pangolin_config`), envoyé en en-têtes `P-Access-Token-Id` et
  `P-Access-Token`, puis la clé d'API de Homebox. Aucun chemin ouvert : la
  ressource reste derrière le SSO et le filtre pays.
- OpenPost : appli mobile Android, un jeton par appareil (`android`, lu avec
  `tofu output -json openpost_client_access_tokens` dans
  `tofu/pangolin_config`), saisi dans les en-têtes de proxy de l'appli
  (`P-Access-Token-Id` et `P-Access-Token`), puis le login d'OpenPost. Seul
  `/media/*` est ouvert (`openpost_media_paths`) : le reste de la ressource
  reste derrière le SSO et le filtre pays.
- Open WebUI : appli Android Conduit, un jeton par appareil (`android`, lu
  avec `tofu output -json openwebui_client_access_tokens` dans
  `tofu/pangolin_config`), saisi dans les en-têtes personnalisés à l'ajout du
  serveur (`P-Access-Token-Id` et `P-Access-Token`), puis la connexion
  d'Open WebUI par e-mail et mot de passe (un compte né par Pocket ID se
  pose d'abord un mot de passe, README du rôle `openwebui`). Seuls les
  chemins d'une conversation partagée à tous sont ouverts
  (`openwebui_share_paths`, tableau plus haut) : le reste de la ressource
  reste derrière le SSO et le filtre pays.
- Grocy, serveur MCP local de Claude Code (`scripts/grocy-mcp`) : un jeton
  (`claude-code`, lu avec `tofu output -json grocy_client_access_tokens`
  dans `tofu/pangolin_config`), envoyé en en-têtes `P-Access-Token-Id` et
  `P-Access-Token`, puis une clé d'API de Grocy. Distinct de l'accès de
  l'appli Android ci-dessous (autre mécanisme, autre révocation).
- Grocy : l'appli Android (patzly/grocy-android) n'envoie pas d'en-tête
  personnalisé, donc pas de jeton d'accès. Elle passe par
  l'**authentification par en-tête** de Pangolin
  (`pangolin_resource_header_auth.grocy_mobile`, `website_grocy.tf`) :
  identifiants HTTP Basic écrits dans l'URL du serveur, que l'appli
  transforme en en-tête `Authorization: Basic`. URL lue avec
  `tofu output -raw grocy_mobile_server_url` dans `tofu/pangolin_config`
  (`https://mobile:<mot de passe>@grocy.sylvain.cloud`), à saisir comme
  serveur dans l'appli, puis une clé d'API de Grocy (Paramètres > Gérer les
  clés d'API). Aucun chemin ouvert : toute la ressource reste derrière le
  filtre pays, et les navigateurs gardent la page de connexion du SSO
  (`extended_compatibility = false`).
- HealthLog (`sante.sylvain.cloud`) : aucun jeton pour les personnes ; les
  seuls sont ceux du MCP, `claude-ai` et `openwebui` (plus haut). La PWA du téléphone
  passe le SSO dans le navigateur, comme le poste, puis le login de
  HealthLog : un navigateur n'envoie pas les en-têtes `P-Access-Token-*`, et
  `?p_token=` ne poserait que le même cookie de session. Le callback OAuth
  de Withings passe le SSO (navigation du navigateur, cookie
  `SameSite=Lax`) ; seules ses notifications serveur à serveur ont un chemin
  ouvert (tableau plus haut ; `ansible/roles/healthlog/README.md`,
  « Accès »).
- Les sondes Uptime Kuma (`Healthcheck <appli>`) : un jeton par appli
  surveillée (`pangolin_resource_access_token.healthcheck`, `websites.tf`).

## Ressources sans SSO

Le test `every_public_resource_applies_its_rules` épingle ces trois-là comme
les seules. Les règles pays s'y appliquent quand même (`apply_rules = true`
partout), sauf là où une règle de chemin les lève.

| Ressource | Client | Ce qui protège |
|---|---|---|
| Betisier (`betisier.sylvain.dev`) | navigateur (appli de TP, publique) | l'appli elle-même ; FR et DE seulement |
| Promptoramix | serveurs du tournoi | HMAC ; ses `ACCEPT` de `/coup` et `/health` lèvent aussi le filtre pays, le reste est refusé (`promptoramix_drop`, priorité 3) |
| Demo Planning (`demo-planning.sylvain.dev`) | navigateur, tout visiteur | le mode démo de l'appli, base remise au dump de référence toutes les 30 min, sortie filtrée sur l'hôte ([ADR 0038](adr/0038-demo-planning-publique.md)) ; un `PASS` de `/*` en priorité 3 (`demo_planning_worldwide`) saute le filtre pays : ouverte à tous les pays |

La passerelle IA `ia.sylvain.cloud` (mode `inference`) est à part : Pangolin n'y
accepte aucune règle (ni pays ni chemin), l'accès se fait par des clés
virtuelles à budget sur 30 jours glissants (`local.unruled_resources`).

### Pocket ID : hors Pangolin, et sans effet sur ces clients

`id.sylvain.cloud` (le fournisseur d'identité,
[ADR 0030](adr/0030-pocket-id-fournisseur-identite-pilote.md)) n'est **pas** une
ressource Pangolin : un routeur Traefik direct du rôle `pangolin`, donc hors de
ce tableau, des règles pays et de tout chemin ouvert de ce document. Il est
joignable du monde entier (un passkey se présente de n'importe où ; en voyage,
aucun pays à déclarer pour lui). Ce que ça change pour les clients : **rien**.
Les applis mobiles ci-dessus passent par des jetons d'accès Pangolin, des
en-têtes, des mots de passe d'application ou des chemins ouverts, jamais par
la page de login du mur, qui saute désormais vers Pocket ID (les comptes
internes se connectent par le tableau de bord) ; aucun jeton ni chemin n'est
ajouté ou retiré. Seul le login du navigateur a changé (PWA comprises) ;
les en-têtes `P-Access-Token-*`, les clés d'API et les chemins ouverts ne
bougent pas. Homebox n'a pas d'appli mobile ; son compte local
reste.

## L'IP de la maison

`ACCEPT` de `home_ip` (clé de `secrets/secrets.sops.yaml`) en priorité 9 sur
Immich et TREK, 2 sur Dawarich (devant les deux `PASS` du site, que sa carte appelle aussi) : depuis la maison,
toute la ressource répond sans SSO, et sans le code PIN Pangolin d'Immich
(`pangolin_resource_pincode.immich`). C'est ce qui fait marcher l'appli
mobile d'Immich sur le Wi-Fi de la maison, et l'envoi de positions de
Dawarich (Overland, OwnTracks…), qui n'ouvre aucun chemin au monde. Dehors,
l'appli mobile d'Immich passe par son jeton d'accès (voir plus haut, « Chemins
qui gardent l'authentification Pangolin »).

Ce que ça fait confiance : tout appareil derrière la box (Wi-Fi invité
compris), et l'adresse plutôt que la maison. Si l'opérateur réattribue l'IP,
le nouveau titulaire a le même accès jusqu'à ce que `home_ip` soit mis à jour
**et** `pangolin_config` appliqué (rien ne l'applique tout seul).

## Pays de voyage

En voyage, les ressources derrière le SSO refusent le pays (DROP 99) avant
même la page de connexion. Pour l'ouvrir : ajouter le pays et sa date de fin
à `travel_countries` (`tofu/pangolin_config/variables.tf`, code ISO en
majuscules, date RFC 3339 UTC), puis `tofu apply` dans
`tofu/pangolin_config`. Il prend la priorité 20 sur **toutes** les
ressources. Le premier apply après la date le referme, et le `check
"travel_countries_stale"` demande alors de retirer l'entrée. Rien n'applique
`pangolin_config` à heure fixe : le pays reste ouvert jusqu'au prochain apply
après la date. Aucun pays de voyage ouvert aujourd'hui.

Les `ACCEPT` de chemin n'en ont pas besoin, ils répondent déjà de partout.

## Avec le client Pangolin

Hors de ces règles publiques, le client Pangolin (appli mobile ou de bureau)
ouvre les ressources **privées** (`private_resources.tf`), à qui y a droit :
Jellyfin (`https://media.sylvain.cloud`, rôle `jellyfin`), HolyArrs à
l'essai (`https://holyarrs.sylvain.cloud`, rôle `mediamanager-admin`), l'interface du NAS
(`https://nas.sylvain.cloud:8443`) et son port 9999 (`nas-internal.sylvain.cloud`),
l'interface de la box
(`bbox-internal.sylvain.cloud`), celle de l'imprimante (`print.sylvain.cloud`)
et les accès d'administration (`pi.internal`, `docker-apps.internal`,
`pve.internal`, `flip.internal`).
Rien de tout ça n'est public. Voir [architecture.md](architecture.md).

## SSH depuis le téléphone (ConnectBot)

ConnectBot (Android) a sa propre clé, `keys/android.pub` (ED25519,
`SHA256:H6gtq2yQ…zow`), posée en exclusif par `00-setup.yaml` sur les hôtes
qu'il cible. Une fiche par hôte, utilisateur `sylvain`, port 22 :

| Fiche | Adresse | Dehors |
|---|---|---|
| pangolin | `pangolin.sylvain.cloud` | direct (IP publique) : le premier à ouvrir si le reste ne répond plus |
| docker | `docker-apps.internal` | client Pangolin (à la maison : `192.168.1.216`) |
| pi | `pi.internal` | client Pangolin (à la maison : `192.168.1.96`) |
| newt-lxc | `192.168.1.200` | à la maison seulement, client Pangolin coupé : sa ressource `dns.internal` route `192.168.1.200` par le tunnel en TCP 53 seul |
| flip | `flip.internal` | client Pangolin |

- `flip.internal` passe par le Newt de flip : depuis cette session, ne jamais
  redémarrer `newt` ni Docker, la connexion tomberait avec. Newt de flip en
  panne : le rebond par Pangolin depuis le poste (`mise run ssh_flip`), puis
  la console Hetzner ([runbooks/flip-injoignable.md](runbooks/flip-injoignable.md)).
- Le NAS (`nas.sylvain.cloud`, port 22) et Proxmox (`pve.internal`) n'ont pas
  la clé ConnectBot : `00-setup.yaml` ne les vise pas.
- Le sshd durci accepte ConnectBot (tableau des clients dans
  [runbooks/ssh-refuse-apres-durcissement.md](runbooks/ssh-refuse-apres-durcissement.md)).

## Ajouter une ouverture

Toujours la plus étroite possible : un chemin exact plutôt qu'un préfixe,
jamais une appli entière.

1. **Lire les routes** dans les sources de l'appli, à la version épinglée
   par son compose : chaque chemin que le client appelle vraiment, et pour
   chacun la vérification que fait l'appli (jeton, signature, mot de passe).
   Ce qui ne vérifie rien n'est ouvert que s'il ne sert rien de privé.
2. **Déclarer** dans `website_<app>.tf` une
   `local.<app>_<usage>_paths = { "<chemin>" = <priorité> }`, priorité entre
   2 et 9 (des règles d'une même ressource à la même priorité doivent avoir
   la même action : test `tied_rules_share_their_action`), un commentaire par chemin avec la vérification de l'appli et la
   version lue. Un `*` final couvre aussi le chemin sans lui (`/mcp/*`
   couvre `/mcp`). Ajouter l'entrée à `local.path_bypasses` (`rules.tf`),
   clé = nom de la ressource Pangolin : la règle `path_bypass` et la garde
   antislash en découlent.
3. **Épingler la version relue** dans
   `tofu/pangolin_config/path_bypass_images.json` (`image`, `version`,
   `compose`, `paths`, `reread` : les sources à relire, `releases`). Une
   image à nous (planning-equipes, promptoramix) n'y va pas : elle s'ajoute
   aux exemptions du test `path_bypasses_follow_their_image`.
4. **Mettre à jour les tests** : la liste de
   `path_bypasses_open_exactly_the_reviewed_paths`. Puis
   `mise run tofu-test` (ou `tofu test` dans `tofu/pangolin_config`).
5. **PR**, puis `mise run tofu pangolin_config plan` et `apply` (pas
   `mise run plan-pangolin`, qui vise `tofu/pangolin`) : c'est Sylvain qui applique.
   Mettre ce document à jour dans la même PR.

Un client qui doit garder l'authentification Pangolin (un serveur, un
agent) prend un `PASS` plutôt qu'un `ACCEPT` : une
`pangolin_resource_rule` à part avec son `pangolin_resource_access_token`,
ajoutée à `local.declared_extra_rules` et `local.standalone_path_rule_resources`
(`rules.tf`), sur le modèle de `trek_mcp` ou `beszel_agent_connect`. Un
`PASS` n'entre pas dans `path_bypass_images.json` : une route déplacée
couperait le client, elle n'ouvrirait rien.

**À chaque montée de version** d'une image de `path_bypass_images.json`,
Renovate monte le fichier en même temps que le compose (même `depName`), et
la PR ne fusionne jamais seule (`automerge: false` sur ce fichier, dernière
règle de `renovate.json`) ; une note dans sa description le rappelle. Avant
de merger, lire les notes de version (`releases`) et les sources listées
dans `reread` de l'entrée de l'appli ; si une route ouverte a bougé, corriger
les `_paths` de l'appli dans la même PR.
