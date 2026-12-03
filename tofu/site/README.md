# tofu/site

Infra du site personnel [sylvain.dev](https://sylvain.dev) (code : dépôt `sylvainmetayer/site`, Eleventy + Sveltia CMS), migré de Netlify vers Cloudflare Pages sur le modèle de [`tofu/ref`](../ref/README.md).

| Ressource | Rôle |
|---|---|
| `data.github_repository.site` | Dépôt existant, lu seulement (pas géré ici) |
| `github_app_installation_repository.cloudflare` | Accès de l'app GitHub Cloudflare au dépôt (si `cloudflare_github_installation_id` est renseigné) |
| `github_actions_secret.pages_deploy_hook` | Secret `CLOUDFLARE_PAGES_DEPLOY_HOOK` du dépôt site, pour le build quotidien (si `SITE_PAGES_DEPLOY_HOOK` est dans `secrets/secrets.sops.yaml`) |
| `github_actions_secret.sonar_token` | Secret `SONAR_TOKEN` du dépôt site, pour le workflow SonarCloud (si `SITE_SONAR_TOKEN` est dans `secrets/secrets.sops.yaml`) |
| `github_actions_variable.mastodon_instance`, `.bluesky_handle` | Variables `MASTODON_INSTANCE` et `BLUESKY_HANDLE` du dépôt site, pour le workflow *Syndicate* (publiques, toujours déclarées) |
| `github_actions_secret.mastodon_token`, `.bluesky_app_password` | Secrets `MASTODON_TOKEN` et `BLUESKY_APP_PASSWORD` du dépôt site, pour le workflow *Syndicate* (si `SITE_MASTODON_TOKEN`, `SITE_BLUESKY_APP_PASSWORD` sont dans `secrets/secrets.sops.yaml`) |
| `check.daily_build_deploy_hook` | Avertit au plan si `SITE_PAGES_DEPLOY_HOOK` manque (Daily Build en échec) |
| `cloudflare_pages_project.site` | Projet `sylvain-dev` : build `npm run production` → `dist`, déploiement à chaque push, previews sur les branches. Le site déduit `ELEVENTY_ENV` de `CF_PAGES_BRANCH`. Variables, en production seulement : `WEBMENTION_IO_TOKEN` (si `SITE_WEBMENTION_IO_TOKEN` est dans `secrets/secrets.sops.yaml`), et `CF_ANALYTICS_TOKEN`, `CF_ACCOUNT_ID`, `CF_ANALYTICS_SITE_TAG` pour la liste « les plus lus » (si `SITE_CF_ANALYTICS_TOKEN`, un jeton Account Analytics: Read, y est) |
| `cloudflare_pages_domain.site` | Domaine personnalisé `www.sylvain.dev` |
| `cloudflare_web_analytics_site.site` | Site Web Analytics existant, importé (même jeton, historique conservé) ; jeton en sortie `web_analytics_token` |
| `ovh_domain_zone_record.atproto` | TXT `_atproto` → `did=<DID>`, pour le handle Bluesky `@sylvain.dev` (si la variable `bluesky_did` est renseignée : en valeur par défaut dans `variables.tf`, un DID est public ; passée en `-var`, l'apply suivant sans elle supprime l'enregistrement) |
| `ovh_domain_zone_record.www` | CNAME `www` → `<projet>.pages.dev` (prime sur le joker `*.sylvain.dev` de `tofu/dns`) |
| `ovh_domain_zone_record.bing_verification` | CNAME `<code>` (sous l'apex : Bing connaît le site comme `sylvain.dev`) → `verify.bing.com`, vérification du site dans Bing Webmaster Tools |

L'enregistrement A de l'apex `sylvain.dev` vers Pangolin n'est pas ici mais dans `tofu/dns/pangolin.tf`, à côté du joker (`ovh_domain_zone_record.sylvain_dev_root`, variable `sylvain_dev_apex_to_pangolin`).

## Pourquoi www et une redirection

Cloudflare Pages n'accepte un domaine apex que si la zone DNS est chez Cloudflare. La zone `sylvain.dev` reste chez OVH (joker Pangolin, `ref`, TXT…), donc :

- le site est servi sur `www.sylvain.dev`, par un CNAME comme `ref.sylvain.dev` ;
- l'apex `sylvain.dev` pointe vers Pangolin, qui répond par une redirection permanente vers `https://www.sylvain.dev` en gardant le chemin (`pangolin_redirect` dans `tofu/pangolin_config/redirects.tf`) ;
- sur l'apex, `/service-worker.js` n'est pas redirigé : Traefik sert à la place `/service-worker-retired.js` de www, qui désinstalle le service worker cache-first de l'ancien site. Un navigateur refuse de mettre à jour un service worker derrière une redirection, l'ancien resterait actif et servirait son cache.

Le certificat de l'apex est obtenu par Let's Encrypt (défi HTTP) : il faut que l'apex pointe déjà vers Pangolin quand Traefik charge le routeur (étape 5).

## Prérequis

Les mêmes que [`tofu/ref`](../ref/README.md#prérequis) :

1. `CLOUDFLARE_API_TOKEN` et `CLOUDFLARE_ACCOUNT_ID` dans `secrets/secrets.sops.yaml` (le jeton de `ref` convient : *Cloudflare Pages Edit* et *Web Analytics Edit*).
2. L'app GitHub « Cloudflare Workers and Pages » avec accès au dépôt `site` : rien à faire en mode « All repositories », sinon `export TF_VAR_cloudflare_github_installation_id=<id>` et un PAT classique (scope `repo`) dans `GITHUB_TOKEN` pour cet apply.

## Utilisation

```bash
export GITHUB_TOKEN="$(gh auth token)"
mise exec -- tofu -chdir=tofu/site init
mise exec -- tofu -chdir=tofu/site plan
```

`mise exec` charge `secrets/secrets.sops.yaml` (identifiants S3 du backend et OVH).

## Ordre de la bascule

L'apex reste servi par Netlify jusqu'à l'étape 5 (le site Netlify n'est supprimé qu'à l'étape 7).

1. **Web Analytics existant** : avant le premier apply, importer le site créé à la main (jeton `b127465e…`, celui du `site.json`) pour garder l'historique et le jeton. Son identifiant (*site tag*) est dans le dashboard, *Analytics & Logs → Web Analytics → Manage site*.

   ```bash
   mise exec -- tofu -chdir=tofu/site import cloudflare_web_analytics_site.site '<account_id>/<site_tag>'
   ```

   Le plan ne doit montrer qu'un changement d'hôte (`sylvain.dev` → `www.sylvain.dev`), pas un remplacement. S'il propose de le recréer, le jeton changerait : le reporter alors dans `src/_data/site.json` (`cfBeaconToken`) du dépôt `site`.
2. **Pages + www** : si un enregistrement `www` existe chez OVH (CNAME vers Netlify, fait à la main), le supprimer dans le manager OVH juste avant `tofu apply` : OVH refuse un second CNAME sur le même nom. `www.sylvain.dev` ne répond plus jusqu'à ce que Cloudflare valide le domaine (quelques minutes) ; l'apex n'est pas touché.
   - Vérifier `curl -sI https://www.sylvain.dev/` puis une preview de branche (`<branche>.sylvain-dev.pages.dev`).
3. **Build quotidien** : créer un deploy hook sur la branche `main` (*Workers & Pages → sylvain-dev → Settings → Builds → Deploy hooks*).

   ```bash
   sops set secrets/secrets.sops.yaml '["SITE_PAGES_DEPLOY_HOOK"]' '"<url du hook>"'
   mise exec -- tofu -chdir=tofu/site apply
   ```

4. **Fusionner la PR du dépôt `site`** si ce n'est pas déjà fait (Pages construit `main`).
5. **Apex**, à enchaîner sans attendre :
   1. supprimer chez OVH les enregistrements A/AAAA de l'apex qui pointent vers Netlify (ne toucher ni aux MX ni aux TXT) ;
   2. `mise exec -- tofu -chdir=tofu/dns apply -var sylvain_dev_apex_to_pangolin=true`, puis passer la valeur par défaut de la variable à `true` dans `tofu/dns/variables.tf` ;
   3. vérifier que l'apex résout vers Pangolin (`dig +short sylvain.dev`), puis depuis `ansible/` : `ansible-playbook pangolin.yaml --tags pangolin`. Le fichier dynamique est rechargé à chaud et Traefik demande le certificat de l'apex.

   Entre 5.1 et 5.3, l'apex arrive sur Pangolin sans routeur (404, certificat par défaut) pour les résolveurs qui ont déjà la nouvelle réponse : quelques minutes. Si l'apex sert encore le certificat par défaut de Traefik après le playbook (défi HTTP raté, par exemple DNS pas encore propagé), Traefik ne réessaie pas seul : `ssh pangolin.sylvain.cloud docker restart traefik`.
6. **Supervision** : `tofu apply` dans `tofu/pangolin_config` (moniteurs Uptime Kuma `Blog` sur www et `Blog (apex)`).
7. **Netlify** : supprimer le site Netlify. Le `netlify.toml` de transition et le secret `NETLIFY_WEBHOOK` du dépôt `site` sont déjà retirés (secret supprimé le 18/11/2026, plus aucun workflow ne le lisait).
8. **Sveltia CMS** : plus de fournisseur OAuth Netlify. Créer un fine-grained PAT limité au dépôt `site` (*Contents: Read and write*, *Pull requests: Read and write* pour le workflow éditorial) et utiliser « Sign In Using Access Token ».

## Secrets du dépôt site

Onze clés de `secrets/secrets.sops.yaml`, toutes optionnelles : sans elles, le plan ne crée que les deux variables publiques de la syndication (seul le deploy hook manquant y est signalé, par un avertissement).

| Clé sops | Ce que l'apply en fait | Utilisée par |
|---|---|---|
| `SITE_PAGES_DEPLOY_HOOK` | secret GitHub `CLOUDFLARE_PAGES_DEPLOY_HOOK` | workflow *Daily Build* (articles programmés, nouvelles webmentions) |
| `SITE_WEBMENTION_IO_TOKEN` | variable `WEBMENTION_IO_TOKEN` (secret, production) du projet Pages | `src/_data/webmentions.js` au build |
| `SITE_SONAR_TOKEN` | secret GitHub `SONAR_TOKEN` | workflow *SonarCloud* |
| `SITE_MASTODON_TOKEN` | secret GitHub `MASTODON_TOKEN` | workflow *Syndicate* (publication sur Mastodon) |
| `SITE_BLUESKY_APP_PASSWORD` | secret GitHub `BLUESKY_APP_PASSWORD` | workflow *Syndicate* (publication sur Bluesky) |
| `SITE_FRESHRSS_OPML_URL` | variables `FRESHRSS_OPML_URL`, `FRESHRSS_ACCESS_TOKEN_ID` et `FRESHRSS_ACCESS_TOKEN` (secrets, production) du projet Pages ; les deux dernières viennent de la sortie `rss_site_build_access_token` de `tofu/pangolin_config` (appliquer celle-ci d'abord), sans elle aucune des trois n'est créée | `src/_data/freshrss.js` au build (export OPML des abonnements, page « following ») |
| `SITE_TREK_API_KEY` | variables `TREK_API_KEY`, `TREK_ACCESS_TOKEN_ID`, `TREK_ACCESS_TOKEN` (secrets) et `TREK_URL` (en clair) du projet Pages, en production ; les deux jetons viennent de la sortie `trek_site_build_access_token` de `tofu/pangolin_config` (appliquer celle-ci d'abord), sans elle aucune n'est créée. Clé créée dans TREK avec les portées « stats », « trips » et « places » (Settings > Integrations > API Keys) ; « places » donne les coordonnées de tous les lieux, hôtels compris, même si le site n'en garde que le pays ; une clé créée avec « stats » seule doit être recréée avant le prochain build (403 sur `/api/v1/trips`) | page `/voyages/` du site au build (`GET /api/v1/stats`, puis `GET /api/v1/trips` et `GET /api/v1/trips/<id>?include=places` pour la frise : dates des voyages terminés, pays des lieux) |
| `SITE_KARAKEEP_API_KEY` | variables `KARAKEEP_API_KEY`, `KARAKEEP_ACCESS_TOKEN_ID`, `KARAKEEP_ACCESS_TOKEN` (secrets), `KARAKEEP_LIST_ID` et `KARAKEEP_URL` (en clair) du projet Pages, en production ; la liste et les deux jetons viennent de la sortie `karakeep_site_build` de `tofu/pangolin_config`, nulle tant que la clé `SITE_KARAKEEP_LIST_ID` n'existe pas (la poser, appliquer `tofu/pangolin_config` d'abord), sans elle aucune n'est créée. La clé d'API vaut le compte Karakeep entier (pas de portée réduite) | page `/liens/` du site au build (`GET /api/v1/lists/<id>/bookmarks`) |
| `SITE_DAWARICH_API_KEY` | variables `DAWARICH_API_KEY`, `DAWARICH_ACCESS_TOKEN_ID`, `DAWARICH_ACCESS_TOKEN` (secrets) et `DAWARICH_URL` (en clair) du projet Pages, en production ; les deux jetons viennent de la sortie `dawarich_site_build_access_token` de `tofu/pangolin_config` (appliquer celle-ci d'abord), sans elle aucune n'est créée. **Dawarich 1.24.0 n'a pas de clé à portée réduite : la clé ouvre le compte entier, donc tout l'historique de localisation** (même cas que Karakeep). Le site n'en garde que les agrégats des périodes terminées : km par mois, villes et pays par année terminée. | page `/today/` du site au build (`GET /api/v1/stats`) |
| `SITE_SETLISTFM_API_KEY` | variables `SETLISTFM_API_KEY` (secret) et `SETLISTFM_USER` (en clair, nom public du profil) du projet Pages, en production | page `/concerts/` du site au build |
| `SITE_CF_ANALYTICS_TOKEN` | variables `CF_ANALYTICS_TOKEN` (secret), `CF_ACCOUNT_ID` et `CF_ANALYTICS_SITE_TAG` (production) du projet Pages | `src/_data/popularPaths.js` au build (« les plus lus ») |

### 1. Obtenir les valeurs

- **Build quotidien** : *Workers & Pages → sylvain-dev → Settings → Builds → Deploy hooks → Add deploy hook*, nom `daily-build`, branche `main`. Copier l'URL (`https://api.cloudflare.com/client/v4/pages/webhooks/deploy_hooks/…`). Pas d'API documentée pour le créer, d'où l'étape manuelle.
- **Webmentions** : se connecter sur <https://webmention.io> avec `www.sylvain.dev`, puis copier l'*API Key* de <https://webmention.io/settings>.
- **SonarCloud** : sur <https://sonarcloud.io>, *+ → Analyze new project*, organisation `sylvainmetayer-github`, dépôt `site` (clé de projet `sylvainmetayer_site`, celle de `sonar-project.properties`). Dans le projet, *Administration → Analysis Method* : désactiver l'*Automatic Analysis*. Puis *My Account → Security → Generate Tokens*, type *Project Analysis Token* sur `sylvainmetayer_site`, sans expiration ou avec un rappel.
- **Syndication Mastodon** : sur <https://bdx.town>, *Préférences → Développement → Nouvelle application*, scopes `read:accounts`, `read:statuses`, `write:statuses` seulement ; copier le jeton d'accès.
- **Syndication Bluesky** : *Settings → Privacy and security → App passwords → Add App Password*, sans accès aux messages privés.
- **Les plus lus** : *My Profile → API Tokens → Create Token → Custom token*, permission *Account → Account Analytics → Read* sur le seul compte du site, rien d'autre (rotation : `docs/runbooks/rotation-des-secrets.md`, « Cloudflare »).

### 2. Les ajouter à sops

Depuis la racine du dépôt homelab (la clé age perso ou pro doit être disponible, comme pour `tofu plan`). `sops set` chiffre la valeur en place, sans fichier en clair sur le disque ; la valeur est une chaîne JSON, d'où les guillemets doubles à l'intérieur des simples :

```bash
sops set secrets/secrets.sops.yaml '["SITE_PAGES_DEPLOY_HOOK"]' '"https://api.cloudflare.com/client/v4/pages/webhooks/deploy_hooks/<id>"'
sops set secrets/secrets.sops.yaml '["SITE_WEBMENTION_IO_TOKEN"]' '"<api key webmention.io>"'
sops set secrets/secrets.sops.yaml '["SITE_SONAR_TOKEN"]' '"<jeton SonarCloud>"'
sops set secrets/secrets.sops.yaml '["SITE_CF_ANALYTICS_TOKEN"]' '"<jeton Account Analytics: Read>"'
sops set secrets/secrets.sops.yaml '["SITE_MASTODON_TOKEN"]' '"<jeton Mastodon>"'
sops set secrets/secrets.sops.yaml '["SITE_BLUESKY_APP_PASSWORD"]' '"<mot de passe app Bluesky>"'
```

Pour ne pas laisser les jetons dans l'historique du shell, préfixer chaque ligne d'une espace (si `HISTCONTROL` contient `ignorespace`), ou passer par `sops edit secrets/secrets.sops.yaml` et ajouter les lignes `CLE: valeur` dans l'éditeur.

Vérifier (noms seulement, sans afficher les valeurs) :

```bash
sops -d secrets/secrets.sops.yaml | grep -oE '^SITE_[A-Z_]+'
```

Puis commiter `secrets/secrets.sops.yaml` (il reste chiffré).

### 3. Appliquer

Les variables `MASTODON_INSTANCE` et `BLUESKY_HANDLE` ont été créées à la main le 18/11/2026 : les importer une fois avant le premier apply (par la CLI, pas de bloc `import` dans un module testé), sinon l'apply échoue sur « already exists ».

```bash
export GITHUB_TOKEN="$(gh auth token)"
mise exec -- tofu -chdir=tofu/site import github_actions_variable.mastodon_instance site:MASTODON_INSTANCE
mise exec -- tofu -chdir=tofu/site import github_actions_variable.bluesky_handle site:BLUESKY_HANDLE
```

Le plan qui suit ne doit proposer aucun changement sur ces deux variables : s'il en propose un, la valeur posée à la main diffère de celle du code, et l'apply l'écraserait.

```bash
export GITHUB_TOKEN="$(gh auth token)"
mise exec -- tofu -chdir=tofu/site plan    # un secret GitHub à créer par clé posée, projet Pages modifié, plus d'avertissement
mise exec -- tofu -chdir=tofu/site apply
mise exec -- tofu -chdir=tofu/site plan    # doit être vide
```

Si le second plan propose encore de réécrire `WEBMENTION_IO_TOKEN` ou `CF_ANALYTICS_TOKEN` (valeur `secret_text` non renvoyée par l'API), ajouter `ignore_changes = [deployment_configs]` au projet Pages : toute variable de production ne changera plus alors qu'à la main.

### 4. Vérifier

```bash
gh secret list -R sylvainmetayer/site                          # CLOUDFLARE_PAGES_DEPLOY_HOOK, SONAR_TOKEN, MASTODON_TOKEN, BLUESKY_APP_PASSWORD
gh variable list -R sylvainmetayer/site                        # MASTODON_INSTANCE, BLUESKY_HANDLE
gh workflow run daily_build.yml -R sylvainmetayer/site          # déclenche un build Pages de main
```

Le build lancé par le hook prend la nouvelle variable : les réactions apparaissent sous les articles qui en ont. Sur la prochaine PR du site, le job *SonarCloud* analyse au lieu d'afficher « SONAR_TOKEN absent ». Pour la syndication, lancer le workflow *Syndicate* du dépôt site en `dry_run`.

## Pays visités (page `/pays/`)

Pas un secret : la liste vit en clair dans `variables.tf` (`visited_countries`, vide par défaut) et arrive au build de production dans `VISITED_COUNTRIES`, un tableau JSON de noms de pays en anglais (`["France","Germany"]`), ceux du champ `name` de `GET /api/v1/countries/visited` de Dawarich. Liste vide : pas de variable, le site ne génère pas la page. Aucune clé Dawarich n'est donnée à Cloudflare.

Elle est tenue à la main, dans une PR, parce que Dawarich compte aussi les pays seulement traversés (train, autoroute, escale) : à relire avant de publier. Pour la mettre à jour, lire les pays chez Dawarich (<https://tracks.sylvain.cloud>, depuis la France, avec sa clé d'API ou dans l'interface), retirer ceux qui ne sont que traversés, modifier `default` de `visited_countries`, puis `apply` de `tofu/site` une fois la PR fusionnée, et un nouveau déploiement Pages. Les previews ne reçoivent pas la variable : la page `/pays/` ne se relit donc pas dans une preview, seulement dans le diff de la liste.

## Cache de build

`build_caching = true` (`cloudflare.tf`) : Pages garde `.cache/` d'un build au suivant, donc les réponses des API que le site lit au build, chacune pour la durée que le site lui fixe (`src/_data/`). Deux conséquences : ces réponses, celles de TREK (dernier et prochain voyage, non publiés) et de Dawarich (statistiques du compte, dont le mois en cours, non publié) comprises, sont conservées chez Cloudflare jusqu'à sept jours après le dernier build ; et une donnée corrigée à la source n'apparaît qu'une fois sa durée de cache écoulée. Pour forcer une lecture fraîche : *Workers & Pages → sylvain-dev → Settings → Build → Build cache → Clear cache*, puis un nouveau déploiement.

## Vérifications

```bash
curl -sI https://www.sylvain.dev/ | head -1                              # 200 servi par Cloudflare
curl -sI https://sylvain.dev/article/ansible/ | grep -i location           # https://www.sylvain.dev/article/ansible/
curl -sI https://sylvain.dev/service-worker.js | head -1                   # 200, pas de redirection
curl -s https://sylvain.dev/service-worker.js | head -1                    # « Retires the service worker… »
curl -sI https://www.sylvain.dev/blog/ | grep -i location                  # _redirects du site : /articles/
```

## Summary (moved from `AGENTS.md`)

`tofu/site/` — the personal site sylvain.dev (repo `sylvainmetayer/site`, 11ty on Cloudflare Pages, same pattern as `tofu/ref`, the pre-existing repository imported once, its `import` block since removed): the GitHub repository (secret scanning, Dependabot alerts without Dependabot PRs, a `main` ruleset requiring a PR and green checks, no bypass), its Actions secrets (Pages deploy hook for the daily build, SonarCloud token), Pages project `sylvain-dev` + custom domain `www.sylvain.dev` (production-only variables: the webmention.io token and, when `SITE_CF_ANALYTICS_TOKEN` is in the root SOPS file, `CF_ANALYTICS_TOKEN`/`CF_ACCOUNT_ID`/`CF_ANALYTICS_SITE_TAG` for the « les plus lus » list), the pre-existing Web Analytics site (imported), the OVH CNAME for `www` and, when `bluesky_did` is set, the `_atproto` TXT record of the Bluesky handle. Pages only accepts an apex inside a Cloudflare zone, so the apex A record lives in `tofu/dns/pangolin.tf` (`sylvain_dev_root`, behind `sylvain_dev_apex_to_pangolin`) and Pangolin answers it with a permanent redirect to www (`pangolin_redirect` in `tofu/pangolin_config/redirects.tf`); Traefik still serves a self-unregistering service worker in place of the old site's (`pangolin_service_worker_retirements` in `ansible/host_vars/pangolin/variables.yaml`, until 2027-01-04). Its README holds the Netlify cut-over order.
