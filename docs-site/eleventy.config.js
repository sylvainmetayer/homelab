// docs.sylvain.cloud : le dossier docs/ du dépôt, tel quel (aucun front
// matter, liens relatifs justes sur GitHub), rendu par Eleventy. Construit et
// servi par Cloudflare Pages (tofu/docs), dossier racine docs-site/.
import fs from "node:fs";
import path from "node:path";
import syntaxHighlight from "@11ty/eleventy-plugin-syntaxhighlight";
import anchor from "markdown-it-anchor";
import { headings, navTree, rewriteUrl, slugify } from "./lib.js";

const here = import.meta.dirname;
const docsDir = path.resolve(here, "../docs");
const links = { docsDir, repoDir: path.resolve(here, ".."), repoUrl: "https://github.com/sylvainmetayer/homelab" };

const relOf = (inputPath) => path.relative(docsDir, path.resolve(here, inputPath));

function rewriteLinks(md) {
  md.core.ruler.push("homelab_links", (state) => {
    const rel = relOf(state.env.page.inputPath);
    for (const token of state.tokens.flatMap((t) => [t, ...(t.children ?? [])])) {
      const attr = { link_open: "href", image: "src" }[token.type];
      if (attr) token.attrSet(attr, rewriteUrl(token.attrGet(attr), rel, links));
    }
  });
}

export default function (eleventyConfig) {
  // Coloration du code au build (Prism) : aucun script côté lecteur.
  eleventyConfig.addPlugin(syntaxHighlight);
  eleventyConfig.amendLibrary("md", (md) => {
    md.use(anchor, { slugify }).use(rewriteLinks);
    const fence = md.renderer.rules.fence;
    md.renderer.rules.fence = (tokens, idx, ...rest) =>
      tokens[idx].info.trim() === "mermaid"
        ? `<pre class="mermaid">${md.utils.escapeHtml(tokens[idx].content)}</pre>\n`
        : tokens[idx].info.trim() === "text" // le greffon ne l'échappe pas : « <lien> » disparaissait de la page
          ? `<pre class="language-text"><code>${md.utils.escapeHtml(tokens[idx].content)}</code></pre>\n`
          : fence(tokens, idx, ...rest);
  });

  eleventyConfig.addFilter("nav", (all) =>
    navTree(all.map((item) => ({ rel: relOf(item.inputPath), url: item.url, title: item.data.title }))),
  );

  eleventyConfig.addFilter("headings", headings);

  // Ce qui n'est pas une page (schémas SVG, scripts des runbooks) est servi tel quel.
  for (const entry of fs.readdirSync(docsDir, { recursive: true, withFileTypes: true })) {
    if (!entry.isFile() || entry.name.endsWith(".md")) continue;
    const file = path.join(entry.parentPath, entry.name);
    eleventyConfig.addPassthroughCopy({ [file]: path.relative(docsDir, file) });
  }
  eleventyConfig.addPassthroughCopy({ public: "/" });
  // Polices servies par le site lui-même (aucun appel à un tiers).
  for (const font of [
    "@fontsource-variable/literata/files/literata-latin-wght-normal.woff2",
    "@fontsource-variable/literata/files/literata-latin-wght-italic.woff2",
    "@fontsource/ibm-plex-mono/files/ibm-plex-mono-latin-400-normal.woff2",
  ]) eleventyConfig.addPassthroughCopy({ [`node_modules/${font}`]: `fonts/${path.basename(font)}` });
  // Mermaid servi par le site lui-même, chargé par les seules pages qui ont un diagramme.
  eleventyConfig.addPassthroughCopy({ "node_modules/mermaid/dist/mermaid.min.js": "mermaid.min.js" });

  return {
    dir: { input: "../docs", output: "_site", includes: "../docs-site/_includes", data: "../docs-site/_data" },
    templateFormats: ["md"],
    // docs/ est plein de {{ … }} et {% … %} (Jinja, Go) : jamais de gabarit dans le Markdown.
    markdownTemplateEngine: false,
  };
}
