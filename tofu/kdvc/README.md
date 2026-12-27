# tofu/kdvc

Infra du site de présentation de kdvc, [kdvc.sylvain.dev](https://kdvc.sylvain.dev) : le dossier `site/` du dépôt public [`kdrive-version-cleaner`](https://github.com/sylvainmetayer/kdrive-version-cleaner), site Eleventy publié par Cloudflare Pages. Même montage que [`tofu/docs`](../docs/README.md).

| Ressource | Rôle |
|---|---|
| `cloudflare_pages_project.kdvc` | Projet `kdvc` : dossier racine `site`, build `npm test` (construit puis vérifie), sortie `_site` ; production à chaque merge sur `main`, aperçu sur chaque branche, limités aux commits qui touchent `site/` ou `Cargo.toml` (la version affichée) |
| `cloudflare_pages_domain.kdvc` | Domaine personnalisé `kdvc.sylvain.dev` |
| `ovh_domain_zone_record.kdvc` | CNAME `kdvc` → `<projet>.pages.dev` (prime sur le joker `*.sylvain.dev` de `tofu/dns`) |

Pas de Web Analytics : la politique de sécurité du site refuse toute ressource externe. `site/wrangler.toml` du dépôt fait foi pour le dossier publié, la date de compatibilité et la version de Node (`[vars] NODE_VERSION`).

Prérequis : ceux de [`tofu/ref`](../ref/README.md#prérequis), déjà en place (jeton Cloudflare dans `secrets/secrets.sops.yaml`, app GitHub de Cloudflare en mode « All repositories »).

## Utilisation

```bash
mise run tofu kdvc init
mise run tofu kdvc plan
mise run tofu kdvc apply
```

## Premier apply

1. Le projet seul (`-target=cloudflare_pages_project.kdvc`), puis son premier déploiement, car Pages ne construit qu'à la poussée suivante :

   ```bash
   mise exec -- sh -c 'curl -sS -X POST -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" -F branch=main \
     "https://api.cloudflare.com/client/v4/accounts/$CLOUDFLARE_ACCOUNT_ID/pages/projects/kdvc/deployments" | jq .success'
   ```

2. Le site visible sur `https://<pages_subdomain>`, l'apply complet (CNAME et domaine). Le nom répond en erreur TLS le temps que Cloudflare sorte le certificat (quelques minutes).
3. `tofu/pangolin_config` pour le moniteur « kdvc (vitrine) » (`external_monitors.tf`), après le site, sinon il passe DOWN.

En cas de panne : mêmes gestes que pour [planning.sylvain.dev](../../docs/runbooks/planning-vitrine.md), avec `kdvc` pour nom de projet.
