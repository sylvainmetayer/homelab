# 0045. Un réseau par appli qui croit `Remote-User`

- **Statut** : acceptée
- **Date** : 2026-12-31

## Contexte

Sur la VM docker, 29 conteneurs partageaient le réseau `newt`. Popote et
Ardoise laissent entrer la personne que nomme l'en-tête `Remote-User`, posé par
Pangolin après la connexion. N'importe quel conteneur du réseau pouvait écrire
cet en-tête : une appli piratée lisait et modifiait les dépenses du foyer.

## Décision

- Chaque appli de `newt_app_networks` est seule avec Newt sur `newt-<nom>`.
- Popote a deux clients de plus, le chat et la page d'accueil. Ils passent par
  un réseau interne, `popote-api`, où seule la clé d'API ouvre : Popote ne croit
  `Remote-User` que d'une connexion venue de Newt (`POPOTE_PROXY`).
- La copie d'exercice, sans Newt, garde le réseau `newt`.
- **Étendu le même jour** à HealthLog, Monica et Papra, qui gardent la santé, les
  contacts et les documents : une appli piratée n'atteint plus leur page de
  connexion ni leur API. La page d'accueil lit Papra par un réseau interne,
  `papra-api`, que seul `homepage-apps-summary` rejoint.
- **Puis à Dawarich et TREK**, les positions et les voyages. `homepage-apps-summary`
  rejoint `newt-dawarich` pour sa carte : Dawarich ne croit aucun en-tête, un
  réseau de plus n'apporterait rien.
- **Puis à Karakeep, FreshRSS et le wiki**, les lectures et les notes. Le wiki est
  seul avec Newt. Les clients des deux autres rejoignent leur réseau : la page
  d'accueil pour ses cartes, le chat et FreshRSS (bouton d'envoi) pour Karakeep.
- **Puis aux applis sans lien avec les autres** : BentoPDF, Enclosed, Neonova,
  PairDrop, Speedtest Tracker (lu par la page d'accueil), la vitrine et la liste de
  souhaits. Elles ne gardent presque rien, mais n'atteignent plus la page d'accueil
  (sauf Speedtest Tracker, qu'elle rejoint) ni le chat. Restent sur `newt` ceux qui
  se parlent (page d'accueil, chat, journaux), Beszel (son compte administrateur n'est admis que depuis l'IP de passerelle de ce
  réseau) et Nextcloud.
- **Puis au Pi** (`host_vars/pi`) : Gazette, qui croit `Remote-User`, le timelapse,
  sans connexion, et Power Tools. Immich rejoint le réseau de Gazette et de Power
  Tools, qui l'appellent ; le timelapse passe par l'adresse publique.
- **Puis à Flip** (`host_vars/flip`) : Flip Planning, son Keycloak et OpenPost. Flip
  Planning joint Keycloak par l'adresse publique.
- **Puis au serveur des démos** (`host_vars/demo-planning`) : Guestroll et la démo
  d'Ardoise ; celle de Flip Planning reste sur `newt`, seule.
- **Puis sans Internet** (`newt_internal_app_networks`, 31/12/2026) : BentoPDF,
  Enclosed, Neonova, PairDrop et la vitrine, qui n'ont rien à y demander. Piraté,
  un de leurs conteneurs ne joint plus rien dehors ; la page qu'il sert au
  navigateur, elle, le peut encore.

## Écarté

- **Un secret partagé dans un en-tête de plus**, posé par Pangolin : il
  faudrait le ranger, le faire tourner, et l'appli resterait joignable.
- **Isoler Nextcloud**, qui garde aussi des contacts : il s'en va bientôt
  (`docs/runbooks/quitter-nextcloud.md`).

## Conséquences

- Une nouvelle appli entre d'office dans la liste, sauf si une autre doit la lire.
- Une appli piratée du réseau `newt` n'atteint plus aucune de ces applis, sauf
  par une clé d'API : `homepage-apps-summary` lit Papra et Dawarich, le chat et la page
  d'accueil lisent Popote et Karakeep, la page d'accueil lit FreshRSS. FreshRSS
  étant sur `newt-karakeep`, le chat et Karakeep l'atteignent aussi.
- Grocy, Homebox et Yamtrack (en pause) sont encore sur `newt` : à ajouter à la liste
  avant de les rouvrir.
- Docker ne donnait qu'une trentaine de réseaux : `default-address-pools`
  (`host_vars/docker`) en ouvre 128 de plus.
- Ajouter une appli recrée Newt : quelques secondes de coupure pour toutes.
