// Découpe « le goûter avec la voiture télécommandée, il y a 2 ou 3 ans » en recherche Immich. Sans IA.
const plat = s => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[’]/g, "'").replace(/œ/g, 'oe').toLowerCase();
const MOIS = ['janvier', 'fevrier', 'mars', 'avril', 'mai', 'juin', 'juillet', 'aout', 'septembre', 'octobre', 'novembre', 'decembre'];
const SAISON = {printemps: [2, 3], ete: [5, 4], automne: [8, 3], hiver: [11, 3]}; // premier mois, durée
const NB = {un: 1, une: 1, deux: 2, trois: 3, quatre: 4, cinq: 5, six: 6, sept: 7, huit: 8, neuf: 9, dix: 10};
const J = (a, m, j = 1) => new Date(a, m, j);

const AN = '(?:19|20)\\d\\d', JOUR = '(?:1er|\\d{1,2})', QUAND = `(?:(?:${JOUR} )?(?:${MOIS.join('|')})(?: ${AN})?|${AN})`;

function bornes(t, an) { // « 14 juillet 2023 », « juillet », « 2023 » : début et fin exclue ; an sert si l'année manque
  const a = +(t.match(new RegExp(AN)) || [an])[0], m = MOIS.findIndex(x => t.includes(x)), j = t.match(new RegExp(`^${JOUR}\\b`));
  if (m < 0) return [J(a, 0), J(a + 1, 0)];
  return j ? [J(a, m, parseInt(j[0])), J(a, m, parseInt(j[0]) + 1)] : [J(a, m), J(a, m + 1)];
}

