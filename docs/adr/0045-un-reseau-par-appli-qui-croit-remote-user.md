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

## Écarté

- **Un secret partagé dans un en-tête de plus**, posé par Pangolin : il
  faudrait le ranger, le faire tourner, et l'appli resterait joignable.
- **Séparer les 27 autres d'un coup** : Docker n'a qu'une trentaine de réseaux
  par défaut, et beaucoup se parlent. À faire par groupes, un jour choisi.

## Conséquences

- Une appli piratée du réseau `newt` n'atteint plus Popote ni Ardoise, sauf le
  chat et la page d'accueil, qui ont la clé de l'API de Popote.
- Grocy (en pause) garde la réserve : à ajouter à la liste avant de la rouvrir.
- Ajouter une appli recrée Newt : quelques secondes de coupure pour toutes.
