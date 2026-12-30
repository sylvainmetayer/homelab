import assert from "node:assert/strict";
import path from "node:path";
import test from "node:test";
import { chatFiches, headings, navTree, pageUrl, rewriteUrl, slugify } from "../lib.js";

const repoDir = path.resolve(import.meta.dirname, "../..");
const opts = { docsDir: path.join(repoDir, "docs"), repoDir, repoUrl: "https://example.test/r" };

test("slugify rend les ancres de python-markdown", () => {
  assert.equal(slugify("Inviter le foyer (lien d'inscription)"), "inviter-le-foyer-lien-dinscription");
  assert.equal(slugify("A. Pas à pas sur téléphone"), "a-pas-a-pas-sur-telephone");
});

test("pageUrl", () => {
  assert.equal(pageUrl("index.md"), "/");
  assert.equal(pageUrl("runbooks/README.md"), "/runbooks/");
  assert.equal(pageUrl("runbooks/pocket-id.md"), "/runbooks/pocket-id/");
});

test("rewriteUrl", () => {
  const rw = (url, page = "runbooks/pocket-id.md") => rewriteUrl(url, page, opts);
  assert.equal(rw("https://pocket-id.org/docs"), "https://pocket-id.org/docs");
  assert.equal(rw("#secours"), "#secours");
  assert.equal(rw("../apps.md#x"), "/apps/#x");
  assert.equal(rw("README.md"), "/runbooks/");
  assert.equal(rw("schemas/carte-homelab.svg", "carte.md"), "/schemas/carte-homelab.svg");
  assert.equal(rw("../../AGENTS.md"), "https://example.test/r/blob/main/AGENTS.md");
  assert.equal(rw("../../ansible/roles", "runbooks/README.md"), "https://example.test/r/tree/main/ansible/roles");
  assert.throws(() => rw("/apps.md"), /lien absolu/);
  assert.throws(() => rw("absente.md"), /cible absente/);
  assert.throws(() => rw("../adr"), /dossier de docs/);
  assert.throws(() => rw("../../../ailleurs"), /cible absente|hors du dépôt/);
});

test("navTree : accueil et README en tête, dossiers groupés", () => {
  const page = (rel, title) => ({ rel, title, url: pageUrl(rel) });
  const tree = navTree([page("zebre.md", "Zèbre"), page("adr/0002-b.md", "B"), page("index.md", "Accueil"), page("adr/README.md", "ADR"), page("adr/0001-a.md", "A")]);
  assert.deepEqual(tree.top.map((p) => p.title), ["Accueil", "Zèbre"]);
  assert.deepEqual(tree.sections.map((s) => [s.title, s.pages.map((p) => p.title)]), [["ADR", ["ADR", "A", "B"]]]);
});

test("headings liste les titres 2 et 3 avec leur id, sans balises", () => {
  const html = '<h1 id="a">A</h1><h2 id="b" tabindex="-1">B <code>x</code></h2><p>p</p><h3 id="c">C</h3><h4 id="d">D</h4>';
  assert.deepEqual(headings(html), [
    { level: 2, id: "b", text: "B x" },
    { level: 3, id: "c", text: "C" },
  ]);
});

test("chatFiches : une page courte entière, une longue coupée à ses titres, jamais dans un bloc de code", () => {
  const longue = `# Longue\n\nDébut\n\n## Clé \`a\`\n\`\`\`bash\n## commentaire\n\`\`\`\n${"x".repeat(17_000)}\n## Fin\nla fin`;
  const { index, fiches } = chatFiches(
    [
      { rel: "runbooks/courte.md", title: "Courte", text: "# Courte\n## Un\n## Deux" },
      { rel: "longue.md", title: "Longue", text: longue },
    ],
    "https://d.test",
  );
  assert.deepEqual(index, [
    { id: "runbooks-courte", titre: "Courte", sujets: "Un ; Deux" },
    { titre: "Longue", parties: [{ id: "longue", titre: "Introduction" }, { id: "longue.cle-a", titre: "Clé a" }, { id: "longue.fin", titre: "Fin" }] },
  ]);
  assert.equal(fiches.get("runbooks-courte").url, "https://d.test/runbooks/courte/");
  assert.deepEqual(fiches.get("longue.fin"), { titre: "Longue : Fin", url: "https://d.test/longue/#fin", texte: "## Fin\nla fin" });
  assert.match(fiches.get("longue.cle-a").texte, /## commentaire/);
  assert.equal([...fiches.values()].slice(1).map((f) => f.texte).join("\n"), longue);
});

test("chatFiches : l'accueil n'écrase pas l'index, ancres des titres avec lien ou répétés", () => {
  const texte = `# P\n### Suite\n\`\`\`\`md\n\`\`\`\n## cité\n\`\`\`\`\n## [Voir](x.md)\n${"x".repeat(17_000)}\n## Suite`;
  const { index, fiches } = chatFiches(
    [
      { rel: "index.md", title: "Accueil", text: "# Accueil" },
      { rel: "p.md", title: "P", text: texte },
    ],
    "https://d.test",
  );
  assert.equal(fiches.has("index"), false);
  assert.deepEqual(index, [{ titre: "P", parties: [{ id: "p", titre: "Introduction" }, { id: "p.voir", titre: "Voir" }, { id: "p.suite-1", titre: "Suite" }] }]);
});