function periode(p, auj) { // p sans accents ; rend [texte trouvé, début, fin exclue], une borne pouvant être null, ou null
  const a = auj.getFullYear(), n = Object.keys(NB).join('|'), val = x => NB[x] || +x;
  let m;
  if ((m = p.match(new RegExp(`il y a (?:environ )?(\\d+|${n})(?: (?:ou|a) (\\d+|${n}))? (ans?|mois)\\b`)))) {
    const k = m[3] === 'mois' ? 1 : 12, x = val(m[1]) * k, y = (m[2] ? val(m[2]) : val(m[1])) * k, marge = k === 12 ? 6 : 1;
    return [m[0], J(a, auj.getMonth() - Math.max(x, y) - marge), J(a, auj.getMonth() - Math.min(x, y) + marge + 1)];
  }
  const fin = '(?!\\w)', annee = t => (t.match(new RegExp(AN)) || [])[0];
  if ((m = p.match(new RegExp(`\\bdu (${JOUR}) au (${JOUR} (?:${MOIS.join('|')}) ${AN})${fin}`)))) {
    const b = bornes(m[2]); return [m[0], J(b[0].getFullYear(), b[0].getMonth(), parseInt(m[1])), b[1]];
  }
  if ((m = p.match(new RegExp(`(?:\\b(?:entre|depuis|en|de|du|d') ?(?:le )?)?\\b(${QUAND}) (?:et|ou|a|au|jusqu'en|jusqu'a) (?:en |le )?(${QUAND})${fin}`))) && annee(m[2])) {
    const f = bornes(m[2])[1]; let d = bornes(m[1], annee(m[2]))[0];
    if (d > f) d = bornes(m[1], annee(m[2]) - 1)[0]; // « de décembre à février 2022 »
    return [m[0], d, f];
  }
  if ((m = p.match(new RegExp(`\\b(avant|apres|depuis|jusqu'en|jusqu'a|jusqu'au) (?:le |fin )?(${QUAND})${fin}`))) && annee(m[2])) {
    const b = bornes(m[2]); return m[1] === 'avant' ? [m[0], null, b[0]] : m[1] === 'apres' ? [m[0], b[1], null] : m[1] === 'depuis' ? [m[0], b[0], null] : [m[0], null, b[1]];
  }
  if ((m = p.match(/(?:en |au |a |l')?\b(printemps|ete|automne|hiver) ((?:19|20)\d\d)\b/))) { const [d, l] = SAISON[m[1]]; return [m[0], J(+m[2], d), J(+m[2], d + l)]; }
  if ((m = p.match(/(?:le |l'|au |a l')?\b(printemps|ete|automne|hiver) dernier\b/))) {
    const [d, l] = SAISON[m[1]]; let an = a; while (J(an, d + l) > auj) an--; return [m[0], J(an, d), J(an, d + l)];
  }
  if ((m = p.match(/(?:l')?annee derniere\b/))) return [m[0], J(a - 1, 0), J(a, 0)];
  if ((m = p.match(/cette annee\b/))) return [m[0], J(a, 0), J(a + 1, 0)];
  if ((m = p.match(/(?:le )?mois dernier\b/))) return [m[0], J(a, auj.getMonth() - 1), J(a, auj.getMonth())];
  if ((m = [...p.matchAll(new RegExp(`(?:\\ben |\\ble |\\bau mois d[e'] ?)?\\b(${QUAND})${fin}`, 'g'))].find(x => annee(x[1])))) return [m[0], ...bornes(m[1])];
  return null;
}

// gens : [{id, name}] du plus au moins photographié ; villes : noms exacts d'Immich
function comprendre(phrase, gens, villes, auj = new Date()) {
  // plat() garde la longueur, sauf œ et les accents déjà décomposés : on les ramène d'abord
  let reste = phrase.normalize('NFC').replace(/œ/g, 'oe').replace(/Œ/g, 'Oe'), r = {personnes: [], ville: null, debut: null, fin: null, texte: null};
  const ote = (i, l) => { reste = reste.slice(0, i) + ' ' + reste.slice(i + l); };
  // entre guillemets : le texte écrit sur la photo, mis de côté avant de chercher dates et noms
  const GUILL = /(?:\s*(?:avec|où|ou|qui|et))?(?:\s*(?:il y a|il est écrit|est écrit|on lit|contient))?(?:\s*(?:le|les|un|une))?(?:\s*(?:textes?|mots?|inscription))?\s*(?:«([^»]+)»|"([^"]+)"|“([^”]+)”)/i;
  reste = reste.replace(GUILL, (_, a, b, c) => { r.texte = (a || b || c).trim(); return ' '; });
  const t = periode(plat(reste), auj);
  if (t) { ote(plat(reste).indexOf(t[0]), t[0].length); r.debut = t[1]; r.fin = t[2]; }
  // un prénom ou une ville doit porter une majuscule : « rose » et « pierre » restent des mots
  const cherche = nom => {
    const c = plat(nom).replace(/-/g, ' '), brut = plat(reste), p = brut.replace(/-/g, ' '); // « Saint Jean de Luz » vaut « Saint-Jean-de-Luz »
    for (let i = p.indexOf(c); c && i >= 0; i = p.indexOf(c, i + 1))
      if (!/[a-z0-9-]/.test(brut[i - 1] || ' ') && !/[a-z0-9-]/.test(brut[i + c.length] || ' ') && /\p{Lu}/u.test(reste[i])) return i;
    return -1;
  };
  for (const g of [...gens].filter(g => /\s/.test(g.name.trim())).sort((x, y) => y.name.length - x.name.length)) {
    const i = cherche(g.name.trim()); if (i >= 0) { ote(i, plat(g.name.trim()).length); r.personnes.push(g); }
  }
  for (const v of [...villes].sort((x, y) => y.length - x.length)) { const i = cherche(v); if (i >= 0) { ote(i, plat(v).length); r.ville = v; break; } }
  const vus = new Set();
  for (const g of gens) {
    const pr = g.name.trim().split(/\s+/)[0]; if (vus.has(plat(pr)) || plat(pr) === 'noel') continue;
    vus.add(plat(pr)); const i = cherche(pr); if (i >= 0) { ote(i, plat(pr).length); r.personnes.push(g); }
  }
  const VIDE = "(?:les? |la |des |une? |mes |ma |mon )?(?:photos?|images?)(?: |$)(?:de |du |des |d'|ou |avec )?";
  reste = reste.replace(/\s+/g, ' ').replace(/\s+([,.])/g, '$1').trim().replace(new RegExp('^' + VIDE, 'i'), '');
  for (let avant; avant !== reste;) { avant = reste; reste = reste.replace(/^(?:et|qui|[,.;])\s+/i, '').replace(/(?:\s|^)(?:à|a|au|en|de|du|d'|et|avec|chez|dans|vers|l'|le|la)$/i, '').replace(/[\s,.;]+$/, '').trim(); }
  r.sujet = reste.replace(/(^|\s)(?:à|de|avec|et),? (?=(?:à|en|avec) )/g, '$1');
  return r;
}

function termes(r) { // ce que la page de recherche d'Immich attend
  const t = {};
  if (r.sujet) t.query = r.sujet;
  if (r.personnes.length) t.personIds = r.personnes.map(g => g.id);
  if (r.ville) t.city = r.ville;
  if (r.texte) t.ocr = r.texte;
  if (r.debut) t.takenAfter = r.debut.toISOString();
  if (r.fin) t.takenBefore = new Date(r.fin - 1).toISOString();
  return t;
}
if (typeof module !== 'undefined') module.exports = {comprendre, termes, plat};
