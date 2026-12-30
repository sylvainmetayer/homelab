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
| `eleventy.config.js` | entrée `../docs`, sortie `_site` ; Markdown sans moteur de gabarit (`docs/` est plein de `{{ … }}`), blocs `mermaid`, coloration du code au build (Prism), polices et fichiers non Markdown (schémas SVG, scripts) copiés tels quels |
| `lib.js` | ancres des titres (celles de python-markdown, que visent les liens existants), URL des pages (`x.md` → `/x/`, `README.md` et `index.md` → le dossier), réécriture des liens, menu, sommaire d'une page (ses titres de niveau 2 et 3), fiches JSON du chat (`/chat/index.json` et `/chat/<id>.json`, lues par l'outil « Tes procédures » d'Open WebUI : guides, runbooks et incidents, un long guide coupé à ses titres) |
| `_data/eleventyComputed.js` | gabarit, titre (premier `# ` du fichier) et URL de chaque page |
| `_includes/base.njk` | la coquille : barre, table des pages, fil d'Ariane, sommaire, page, fenêtre de recherche |
| `public/tokens.css`, `public/base.css`, `public/style.css` | couleurs, polices et échelles (clair et sombre) ; règles de base ; mise en page. Aucune couleur ni police en dur hors de `tokens.css` |
| `public/site.js` | thème, sommaire, recherche ; sans lui la page se lit entière |
| `public/_headers` | en-têtes Cloudflare Pages : `X-Robots-Tag: noindex` |
| `public/og.png` | image affichée quand on partage un lien (la même pour toutes les pages) |
| `scripts/check-links.mjs` | après le build : liens internes et ancres du site |
| `wrangler.toml` | nom du projet Pages, dossier publié, version de Node du build |

## Construire

```bash
cd docs-site
npm ci --ignore-scripts   # comme le Lint : aucun script d'installation des dépendances
npm run build   # tests, Eleventy, contrôle des liens, puis index de recherche ; sortie _site/
npm start       # aperçu sur http://localhost:8080 (sans recherche : l'index vient de `npm run build`)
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
ligne et marque la PR. Le Lint (`lint.yaml`) lance le même `npm run build` :
un lien cassé échoue dans un check requis, avant le merge.

Mermaid (`node_modules/mermaid/dist/mermaid.min.js`, version de
`package-lock.json`, suivie par Renovate) est servi par le site et chargé par
les seules pages qui ont un diagramme. Les polices (paquets `@fontsource`,
copiées dans `/fonts/`) et la recherche aussi : rien ne vient d'un autre
domaine.

## Design

Un carnet : une barre en haut (les rubriques, la recherche, le thème, la
table de toutes les pages), une colonne de lecture centrée en Literata, le
code en IBM Plex Mono. Une seule couleur, le rouge de rubrique : le
soulignement des liens, la rubrique courante, et le numéro des étapes d'une
procédure, posé dans la marge (toute liste numérotée de premier niveau).

- **Barre** : un lien par dossier de `docs/` (libellés courts dans
  `base.njk`, sinon le nom du dossier), vers son `README.md`. « Pages »
  déplie toute l'arborescence, sans JavaScript (`<details>`).
- **Thème** : celui du système ; le bouton force clair ou sombre, et le
  choix reste dans le navigateur (`localStorage`). Un diagramme Mermaid déjà
  dessiné garde ses couleurs jusqu'au rechargement.
- **Code** : « Copier » au-dessus de chaque bloc (posé par `site.js`) ; sur
  téléphone, une commande passe à la ligne au lieu de défiler, la copie garde
  ses lignes.
- **Recherche** : [Pagefind](https://pagefind.app/), index construit après
  Eleventy dans `_site/pagefind/`, chargé à la première ouverture (bouton,
  touche `/`, Ctrl+K). Seul le contenu de la page est indexé, pas le menu.
- **Sommaire** : dans la marge de droite sur grand écran, replié au-dessus
  du texte en dessous de 80rem.
