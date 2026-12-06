# tofu/docs

Infra de [docs.sylvain.cloud](https://docs.sylvain.cloud) : le dossier `docs/` du dépôt homelab, rendu par le site Eleventy de [`docs-site/`](../../docs-site/README.md), buildé et servi par Cloudflare Pages sur le modèle de [`tofu/planning`](../planning/README.md). Public (sans SSO), hors des moteurs de recherche (`docs-site/public/_headers`).

| Ressource | Rôle |
|---|---|
| `github_app_installation_repository.cloudflare` | Accès de l'app GitHub Cloudflare au dépôt `homelab` (si `cloudflare_github_installation_id` est renseigné) |
| `cloudflare_pages_project.docs` | Projet `homelab-docs` : dossier racine `docs-site`, build `npm run build`, sortie `_site` ; production à chaque merge sur `main`, aperçu sur chaque branche, limités aux commits qui touchent `docs/` ou `docs-site/` |
| `cloudflare_pages_domain.docs` | Domaine personnalisé `docs.sylvain.cloud` |
| `ovh_domain_zone_record.docs` | CNAME `docs` → `<projet>.pages.dev` (prime sur le joker `*.sylvain.cloud` de `tofu/dns`) : **c'est lui qui bascule le nom de Pangolin vers Pages** |

Le dépôt `homelab` est géré par `tofu/github`. Un module à part, avec son propre état (`homelab/docs.tfstate`, chiffré), comme `ref`, `site`, `1y` et `planning` : un site Pages = un module. Pas de Web Analytics.

`docs-site/wrangler.toml` fait foi pour le dossier publié, la date de compatibilité et la version de Node (`[vars] NODE_VERSION`) : d'où `ignore_changes = [deployment_configs]`, comme dans `tofu/ref`.

## Prérequis

Les mêmes que [`tofu/ref`](../ref/README.md#prérequis), déjà en place : `CLOUDFLARE_API_TOKEN`/`CLOUDFLARE_ACCOUNT_ID` dans `secrets/secrets.sops.yaml`, et l'app GitHub « Cloudflare Workers and Pages » installée sur le compte. En mode « Only select repositories », ajouter `homelab` à la main (*Settings → Applications → Cloudflare Workers and Pages → Configure*) ou laisser Tofu le faire :

```bash
export TF_VAR_cloudflare_github_installation_id=<id>   # même ID que pour tofu/ref
export GITHUB_TOKEN=<PAT classique, scope repo>         # PUT /user/installations/… refuse le jeton de gh auth token
```

## Utilisation

```bash
export GITHUB_TOKEN="$(gh auth token)"
mise run tofu docs init
mise run tofu docs plan
mise run tofu docs apply
```

## Mise en place (faite le 2026-12-07)

`docs.sylvain.cloud` était servi par la VM docker (Zensical, rôle `docs_site`) derrière le SSO de Pangolin. Bascule : deux CAA de plus sur `sylvain.cloud` (`tofu/dns`), le projet Pages créé seul (`-target=cloudflare_pages_project.docs`) pour vérifier son build sur `pages.dev`, puis le CNAME et le domaine ; l'ancien site, sa ressource Pangolin et son rôle ont été retirés ensuite.

Le dépôt porte le sous-module privé `secrets/` (URL SSH), que Pages tente de cloner avant de construire. Ne jamais ouvrir `homelab-secrets` à l'app GitHub de Cloudflare.

Recréer le module de zéro : même ordre, le projet d'abord, le CNAME une fois le site visible sur `https://<pages_subdomain>`. Le temps que Cloudflare valide le domaine et sorte le certificat (quelques minutes), le nom répond en erreur TLS.
