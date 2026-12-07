# 0012. Filtrage DNS du réseau local : Blocky

- **Statut** : acceptée ; déployée sur le Pi et le LXC newt (#945 ; vue sur le LXC par #1121) ; bascule du DHCP de la Bbox **pas faite au 2026-11-11**, toujours prévue (confirmé par Sylvain ; aucun client sur les deux instances au 2026-11-05)
- **Date** : 2026-10-28

## Contexte

Le réseau local n'a aucun filtrage DNS (publicités, traqueurs ; confirmé par
Sylvain le 2026-10-28, ni NextDNS ni autre). Une piste « AdGuard Like » a été
ouverte puis fermée (« completed ») en janvier 2026, sans déploiement (#29,
seule mention : NextDNS). Tout le reste du homelab est déclaré dans le
dépôt et déployé par Ansible ; un DNS réglé dans une UI y ferait exception.

## Décision

**Blocky**, parce que sa configuration est un fichier YAML : un rôle Ansible
le template, Molecule le valide, une PR le relit, comme le reste du dépôt.

- **Deux instances**, que le DHCP de la Bbox doit annoncer toutes les deux :
  le Pi (conteneur) et le LXC newt (binaire, pas de Docker).
- **Listes** HaGeZi Pro et TIF medium ; amont en DoT chez Quad9 et Mullvad
  (Quad9 remplacé par DNS4EU sans filtre le 2026-11-24 : il refuse toute
  requête venue de France, REFUSED EDE 18).
- **Bascule du DHCP** à faire à la main dans la Bbox
  ([runbook](../runbooks/dns-blocky.md)) : pas encore faite.

**Relevé du 2026-11-05** (lecture seule) :

- Depuis leur démarrage (01/11, soit près de quatre jours, bien plus que les
  24 h), le compteur de requêtes de chaque instance (`blocky_query_total`,
  global, une série par client, journal des requêtes coupé) ne porte qu'une
  série : l'hôte lui-même, qui envoie les 2 requêtes par 5 min de
  `blocky-check` (`queries_total=2210`).
- Aucun autre client n'a interrogé le Pi ni le LXC, alors que tous deux
  répondent depuis le LAN (requête de test depuis un poste). Un poste du LAN,
  en DHCP, a la Bbox pour DNS.
- Ce que le relevé ne dit pas : si la Bbox annonce Blocky sans que les baux
  aient été renouvelés.
- architecture.md, dns-blocky.md, bbox-remplacee.md et coupure-de-courant.md
  affirmaient la bascule faite : elle ne l'est pas (confirmé le 2026-11-11).

## Alternatives écartées

- **AdGuard Home** et **Technitium DNS** : configurés surtout par leur UI ;
  leur état vit dans leur propre base ou fichier réécrit par l'appli, pas
  dans le dépôt.
- **NextDNS** (#29) : service tiers, hors de l'infrastructure as code
  (jamais mis en place).

## Conséquences

- Pas d'UI d'administration : un domaine à débloquer passe par une PR.
- Le DNS de la maison dépend de Blocky : deux hôtes, une panne de l'un ne
  coupe rien. Le DHCP se règle dans l'UI de la Bbox, hors du dépôt.
- Le LXC newt passe à 1 Gio (Blocky y prend jusqu'à 384 Mio avec ses listes).

## Liens

Issue #29 ; décision du 2026-10-28, hors PR.
