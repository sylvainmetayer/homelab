// Fonctions pures du site : ancres, URL des pages, réécriture des liens.
import fs from "node:fs";
import path from "node:path";

// Les ancres de python-markdown (Zensical) : les liens `page.md#ancre` de
// docs/ les visent, et GitHub les résout de la même façon pour ces titres.
export function slugify(text) {
  return text
    .normalize("NFKD")
    .replace(/[^\x00-\x7F]/g, "")
    .replace(/[^\w\s-]/g, "")
    .trim()
    .toLowerCase()
    .replace(/[-\s]+/g, "-");
}

// index.md -> /, runbooks/README.md -> /runbooks/, runbooks/x.md -> /runbooks/x/
export function pageUrl(rel) {
  const stem = rel.replace(/\.md$/, "").replace(/(^|\/)(index|README)$/, "");
  return stem ? `/${stem}/` : "/";
}

// Premier titre de niveau 1 du fichier, sinon son nom.
export function titleOf(file) {
  const match = /^# +(.+)$/m.exec(fs.readFileSync(file, "utf8"));
  return match ? match[1].replace(/[`*]/g, "").trim() : path.basename(file, ".md");
}

// Un lien relatif du Markdown (juste sur GitHub) devient une URL du site, ou
// de GitHub pour un fichier hors de docs/. Une cible absente, un dossier de
// docs/ (aucune page) ou un lien absolu font échouer le build.
export function rewriteUrl(url, pageRel, { docsDir, repoDir, repoUrl }) {
  if (/^([a-z][a-z0-9+.-]*:|\/\/|#)/i.test(url)) return url;
  if (url.startsWith("/")) throw new Error(`${pageRel} : lien absolu ${url}`);
  const [, target, suffix] = /^([^?#]*)(.*)$/.exec(url);
  const file = path.resolve(docsDir, path.dirname(pageRel), decodeURI(target));
  if (!fs.existsSync(file)) throw new Error(`${pageRel} : cible absente ${url}`);
  const isDir = fs.statSync(file).isDirectory();
  const inDocs = path.relative(docsDir, file);
  if (!inDocs.startsWith("..")) {
    if (isDir) throw new Error(`${pageRel} : lien vers un dossier de docs/ ${url}`);
    return (file.endsWith(".md") ? pageUrl(inDocs) : `/${inDocs}`) + suffix;
  }
  const inRepo = path.relative(repoDir, file);
  if (inRepo.startsWith("..")) throw new Error(`${pageRel} : lien hors du dépôt ${url}`);
  return `${repoUrl}/${isDir ? "tree" : "blob"}/main/${inRepo}${suffix}`;
}

// Menu : les pages de la racine (accueil en tête), puis un groupe par dossier
// (son README en tête, le reste par nom de fichier : les ADR sont numérotées).
export function navTree(pages) {
  const byFile = (a, b) => a.rel.localeCompare(b.rel);
  const isIndex = (p) => /(^|\/)(index|README)\.md$/.test(p.rel);
  const top = pages.filter((p) => !p.rel.includes("/")).sort((a, b) => isIndex(b) - isIndex(a) || a.title.localeCompare(b.title, "fr"));
  const sections = new Map();
  for (const page of pages.filter((p) => p.rel.includes("/")).sort(byFile)) {
    const dir = page.rel.split("/")[0];
    if (!sections.has(dir)) sections.set(dir, { title: dir, pages: [] });
    const section = sections.get(dir);
    if (isIndex(page)) {
      section.title = page.title;
      section.pages.unshift(page);
    } else section.pages.push(page);
  }
  return { top, sections: [...sections.values()] };
}

// Sommaire d'une page : ses titres de niveau 2 et 3, lus dans le HTML rendu
// (les id viennent de markdown-it-anchor), balises internes retirées.
export function headings(html) {
  return [...html.matchAll(/<h([23])[^>]*\sid="([^"]+)"[^>]*>(.*?)<\/h\1>/gs)].map(([, level, id, inner]) => ({
    level: Number(level),
    id,
    text: inner.replace(/<[^>]+>/g, "").trim(),
  }));
}
