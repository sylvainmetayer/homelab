// Servie par Immich à sa propre adresse : la session de la personne connectée suffit, sans clé d'API.
const champ = document.getElementById('texte'), message = document.getElementById('message');

async function api(chemin) {
  const reponse = await fetch('/api' + chemin);
  if (reponse.status === 401) throw new Error("Connecte-toi d'abord à Immich, puis reviens ici.");
  if (!reponse.ok) throw new Error(`Immich ne répond pas comme prévu (erreur ${reponse.status}).`);
  return reponse.json();
}

async function charger() {
  const gens = [], villes = api('/search/suggestions?type=city');
  villes.catch(() => {}); // l'erreur est lue au `await` ci-dessous
  for (let page = 1, suite = true; suite; page++) {
    const lot = await api(`/people?size=1000&page=${page}`);
    gens.push(...lot.people.filter(personne => personne.name.trim()));
    suite = lot.hasNextPage;
  }
  return { gens, villes: (await villes).filter(Boolean) };
}

let donnees = charger();
donnees.catch(erreur => { message.textContent = erreur.message; });

async function chercher() {
  message.textContent = 'Je cherche…';
  try {
    const { gens, villes } = await donnees;
    const recherche = termes(comprendre(champ.value, gens, villes));
    if (!Object.keys(recherche).length) { message.textContent = 'Écris quelques mots.'; return; }
    location.assign('/search?query=' + encodeURIComponent(JSON.stringify(recherche)));
  } catch (erreur) {
    message.textContent = erreur.message;
    donnees = charger(); // l'essai suivant repart de zéro
    donnees.catch(() => {});
  }
}

document.getElementById('formulaire').addEventListener('submit', evenement => { evenement.preventDefault(); chercher(); });
// Au retour depuis les résultats, la page peut revenir telle quelle avec « Je cherche… ».
addEventListener('pageshow', evenement => { if (evenement.persisted) message.textContent = ''; });
// Marque-page Firefox avec mot-clé : …/phrase/index.html#%s lance la recherche depuis la barre d'adresse.
function depuisAdresse() {
  if (location.hash.length < 2) return;
  try { champ.value = decodeURIComponent(location.hash.slice(1)); } catch { champ.value = location.hash.slice(1); }
  history.replaceState(null, '', location.pathname); // sinon « Retour » relancerait la recherche
  chercher();
}
addEventListener('hashchange', depuisAdresse); // page déjà ouverte : seul le # change
depuisAdresse();
