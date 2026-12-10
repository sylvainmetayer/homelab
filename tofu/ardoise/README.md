# tofu/ardoise

Infra du site de présentation d'Ardoise, [ardoise.sylvain.dev](https://ardoise.sylvain.dev) : le dossier `site/` du dépôt [`sylvainmetayer/ardoise`](https://github.com/sylvainmetayer/ardoise), site Eleventy publié par Cloudflare Pages. L'application du foyer, elle, est sur `ardoise.sylvain.cloud` (rôle `ardoise`, derrière Pangolin). Même montage que [`tofu/planning`](../planning/README.md).

| Ressource | Rôle |
|---|---|
| `github_app_installation_repository.cloudflare` | Accès de l'app GitHub Cloudflare au dépôt (si `cloudflare_github_installation_id` est renseigné) |
| `cloudflare_pages_project.ardoise` | Projet `ardoise` : dossier racine `site`, build `npm run build`, sortie `_site` ; production à chaque poussée sur `main`, aperçu sur chaque branche, limités aux commits qui touchent `site/` |
| `cloudflare_pages_domain.ardoise` | Domaine personnalisé `ardoise.sylvain.dev` |
| `ovh_domain_zone_record.ardoise` | CNAME `ardoise` → `<projet>.pages.dev` (prime sur le joker `*.sylvain.dev` de `tofu/dns`) |
| `cloudflare_web_analytics_site.ardoise` | Pages vues, sans injection automatique ; jeton du beacon en sortie `web_analytics_token`, comparé au plan à la clé `beaconToken` de `site/src/_data/site.json` (`check "beacon_token"`) |

**Le dépôt n'est pas ici** : `ardoise` est géré par `tofu/github` (`repository_ardoise.tf`).

`site/wrangler.toml` du dépôt fait foi pour le dossier publié (`pages_build_output_dir = "_site"`), la date de compatibilité et la version de Node (`[vars] NODE_VERSION`).

## Prérequis

Les mêmes que [`tofu/ref`](../ref/README.md#prérequis), déjà en place : `CLOUDFLARE_API_TOKEN`/`CLOUDFLARE_ACCOUNT_ID` dans `secrets/secrets.sops.yaml`, et l'app GitHub « Cloudflare Workers and Pages » installée sur le compte. Elle doit voir le dépôt `ardoise` :

- **« All repositories »** : rien à faire ;
- **« Only select repositories »** : soit ajouter `ardoise` à la main sur la page de l'installation, soit laisser Tofu le faire :

  ```bash
  export TF_VAR_cloudflare_github_installation_id=<id>   # même ID que pour tofu/ref
  export GITHUB_TOKEN=<PAT classique, scope repo>         # PUT /user/installations/… refuse le jeton de gh auth token
  ```

## Utilisation

```bash
export GITHUB_TOKEN="$(gh auth token)"   # lecture de site.json pour le check beacon_token
mise run plan-ardoise    # init puis plan
mise run apply-ardoise
```

Les tests : `tofu -chdir=tofu/ardoise init -backend=false && tofu -chdir=tofu/ardoise test` (ou `mise run tofu-test`).

## Ordre des opérations (premier apply)

1. **Le dépôt `ardoise` existe et `site/` est sur `main`** (avec `wrangler.toml`, `_headers`, et `beaconToken` vide dans `site/src/_data/site.json`). Sans lui, le projet n'aurait rien à publier et le plan ne peut pas lire `site.json`.
2. **App GitHub Cloudflare** : vérifier qu'elle a accès au dépôt (voir « Prérequis »).
3. `mise run plan-ardoise` : 4 ressources à créer (5 avec `TF_VAR_cloudflare_github_installation_id`), rien à modifier ni détruire, et l'avertissement « Check block assertion known after apply » sur `beacon_token` (le jeton n'existe pas encore).
4. **Lancer le premier déploiement** : Pages ne builde qu'à la poussée qui suit sa création, et le CNAME bascule dès l'apply (`ardoise.sylvain.dev` quitte le joker Pangolin et répond en erreur jusqu'au premier déploiement). Depuis le dashboard, ou :

   ```bash
   # depuis le dépôt homelab : mise charge CLOUDFLARE_API_TOKEN et CLOUDFLARE_ACCOUNT_ID
   mise exec -- sh -c 'curl -sS -X POST -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" -F branch=main \
     "https://api.cloudflare.com/client/v4/accounts/$CLOUDFLARE_ACCOUNT_ID/pages/projects/ardoise/deployments" | jq .success'
   ```

5. **Recopier le jeton du beacon** : `mise exec -- tofu -chdir=tofu/ardoise output -raw web_analytics_token` devient la valeur de `beaconToken` dans `site/src/_data/site.json` du dépôt `ardoise` (une poussée sur `main` ; elle redéploie).
6. `mise run plan-ardoise` doit être vide, **sans** avertissement `beacon_token`.
7. Vérifier `curl -sI https://ardoise.sylvain.dev` (200, en-têtes de `_headers`) et `https://ardoise.sylvain.dev/en/`.
8. Appliquer `tofu/pangolin_config` pour le moniteur Uptime Kuma « Ardoise (vitrine) » (`external_monitors.tf`) : `mise exec -- tofu -chdir=tofu/pangolin_config plan`, qui ne doit montrer que ce moniteur, puis `apply`. Après le site, sinon il passe DOWN.

Si le site Web Analytics est un jour recréé (changement d'hôte…), le nouveau jeton fait réapparaître l'avertissement `beacon_token` : refaire l'étape 5.

En cas de panne (déploiement en échec, domaine en attente) : mêmes gestes que pour [planning.sylvain.dev](../../docs/runbooks/planning-vitrine.md), avec `ardoise` pour nom de projet.
