// Après le build : chaque lien interne du site mène à un fichier qui existe,
// et chaque ancre à un id de la page visée. Eleventy ne le vérifie pas.
import fs from "node:fs";
import path from "node:path";

const site = path.resolve(process.argv[2] ?? "_site");
const pages = fs.globSync("**/*.html", { cwd: site });
const read = (rel) => fs.readFileSync(path.join(site, rel), "utf8");
const ids = new Map(pages.map((rel) => [rel, new Set([...read(rel).matchAll(/\sid="([^"]*)"/g)].map((m) => m[1]))]));

const problems = [];
for (const page of pages) {
  for (const [, url] of read(page).matchAll(/\s(?:href|src)="([^"]*)"/g)) {
    if (!/^(\/(?!\/)|#)/.test(url)) continue;
    const [target, fragment] = url.replaceAll("&amp;", "&").split("#");
    const file = target ? decodeURI(target).slice(1).replace(/(^|\/)$/, "$1index.html") : page;
    if (!fs.existsSync(path.join(site, file))) problems.push(`${page} : ${url} n'existe pas`);
    else if (fragment && !ids.get(file)?.has(decodeURIComponent(fragment))) problems.push(`${page} : ancre inconnue ${url}`);
  }
}
if (problems.length) {
  console.error(problems.join("\n"));
  process.exit(1);
}
console.log(`check-links : ${pages.length} pages, liens et ancres justes`);
