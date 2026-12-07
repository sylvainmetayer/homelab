import assert from "node:assert/strict";
import path from "node:path";
import test from "node:test";
import { headings, navTree, pageUrl, rewriteUrl, slugify } from "../lib.js";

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
