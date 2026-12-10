# 0041. Ardoise, un serveur maison compatible MoneyBuster, remplace Cospend

- **Statut** : acceptée
- **Date** : 2026-12-10

## Contexte

Le foyer tient ses comptes partagés dans Cospend, une application de Nextcloud, depuis le téléphone avec MoneyBuster (Android) et parfois depuis le web. Nextcloud est en cours d'abandon (fichiers, agenda et contacts partent ailleurs) : Cospend était la dernière raison de le garder, avec sa base MariaDB, son Redis et ses mises à jour.

Les remplaçants regardés (Spliit, IHateMoney, Splitpro…) imposent tous de changer d'appli sur le téléphone et de refaire l'historique à la main, ou ne reprennent pas les parts inégales, les catégories et les dépenses répétées.

## Décision

**Écrire Ardoise** ([sylvainmetayer/ardoise](https://github.com/sylvainmetayer/ardoise), Go, SQLite, AGPL-3.0) : un serveur qui **répond à l'API de Cospend 4.3.0**, pour que MoneyBuster continue de marcher en ne changeant que l'adresse du serveur, et qui a sa propre interface web.

- **Les données de Cospend sont reprises telles quelles** (identifiants compris), et l'import compare les soldes de chaque projet à ceux recalculés en SQL dans la base de Nextcloud : un écart annule l'import.
- **Web derrière le SSO de Pangolin**, par l'en-tête `Remote-User` comme Grocy : pas de mot de passe web à gérer.
- **MoneyBuster et les liens d'invité passent sans SSO**, par des chemins ouverts (`website_ardoise.tf`) : mot de passe d'appli pour l'un, jeton du lien pour l'autre, essais limités par adresse.
- **Sur la VM docker**, sauvegardé par Borg comme les autres applis.

## Ce qui a été écarté

- **Garder Nextcloud pour Cospend seul** : trois conteneurs et leurs mises à jour pour une appli.
- **Une appli existante** : changement d'appli sur les téléphones et perte de l'historique ou de fonctions utilisées.
- **Notre propre appli Android d'emblée** : plus tard, peut-être ; l'API de Cospend donne un client qui marche dès le premier jour.

## Conséquences

- Un logiciel de plus à maintenir nous-mêmes, sans amont. Il reste petit (une dépendance directe, des tests, l'import contrôlé).
- La compatibilité tient à MoneyBuster : une version de l'appli qui exigerait une route nouvelle de Cospend la demanderait à Ardoise.
- Ardoise dépend de la maison (VM docker) : pas de comptes pendant une coupure, comme aujourd'hui avec Nextcloud.
- Le retrait de Cospend, puis de Nextcloud, suit la bascule ([runbook](../runbooks/bascule-cospend-ardoise.md)).
