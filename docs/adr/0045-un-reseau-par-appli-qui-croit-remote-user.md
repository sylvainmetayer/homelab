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

## Écarté

- **Un secret partagé dans un en-tête de plus**, posé par Pangolin : il
  faudrait le ranger, le faire tourner, et l'appli resterait joignable.
- **Isoler Nextcloud**, qui garde aussi des contacts : il s'en va bientôt
  (`docs/runbooks/quitter-nextcloud.md`).
- **Séparer les autres d'un coup** : Docker n'a qu'une trentaine de réseaux
  par défaut, et beaucoup se parlent. À faire par groupes, un jour choisi.

## Conséquences

- Une appli piratée du réseau `newt` n'atteint plus aucune de ces applis, sauf
  par une clé d'API : `homepage-apps-summary` lit Papra, le chat et la page
  d'accueil lisent Popote.
- Grocy (en pause) garde la réserve : à ajouter à la liste avant de la rouvrir.
- Il reste environ deux réseaux libres sur la VM : en ajouter un de plus demande
  d'abord `default-address-pools`.
- Ajouter une appli recrée Newt : quelques secondes de coupure pour toutes.
