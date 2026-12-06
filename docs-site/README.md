# docs-site

Le dossier [`docs/`](../docs/index.md) du dépôt (architecture, runbooks, ADR,
conventions, applis) publié sur **https://docs.sylvain.cloud** : site
[Eleventy](https://www.11ty.dev/), construit et servi par Cloudflare Pages
([`tofu/docs`](../tofu/docs/README.md)), **public** et hors des moteurs de
recherche (`noindex`). Il ne dépend ni de la maison ni de Pangolin : un
runbook se lit pendant une panne, et un invité lit une page sans compte.

`docs/` ne change pas pour le site : aucun front matter, des liens relatifs
qui restent justes sur GitHub. Tout ce qui est propre au site est ici.

| Fichier | Rôle |
|---|---|
| `eleventy.config.js` | entrée `../docs`, sortie `_site` ; Markdown sans moteur de gabarit (`docs/` est plein de `{{ … }}`), blocs `mermaid`, fichiers non Markdown (schémas SVG, scripts) copiés tels quels |
| `lib.js` | ancres des titres (celles de python-markdown, que visent les liens existants), URL des pages (`x.md` → `/x/`, `README.md` et `index.md` → le dossier), réécriture des liens, menu |
| `_data/eleventyComputed.js` | gabarit, titre (premier `# ` du fichier) et URL de chaque page |
| `_includes/base.njk`, `public/style.css` | mise en page minimale, en attendant la phase de design |
| `public/_headers` | en-têtes Cloudflare Pages : `X-Robots-Tag: noindex` |
| `scripts/check-links.mjs` | après le build : liens internes et ancres du site |
| `wrangler.toml` | nom du projet Pages, dossier publié, version de Node du build |

## Construire

```bash
cd docs-site
npm ci
npm run build   # tests, Eleventy, puis contrôle des liens ; sortie _site/
npm start       # aperçu sur http://localhost:8080
```

Le build échoue, en nommant la page, sur : un lien relatif dont la cible
n'existe pas, un lien vers un dossier de `docs/` (aucune page : viser un
fichier), un lien absolu (`/x`), une ancre inconnue. Une nouvelle page n'a
rien à déclarer : le menu suit l'arborescence (pages de la racine, puis un
groupe par dossier, son `README.md` en tête).

Un lien vers un fichier hors de `docs/` (README d'un rôle, `AGENTS.md`, un
module tofu) reste relatif dans le Markdown et devient une URL GitHub
(`blob/main`, `tree/main` pour un dossier).

## Déploiement

Cloudflare Pages construit chaque push qui touche `docs/` ou `docs-site/` :
`main` part en production, chaque branche a son aperçu (lien commenté sur la
PR, lui aussi `noindex`). Un build en échec laisse la version précédente en
ligne et marque la PR. Aucun workflow GitHub ici.

Mermaid (`node_modules/mermaid/dist/mermaid.min.js`, version de
`package-lock.json`, suivie par Renovate) est servi par le site et chargé par
les seules pages qui ont un diagramme : rien ne vient d'un autre domaine.

## Pas encore là

Recherche, coloration du code, design : phase suivante. L'ancien site
(Zensical, rôle [`docs_site`](../ansible/roles/docs_site/README.md),
`mkdocs.yml`) reste construit et contrôlé par le Lint jusqu'à son retrait :
d'ici là une page s'ajoute encore à `nav:` de `mkdocs.yml`.
