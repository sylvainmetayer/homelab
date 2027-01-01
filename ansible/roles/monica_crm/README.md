# monica_crm

Monica (https://www.monicahq.com/), le CRM personnel, sur `crm.sylvain.cloud` :
la version en cours (6.x, image `ghcr.io/monicahq/monica:main-apache`),
installée d'après
<https://my.monicahq.com/docs/en/run-your-own-instance>. Elle a repris tous les
contacts de la Monica 3.7 (`crm.sylvain.dev`), supprimée le 26/12/2026 ; son
dépôt Borg `monica_v4` l'a été le 28/12/2026. Seuls les instantanés de la
Storage Box le gardent encore, jusqu'au 06/01/2027 environ.

## Ce qui tourne

Quatre conteneurs (`/opt/apps/monica_crm`, `dc@monica_crm`) :

| Conteneur | Rôle |
|---|---|
| `monica_crm` | Apache et PHP ; joue les migrations à chaque démarrage (`entrypoint.sh`) |
| `monica_crm_queue` | file d'attente (mails, imports, exports) |
| `monica_crm_cron` | tâches planifiées (rappels, ménage) |
| `monica_crm_db` | MariaDB, sur le réseau interne seulement |

L'image n'a qu'une étiquette, `main-apache`, qui suit la branche `main` : le
compose la fige par digest, Renovate propose chaque nouveau digest, jamais en
automerge. `main` n'est pas une version publiée et l'image joue ses migrations
au démarrage : avant de merger une montée, lancer une sauvegarde
(`sudo /root/.local/bin/borgmatic --config /etc/borgmatic.d/monica_crm.yaml create`) et relire les sources listées dans
`tofu/pangolin_config/path_bypass_images.json` (les chemins ouverts sans SSO).

`APP_KEY` et le mot de passe de la base sont dérivés de `app_secrets_seed`
(`defaults/main.yml`) : aucune clé SOPS.

## Premier démarrage

1. Appliquer `tofu/pangolin_config` (ressource, chemins, client Pocket ID),
   puis `ansible-playbook docker.yml --tags monica_crm`.
2. Dans Pocket ID, s'ajouter au groupe `monica-crm` (le mur Pangolin et le
   client OIDC le demandent tous les deux).
3. Ouvrir l'inscription (`MONICA_REGISTRATION_ENABLED=true` dans
   `templates/env.j2`, redéployer), puis `https://crm.sylvain.cloud` et créer le
   compte (mot de passe local : c'est l'accès de secours). Le mail de
   confirmation part par SMTP. Refermer l'inscription une fois le compte créé
   (voir plus bas).
4. Devenir administrateur de l'instance :
   `docker compose -f /opt/apps/monica_crm/compose.yaml exec monica_crm php artisan monica:make-administrator --email=<adresse>`
5. Relier Pocket ID au compte : réglages, sécurité, « Pocket ID ». Monica ne
   relie pas par e-mail : sans cette étape, le bouton Pocket ID de la page de
   connexion répond qu'un compte utilise déjà l'adresse.

L'inscription est fermée par le rôle (`MONICA_REGISTRATION_ENABLED=false`,
`templates/env.j2`) : pour une instance neuve ou pour ajouter quelqu'un du
foyer, la passer à `true` le temps de créer le compte, redéployer, puis la
refermer. Si l'inscription a déjà été fermée à la main dans
`/admin/configuration` (ancienne procédure), cette valeur en base l'emporte :
la rouvrir de là, ou la supprimer. Les réglages d'instance se décident dans `env.j2`, pas dans
`/admin/configuration` : une valeur saisie là est stockée en base et prend le
pas sur le `.env`.

## Connexion et secours

- Pocket ID : fournisseur OpenID Connect générique de Monica (`OIDC_*`, rappel
  `/sso/openidconnect/callback`, PKCE), rendu seulement quand les sorties
  `pocket_id_monica_crm_*` sont dans le state.
- Secours : le mot de passe local reste actif. Pocket ID en panne, on se
  connecte avec lui derrière le mur (compte interne Pangolin).

## Serveur MCP et API

Chemins ouverts dans Pangolin : `tofu/pangolin_config/website_monica_crm.tf`,
qui dit lesquels, pourquoi, et ce qui reste fermé.

- **Claude (web, mobile)** : connecteur personnalisé à l'URL de la sortie
  `monica_crm_mcp_client_access_tokens` (`connector_url` de `claude-ai` : elle
  porte le jeton Pangolin). Monica ouvre sa page d'accord dans le navigateur
  (derrière le SSO) ; « Allow ». La connexion se retire dans les réglages,
  sécurité, applications connectées.
- **Open WebUI** : jeton `openwebui` de la même sortie et OAuth, déclarés
  par le rôle `openwebui` (son README, « Outil Monica »).
- **Claude Code, scripts** : clé d'API Monica (réglages, sécurité, clés d'API)
  en `Authorization: Bearer`, plus les deux en-têtes Pangolin de la même
  sortie (`headers` de `claude-code`). Ces en-têtes passent le mur sur toute
  l'appli depuis la France et l'Allemagne, `/api/v1` compris.
- **Appli Android** : client Pangolin connecté sur le téléphone, puis
  l'adresse `https://crm.sylvain.cloud`. Une ressource privée du même nom
  (`pangolin_site_resource.monica_crm`, Admin seul) mène droit au conteneur ;
  sans le client, l'appli reçoit le 401 du mur SSO. Un appareil connecté voit
  donc Monica sans le mur, navigateur compris : reste la connexion de Monica.
- Auto-hébergée (`MONICA_SELF_HOSTED=true`), Monica ne limite pas le débit du
  MCP. Celui de l'API (60 requêtes par minute et par personne) est écrit en dur
  (`AppServiceProvider`, limiteur `api`) : un import en masse passe par le MCP
  ou par l'import de fichier (réglages, export et import), pas par l'API.

## Anniversaires dans l'agenda du téléphone

Monica sert un agenda CalDAV par coffre (« Nom du coffre · dates », en lecture
seule) et une liste de rappels. Tout `/dav` répond 404 tant que le drapeau
`carddav` de Monica est éteint, son état d'origine ; l'allumer une fois :
`docker compose -f /opt/apps/monica_crm/compose.yaml exec monica_crm php artisan monica:switch-flag carddav on --every-account`.

Dans DAVx5 : ajouter un compte, « Connexion avec une URL et un nom d'utilisateur », adresse
`https://crm.sylvain.cloud/dav/`, identifiant = le mail du compte Monica, mot
de passe = une clé d'API de Monica (réglages, sécurité, clés d'API ; « Personal
script », sans les champs sensibles), une clé par appareil. Cocher seulement
les agendas « · dates » voulus.

Le chemin `/dav/addressbooks` reste derrière le SSO, mais cela ne protège pas
les fiches d'une clé volée : Pangolin ne filtre ni le corps ni l'en-tête
`Destination`. Un `REPORT calendar-multiget` envoyé aux agendas lit les fiches
des contacts qui y ont une date (leur adresse se déduit des événements), et un
`COPY` avec `Destination` sur une fiche l'envoie à la corbeille (lu dans les
sources de Monica et de sabre/dav, non essayé). Téléphone perdu : supprimer sa
clé dans Monica.

## Sauvegarde

Borgmatic (`monica_crm`) : `./storage` (fichiers joints, clés `oauth-*.key`
qui signent les jetons des assistants), `compose.yaml`, `.env` (il porte
`APP_KEY`) et un dump MariaDB. Restauration : arrêter `dc@monica_crm`,
extraire, rejouer le dump dans `monica_crm_db`, redémarrer.
