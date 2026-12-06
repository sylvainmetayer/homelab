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

## Ordre des opérations (bascule depuis le site derrière le SSO)

1. **Merger la PR** qui apporte `docs-site/` : le projet Pages a besoin du dossier sur `main` pour son premier build.
2. **`tofu/dns` d'abord** : `mise exec -- tofu -chdir=tofu/dns plan` puis `apply`. Deux CAA de plus sur `sylvain.cloud` (`pki.goog`, `ssl.com`) : Cloudflare choisit seul son autorité, et tant que la zone n'autorise que Let's Encrypt le certificat de `docs.sylvain.cloud` peut ne jamais sortir.
3. **Le projet seul, sans toucher au DNS** : `mise run tofu docs plan -target=cloudflare_pages_project.docs`, lire le plan (le projet, et l'accès de l'app GitHub s'il est demandé ; ni CNAME ni domaine), puis `apply` avec la même cible. Lancer le premier build depuis le tableau de bord s'il ne part pas seul, et ouvrir `https://<pages_subdomain>` (sortie du module).
   **Le point à vérifier ici** : le dépôt porte le sous-module privé `secrets/` (URL SSH), et Pages clone les sous-modules avant de construire. Si le build échoue sur « error occurred while updating repository submodules », s'arrêter là : rien n'a bougé pour `docs.sylvain.cloud`. Ne **pas** ouvrir `homelab-secrets` à l'app Cloudflare ; la suite est alors un build dans un workflow GitHub envoyé à Pages (`wrangler pages deploy`), dans une autre PR. Non essayé avant le premier apply.
4. **La bascule** : `plan` complet (le CNAME et le domaine), `apply`. Dès que le CNAME se propage (TTL du joker), `docs.sylvain.cloud` quitte Pangolin. Le temps que Cloudflare valide le domaine et sorte le certificat (quelques minutes), le nom répond en erreur TLS. Vérifier : `https://docs.sylvain.cloud` s'ouvre sans login, en navigation privée ; `curl -sI https://docs.sylvain.cloud | grep -i x-robots-tag` rend `noindex`.
5. **Ensuite, dans une autre PR** : retrait de l'ancien site (rôle `docs_site` et son conteneur, `mkdocs.yml`, Zensical, ressource Pangolin `docs`, son rôle et son moniteur). D'ici là ils tournent pour rien, sans gêner : la ressource Pangolin ne reçoit plus de trafic, et son moniteur Uptime Kuma interroge désormais Pages.

**Retour arrière** : `tofu destroy` de ce module (ou seulement `-target=ovh_domain_zone_record.docs`, en lisant le plan : un apply ciblé emmène ses dépendances) rend le nom au joker, donc à Pangolin et au conteneur `docs-site`, tant que la PR de retrait n'est pas appliquée.
